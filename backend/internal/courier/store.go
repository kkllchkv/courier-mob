package courier

import (
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"fmt"
	"sort"
	"sync"
	"time"
)

type Status string

const (
	Assigned  Status = "assigned"
	Accepted  Status = "accepted"
	PickedUp  Status = "picked_up"
	Delivered Status = "delivered"
	Failed    Status = "failed"
	Cancelled Status = "cancelled"
)

// courierMoves lists what a courier may do. Only the dispatcher cancels.
var courierMoves = map[Status][]Status{
	Assigned: {Accepted},
	Accepted: {PickedUp},
	PickedUp: {Delivered, Failed},
}

func (s Status) known() bool {
	switch s {
	case Assigned, Accepted, PickedUp, Delivered, Failed, Cancelled:
		return true
	}
	return false
}

func (s Status) final() bool { return s == Delivered || s == Failed || s == Cancelled }

func canMove(from, to Status) bool {
	for _, s := range courierMoves[from] {
		if s == to {
			return true
		}
	}
	return false
}

type Courier struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	login    string
	password string
}

type Order struct {
	ID            string    `json:"id"`
	Number        string    `json:"number"`
	Status        Status    `json:"status"`
	Version       int       `json:"version"`
	Customer      string    `json:"customer"`
	Phone         string    `json:"phone"`
	Address       string    `json:"address"`
	Lat           float64   `json:"lat"`
	Lon           float64   `json:"lon"`
	Comment       string    `json:"comment"`
	FailureReason string    `json:"failure_reason,omitempty"`
	HasPhoto      bool      `json:"has_photo"`
	CreatedAt     time.Time `json:"created_at"`
	UpdatedAt     time.Time `json:"updated_at"`

	courierID string
	photo     []byte
	photoType string
}

// Error is a failure the client is expected to handle by its code.
type Error struct {
	HTTP    int
	Code    string
	Message string
	Order   *Order
}

func (e *Error) Error() string { return e.Code + ": " + e.Message }

func fail(http int, code, msg string) *Error { return &Error{HTTP: http, Code: code, Message: msg} }

type session struct {
	courierID string
	expires   time.Time
}

type replay struct {
	fingerprint string
	order       Order
}

// Store keeps everything in memory: a restart returns the seed data.
type Store struct {
	mu       sync.Mutex
	ttl      time.Duration
	now      func() time.Time
	couriers []Courier
	orders   map[string]*Order
	sessions map[string]session
	replays  map[string]replay
	nextID   int
}

func NewStore(ttl time.Duration) *Store {
	s := &Store{ttl: ttl, now: func() time.Time { return time.Now().UTC() }}
	s.Reset()
	return s
}

// Reset restores the seed couriers and orders and signs everyone out.
func (s *Store) Reset() {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.couriers = []Courier{
		{ID: "c-1", Name: "Анна Тестова", login: "anna", password: "courier-1"},
		{ID: "c-2", Name: "Борис Тестов", login: "boris", password: "courier-2"},
	}
	s.orders = map[string]*Order{}
	s.sessions = map[string]session{}
	s.replays = map[string]replay{}
	s.nextID = 0
	s.add("c-1", Order{Customer: "Мария", Phone: "+70000000001", Address: "ул. Примерная, 1", Lat: 55.7558, Lon: 37.6173, Comment: "Домофон 12"})
	s.add("c-1", Order{Customer: "Олег", Phone: "+70000000002", Address: "ул. Примерная, 25", Lat: 55.7601, Lon: 37.6250})
	s.add("c-2", Order{Customer: "Ирина", Phone: "+70000000003", Address: "пр. Учебный, 7", Lat: 55.7420, Lon: 37.6000})
}

func (s *Store) add(courierID string, o Order) Order {
	s.nextID++
	o.ID = fmt.Sprintf("o-%d", s.nextID)
	o.Number = fmt.Sprintf("K-%04d", s.nextID)
	o.Status, o.Version, o.courierID = Assigned, 1, courierID
	o.CreatedAt = s.now()
	o.UpdatedAt = o.CreatedAt
	s.orders[o.ID] = &o
	return o
}

func (s *Store) AddOrder(courierID string, o Order) (Order, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, c := range s.couriers {
		if c.ID == courierID {
			return s.add(courierID, o), nil
		}
	}
	return Order{}, fail(404, "courier_not_found", "no such courier")
}

func (s *Store) Login(login, password string) (string, time.Time, Courier, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	got := sha256.Sum256([]byte(password))
	for _, c := range s.couriers {
		want := sha256.Sum256([]byte(c.password))
		if c.login == login && subtle.ConstantTimeCompare(got[:], want[:]) == 1 {
			token := rand.Text()
			exp := s.now().Add(s.ttl)
			s.sessions[token] = session{c.ID, exp}
			return token, exp, c, nil
		}
	}
	return "", time.Time{}, Courier{}, fail(401, "invalid_credentials", "wrong login or password")
}

