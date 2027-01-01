package courier

import (
	"net/http"
	"net/http/httptest"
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
