package courier

import (
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"strings"
	"sync"
	"time"
)

const (
	maxJSON  = 64 << 10
	maxPhoto = 5 << 20
)

type fault struct {
	Status  int `json:"status"`
	DelayMS int `json:"delay_ms"`
	Count   int `json:"count"`
}

type server struct {
	store *Store

	mu    sync.Mutex
	fault fault
}

// NewServer builds the HTTP API. The /test routes exist only when testAPI is set.
func NewServer(store *Store, testAPI bool) http.Handler {
	s := &server{store: store}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, 200, map[string]string{"status": "ok"})
	})

	v1 := http.NewServeMux()
	v1.HandleFunc("POST /v1/auth/login", s.login)
	v1.HandleFunc("POST /v1/auth/logout", s.auth(s.logout))
	v1.HandleFunc("GET /v1/orders", s.auth(s.listOrders))
	v1.HandleFunc("GET /v1/orders/{id}", s.auth(s.getOrder))
	v1.HandleFunc("POST /v1/orders/{id}/status", s.auth(s.moveOrder))
	v1.HandleFunc("PUT /v1/orders/{id}/photo", s.auth(s.putPhoto))
	v1.HandleFunc("GET /v1/orders/{id}/photo", s.auth(s.getPhoto))
	mux.Handle("/v1/", s.faults(v1))

	if testAPI {
		s.testRoutes(mux)
	}
	return mux
}

func (s *server) testRoutes(mux *http.ServeMux) {
	mux.HandleFunc("POST /test/reset", func(w http.ResponseWriter, r *http.Request) {
		s.store.Reset()
		s.setFault(fault{})
		w.WriteHeader(204)
	})
	mux.HandleFunc("POST /test/orders", func(w http.ResponseWriter, r *http.Request) {
		var in struct {
			CourierID string  `json:"courier_id"`
			Customer  string  `json:"customer"`
			Phone     string  `json:"phone"`
			Address   string  `json:"address"`
			Comment   string  `json:"comment"`
			Lat       float64 `json:"lat"`
			Lon       float64 `json:"lon"`
		}
		if !readJSON(w, r, &in) {
			return
		}
		o, err := s.store.AddOrder(in.CourierID, Order{Customer: in.Customer, Phone: in.Phone,
			Address: in.Address, Comment: in.Comment, Lat: in.Lat, Lon: in.Lon})
		reply(w, 201, o, err)
	})
	mux.HandleFunc("POST /test/orders/{id}/cancel", func(w http.ResponseWriter, r *http.Request) {
		o, err := s.store.Cancel(r.PathValue("id"))
		reply(w, 200, o, err)
	})
	mux.HandleFunc("POST /test/sessions/expire", func(w http.ResponseWriter, r *http.Request) {
		s.store.ExpireSessions()
		w.WriteHeader(204)
	})
	mux.HandleFunc("POST /test/faults", func(w http.ResponseWriter, r *http.Request) {
		var f fault
		if !readJSON(w, r, &f) {
			return
		}
		if f.Count < 1 || f.DelayMS < 0 || f.DelayMS > 60000 || (f.Status != 0 && (f.Status < 400 || f.Status > 599)) {
			writeError(w, fail(400, "bad_request", "count >= 1, delay_ms 0..60000, status 400..599 or 0"))
			return
		}
		s.setFault(f)
		w.WriteHeader(204)
	})
}

func (s *server) setFault(f fault) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.fault = f
}

// faults applies the configured delay or error to the next Count requests.
func (s *server) faults(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		s.mu.Lock()
		var f fault
		if s.fault.Count > 0 {
			f = s.fault
			s.fault.Count--
		}
		s.mu.Unlock()
		if f.DelayMS > 0 {
			select {
			case <-time.After(time.Duration(f.DelayMS) * time.Millisecond):
			case <-r.Context().Done():
				return
			}
		}
		if f.Status != 0 {
			writeError(w, fail(f.Status, "injected_fault", "failure requested through /test/faults"))
			return
		}
		next.ServeHTTP(w, r)
	})
}

type authed func(w http.ResponseWriter, r *http.Request, courierID string)

func bearer(r *http.Request) string {
	token, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
	if !ok {
		return ""
	}
	return token
}

