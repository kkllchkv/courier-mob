// Command courier-api serves the courier backend.
package main

import (
	"flag"
	"log"
	"net/http"
	"time"

	"github.com/kkllchkv/courier-mob/backend/internal/courier"
)

func main() {
	addr := flag.String("addr", "127.0.0.1:8080", "listen address; use 0.0.0.0:8080 to reach it from a phone")
	testAPI := flag.Bool("test-api", false, "enable /test endpoints (never in a public deployment)")
	tokenTTL := flag.Duration("token-ttl", 12*time.Hour, "access token lifetime")
	flag.Parse()

	srv := &http.Server{
		Addr:              *addr,
		Handler:           courier.NewServer(courier.NewStore(*tokenTTL), *testAPI),
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       30 * time.Second,
	}
	log.Printf("courier-api on http://%s test-api=%t", *addr, *testAPI)
	log.Fatal(srv.ListenAndServe())
}
