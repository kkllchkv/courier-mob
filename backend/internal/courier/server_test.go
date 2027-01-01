package courier

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestTestRoutesAreOffByDefault(t *testing.T) {
	for enabled, want := range map[bool]int{false: http.StatusNotFound, true: http.StatusNoContent} {
		w := httptest.NewRecorder()
		NewServer(NewStore(time.Hour), enabled).ServeHTTP(w, httptest.NewRequest("POST", "/test/reset", nil))
		if w.Code != want {
			t.Errorf("testAPI=%t: got %d, want %d", enabled, w.Code, want)
		}
	}
}

func TestClosedOrderCannotMove(t *testing.T) {
	all := []Status{Assigned, Accepted, PickedUp, Delivered, Failed, Cancelled}
	for _, from := range []Status{Delivered, Failed, Cancelled} {
		for _, to := range all {
			if canMove(from, to) {
				t.Errorf("%s -> %s must be forbidden", from, to)
			}
		}
	}
}

const png = "\x89PNG\r\n\x1a\n"

type api struct {
	t     *testing.T
	h     http.Handler
	token string
}

type answer struct {
	Order
	AccessToken string `json:"access_token"`
	Error       struct {
		Code string `json:"code"`
	} `json:"error"`
	Current *Order `json:"order"`
}

// signIn starts a fresh server and signs in as anna, who owns o-1 and o-2.
func signIn(t *testing.T) *api {
	t.Helper()
	a := &api{t: t, h: NewServer(NewStore(time.Hour), true)}
	a.token = a.call("POST", "/v1/auth/login", "", `{"login":"anna","password":"courier-1"}`, 200, "").AccessToken
	return a
}

func (a *api) send(method, path, key, body string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(method, path, strings.NewReader(body))
	if a.token != "" {
		r.Header.Set("Authorization", "Bearer "+a.token)
	}
	if key != "" {
		r.Header.Set("Idempotency-Key", key)
	}
	w := httptest.NewRecorder()
	a.h.ServeHTTP(w, r)
	return w
}

// call sends a request and checks the HTTP status and error.code.
func (a *api) call(method, path, key, body string, status int, code string) answer {
	a.t.Helper()
	w := a.send(method, path, key, body)
	var got answer
	if w.Code != http.StatusNoContent {
		if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil {
			a.t.Fatalf("%s %s: bad JSON: %v", method, path, err)
		}
	}
	if w.Code != status || got.Error.Code != code {
		a.t.Fatalf("%s %s: got %d %q, want %d %q", method, path, w.Code, got.Error.Code, status, code)
	}
	return got
}

func (a *api) move(key, body string, status int, code string) answer {
	a.t.Helper()
	return a.call("POST", "/v1/orders/o-1/status", key, body, status, code)
}

func (a *api) pickUp() {
	a.t.Helper()
	a.move("accept", `{"status":"accepted","version":1}`, 200, "")
	a.move("pickup", `{"status":"picked_up","version":2}`, 200, "")
}

func TestAuthErrors(t *testing.T) {
	a := signIn(t)
	a.call("POST", "/v1/auth/login", "", `{`, 400, "bad_request")
	a.call("POST", "/v1/auth/login", "", `{"login":"anna","password":"no"}`, 401, "invalid_credentials")

	a.call("POST", "/test/sessions/expire", "", "", 204, "")
	a.call("GET", "/v1/orders", "", "", 401, "token_expired")
	a.call("GET", "/v1/orders", "", "", 401, "unauthorized")
	a.token = ""
	a.call("GET", "/v1/orders", "", "", 401, "unauthorized")

	a = signIn(t)
	a.call("POST", "/v1/auth/logout", "", "", 204, "")
	a.call("GET", "/v1/orders", "", "", 401, "unauthorized")
}

func TestForeignOrderLooksMissing(t *testing.T) {
	a := signIn(t)
	for _, id := range []string{"o-3", "o-999"} {
		path := "/v1/orders/" + id
		a.call("GET", path, "", "", 404, "order_not_found")
		a.call("POST", path+"/status", "k", `{"status":"accepted","version":1}`, 404, "order_not_found")
		a.call("PUT", path+"/photo", "", png, 404, "order_not_found")
		a.call("GET", path+"/photo", "", "", 404, "order_not_found")
	}
}

func TestDeliveryNeedsPhoto(t *testing.T) {
	a := signIn(t)
	a.call("PUT", "/v1/orders/o-1/photo", "", png, 422, "photo_not_allowed")
	a.pickUp()
	a.move("deliver", `{"status":"delivered","version":3}`, 422, "photo_required")
	a.call("GET", "/v1/orders/o-1/photo", "", "", 404, "photo_not_found")
	a.call("PUT", "/v1/orders/o-1/photo", "", "text", 415, "unsupported_photo")
	a.call("PUT", "/v1/orders/o-1/photo", "", png+strings.Repeat("0", maxPhoto), 413, "photo_too_large")
	if o := a.call("PUT", "/v1/orders/o-1/photo", "", png, 200, ""); o.Version != 3 || !o.HasPhoto {
		t.Fatalf("after photo: version %d, has_photo %t", o.Version, o.HasPhoto)
	}
	// The rejected request did not use up the key.
	if o := a.move("deliver", `{"status":"delivered","version":3}`, 200, ""); o.Status != Delivered {
		t.Fatalf("got %s", o.Status)
	}
}

func TestFailureNeedsReason(t *testing.T) {
	a := signIn(t)
	a.pickUp()
	a.move("fail", `{"status":"failed","version":3}`, 422, "reason_required")
	if o := a.move("fail", `{"status":"failed","version":3,"reason":"no answer"}`, 200, ""); o.FailureReason != "no answer" {
		t.Fatalf("got reason %q", o.FailureReason)
	}
}

func TestRepeatReturnsFirstAnswer(t *testing.T) {
	a := signIn(t)
	a.move("", `{"status":"accepted","version":1}`, 400, "idempotency_key_required")
	a.pickUp()

	w := a.send("POST", "/v1/orders/o-1/status", "accept", `{"status":"accepted","version":1}`)
	var o Order
	if err := json.Unmarshal(w.Body.Bytes(), &o); err != nil {
		t.Fatal(err)
	}
	if w.Code != 200 || w.Header().Get("Idempotent-Replayed") != "true" || o.Status != Accepted || o.Version != 2 {
		t.Fatalf("repeat: %d %v %s v%d", w.Code, w.Header(), o.Status, o.Version)
	}
	if o := a.call("GET", "/v1/orders/o-1", "", "", 200, ""); o.Status != PickedUp || o.Version != 3 {
		t.Fatalf("the repeat changed the order: %s v%d", o.Status, o.Version)
	}
	a.move("accept", `{"status":"picked_up","version":2}`, 422, "idempotency_key_reused")
}

func TestVersionConflictReturnsOrder(t *testing.T) {
	a := signIn(t)
	a.call("POST", "/test/orders/o-1/cancel", "", "", 200, "")
	got := a.move("accept", `{"status":"accepted","version":1}`, 409, "version_conflict")
	if got.Current == nil || got.Current.Status != Cancelled || got.Current.Version != 2 {
		t.Fatalf("got order %+v", got.Current)
	}
}