func (s *server) auth(next authed) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		id, err := s.store.Authenticate(bearer(r))
		if err != nil {
			writeError(w, err)
			return
		}
		next(w, r, id)
	}
}

func (s *server) login(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Login    string `json:"login"`
		Password string `json:"password"`
	}
	if !readJSON(w, r, &in) {
		return
	}
	token, exp, c, err := s.store.Login(in.Login, in.Password)
	reply(w, 200, map[string]any{"access_token": token, "expires_at": exp, "courier": c}, err)
}

func (s *server) logout(w http.ResponseWriter, r *http.Request, _ string) {
	s.store.Logout(bearer(r))
	w.WriteHeader(204)
}

func (s *server) listOrders(w http.ResponseWriter, r *http.Request, courierID string) {
	st := Status(r.URL.Query().Get("status"))
	if st != "" && !st.known() {
		writeError(w, fail(400, "bad_request", "unknown status"))
		return
	}
	writeJSON(w, 200, map[string]any{"orders": s.store.Orders(courierID, st)})
}

func (s *server) getOrder(w http.ResponseWriter, r *http.Request, courierID string) {
	o, err := s.store.Order(courierID, r.PathValue("id"))
	reply(w, 200, o, err)
}

func (s *server) moveOrder(w http.ResponseWriter, r *http.Request, courierID string) {
	key := r.Header.Get("Idempotency-Key")
	if key == "" || len(key) > 128 {
		writeError(w, fail(400, "idempotency_key_required", "send an Idempotency-Key of 1 to 128 characters"))
		return
	}
	var m Move
	if !readJSON(w, r, &m) {
		return
	}
	if !m.Status.known() {
		writeError(w, fail(400, "bad_request", "unknown status"))
		return
	}
	o, replayed, err := s.store.Move(courierID, r.PathValue("id"), key, m)
	if replayed {
		w.Header().Set("Idempotent-Replayed", "true")
	}
	reply(w, 200, o, err)
}

func (s *server) putPhoto(w http.ResponseWriter, r *http.Request, courierID string) {
	data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxPhoto))
	if err != nil {
		var tooBig *http.MaxBytesError
		if errors.As(err, &tooBig) {
			writeError(w, fail(413, "photo_too_large", "the photo is larger than 5 MB"))
		} else {
			writeError(w, fail(400, "bad_request", "could not read the photo"))
		}
		return
	}
	// Trust the bytes, not the header the client sent.
	ct := http.DetectContentType(data)
	if ct != "image/jpeg" && ct != "image/png" {
		writeError(w, fail(415, "unsupported_photo", "send a JPEG or PNG"))
		return
	}
	o, err := s.store.SetPhoto(courierID, r.PathValue("id"), ct, data)
	reply(w, 200, o, err)
}

func (s *server) getPhoto(w http.ResponseWriter, r *http.Request, courierID string) {
	data, ct, err := s.store.Photo(courierID, r.PathValue("id"))
	if err != nil {
		writeError(w, err)
		return
	}
	w.Header().Set("Content-Type", ct)
	_, _ = w.Write(data)
}

func readJSON(w http.ResponseWriter, r *http.Request, dst any) bool {
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxJSON))
	d.DisallowUnknownFields()
	if err := d.Decode(dst); err != nil {
		writeError(w, fail(400, "bad_request", "invalid JSON body"))
		return false
	}
	return true
}

func reply(w http.ResponseWriter, code int, v any, err error) {
	if err != nil {
		writeError(w, err)
		return
	}
	writeJSON(w, code, v)
}

func writeError(w http.ResponseWriter, err error) {
	var e *Error
	if !errors.As(err, &e) {
		log.Printf("internal error: %v", err)
		e = fail(500, "internal", "internal error")
	}
	body := map[string]any{"error": map[string]string{"code": e.Code, "message": e.Message}}
	if e.Order != nil {
		body["order"] = e.Order
	}
	writeJSON(w, e.HTTP, body)
}

func writeJSON(w http.ResponseWriter, code int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(code)
	if err := json.NewEncoder(w).Encode(v); err != nil {
		log.Printf("write response: %v", err)
	}
}