func (s *Store) Logout(token string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	delete(s.sessions, token)
}

func (s *Store) Authenticate(token string) (string, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	ses, ok := s.sessions[token]
	if !ok {
		return "", fail(401, "unauthorized", "sign in first")
	}
	if !s.now().Before(ses.expires) {
		delete(s.sessions, token)
		return "", fail(401, "token_expired", "session expired")
	}
	return ses.courierID, nil
}

// ExpireSessions makes every issued token expired, not unknown.
func (s *Store) ExpireSessions() {
	s.mu.Lock()
	defer s.mu.Unlock()
	for t, ses := range s.sessions {
		ses.expires = s.now()
		s.sessions[t] = ses
	}
}

func (s *Store) Orders(courierID string, status Status) []Order {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := []Order{}
	for _, o := range s.orders {
		if o.courierID == courierID && (status == "" || o.Status == status) {
			out = append(out, *o)
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Number < out[j].Number })
	return out
}

// own hides other couriers' orders behind the same 404 as missing ones.
func (s *Store) own(courierID, id string) (*Order, error) {
	o, ok := s.orders[id]
	if !ok || o.courierID != courierID {
		return nil, fail(404, "order_not_found", "no such order")
	}
	return o, nil
}

func (s *Store) Order(courierID, id string) (Order, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	o, err := s.own(courierID, id)
	if err != nil {
		return Order{}, err
	}
	return *o, nil
}

type Move struct {
	Status  Status `json:"status"`
	Version int    `json:"version"`
	Reason  string `json:"reason"`
}

// Move changes a status. A repeat with the same key returns the first answer
// even if the order has changed since, so a lost response is safe to retry.
func (s *Store) Move(courierID, id, key string, m Move) (order Order, replayed bool, err error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	o, err := s.own(courierID, id)
	if err != nil {
		return Order{}, false, err
	}
	sum := sha256.Sum256([]byte(fmt.Sprintf("%q %q %d %q", id, m.Status, m.Version, m.Reason)))
	fp, rk := hex.EncodeToString(sum[:]), courierID+"\x00"+key
	if r, ok := s.replays[rk]; ok {
		if r.fingerprint != fp {
			return Order{}, false, fail(422, "idempotency_key_reused", "this key was used for a different request")
		}
		return r.order, true, nil
	}
	if m.Version != o.Version {
		e := fail(409, "version_conflict", "the order has changed on the server")
		cp := *o
		e.Order = &cp
		return Order{}, false, e
	}
	if !canMove(o.Status, m.Status) {
		return Order{}, false, fail(422, "invalid_transition", fmt.Sprintf("cannot move from %s to %s", o.Status, m.Status))
	}
	if m.Status == Delivered && !o.HasPhoto {
		return Order{}, false, fail(422, "photo_required", "add a delivery photo first")
	}
	if m.Status == Failed && m.Reason == "" {
		return Order{}, false, fail(422, "reason_required", "explain why the delivery failed")
	}
	o.Status = m.Status
	if m.Status == Failed {
		o.FailureReason = m.Reason
	}
	o.Version++
	o.UpdatedAt = s.now()
	s.replays[rk] = replay{fp, *o}
	return *o, false, nil
}

// SetPhoto does not change the version, so a queued "delivered" stays valid.
func (s *Store) SetPhoto(courierID, id, contentType string, data []byte) (Order, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	o, err := s.own(courierID, id)
	if err != nil {
		return Order{}, err
	}
	if o.Status != PickedUp {
		return Order{}, fail(422, "photo_not_allowed", "a photo can be added only after pickup")
	}
	o.photo, o.photoType, o.HasPhoto = data, contentType, true
	o.UpdatedAt = s.now()
	return *o, nil
}

func (s *Store) Photo(courierID, id string) ([]byte, string, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	o, err := s.own(courierID, id)
	if err != nil {
		return nil, "", err
	}
	if !o.HasPhoto {
		return nil, "", fail(404, "photo_not_found", "no photo yet")
	}
	return o.photo, o.photoType, nil
}

// Cancel acts as the dispatcher.
func (s *Store) Cancel(id string) (Order, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	o, ok := s.orders[id]
	if !ok {
		return Order{}, fail(404, "order_not_found", "no such order")
	}
	if o.Status.final() {
		return Order{}, fail(422, "invalid_transition", "the order is already closed")
	}
	o.Status = Cancelled
	o.Version++
	o.UpdatedAt = s.now()
	return *o, nil
}
