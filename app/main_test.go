package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func status(h http.Handler, path string) int {
	w := httptest.NewRecorder()
	h.ServeHTTP(w, httptest.NewRequest("GET", path, nil))
	return w.Code
}

func TestHealthy(t *testing.T) {
	h := newMux("hi", "v1", false)
	if status(h, "/") != 200 || status(h, "/health") != 200 {
		t.Fatal("healthy release should return 200 everywhere")
	}
}

func TestFaultKeepsHealthOkButFailsRealRoute(t *testing.T) {
	h := newMux("hi", "v1", true)
	if status(h, "/") != 500 || status(h, "/health") != 200 {
		t.Fatal("fault release should fail / but pass /health")
	}
}
