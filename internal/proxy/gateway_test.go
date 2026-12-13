package proxy

import (
	"bytes"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"net/http/httputil"
	"net/url"
	"sentinel/internal/config"
	"sentinel/internal/ratelimit"
	"strings"
	"sync"
	"testing"
	"time"
)

func fixture(t *testing.T, h http.HandlerFunc, timeout time.Duration) *Gateway {
	t.Helper()
	b := httptest.NewServer(h)
	t.Cleanup(b.Close)
	u, _ := url.Parse(b.URL)
	g := New(config.Config{Version: "abc123", AdminToken: "fixture", Timeout: timeout, RPS: 100000, Burst: 10000, Upstreams: map[string][]*url.URL{"users": {u}, "products": {u}, "orders": {u}}}, slog.New(slog.NewJSONHandler(io.Discard, nil)))
	t.Cleanup(g.Close)
	return g
}
func request(g *Gateway, method, path, body string) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	g.ServeHTTP(w, httptest.NewRequest(method, path, strings.NewReader(body)))
	return w
}
func TestContracts(t *testing.T) {
	g := fixture(t, func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("X-Forwarded-For") == "spoof" {
			t.Error("spoof trusted")
		}
		if r.Header.Get("Authorization") != "" {
			t.Error("token forwarded")
		}
		b, _ := io.ReadAll(r.Body)
		json.NewEncoder(w).Encode([]string{r.URL.Path, r.URL.RawQuery, string(b)})
	}, time.Second)
	for _, p := range []string{"/health", "/version", "/users", "/users/42", "/products", "/orders"} {
		w := request(g, "GET", p, "")
		if w.Code != 200 || w.Header().Get("X-Sentinel-Version") != "abc123" || w.Header().Get("X-Request-ID") == "" {
			t.Fatalf("%s: %d", p, w.Code)
		}
	}
	for _, p := range []string{"/usersXYZ", "/", "/unknown", "http://evil.test/anything"} {
		if w := request(g, "GET", p, ""); w.Code != 404 {
			t.Fatalf("boundary %s %d", p, w.Code)
		}
	}
	w := request(g, "POST", "/orders/42?q=hello", "payload")
	if !strings.Contains(w.Body.String(), `["/orders/42","q=hello","payload"]`) {
		t.Fatal(w.Body.String())
	}
	if w := request(g, "POST", "/users", ""); w.Code != 405 {
		t.Fatal(w.Code)
	}
	if w := request(g, "POST", "/orders", string(bytes.Repeat([]byte("x"), (1<<20)+1))); w.Code != 413 {
		t.Fatal(w.Code)
	}
	r := httptest.NewRequest("GET", "/users", nil)
	r.Header.Set("X-Forwarded-For", "spoof")
	r.Header.Set("Authorization", "Bearer fixture")
	g.ServeHTTP(httptest.NewRecorder(), r)
}
func TestErrors(t *testing.T) {
	g := fixture(t, func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(418) }, time.Second)
	if w := request(g, "GET", "/users", ""); w.Code != 418 {
		t.Fatal(w.Code)
	}
	u, _ := url.Parse("http://127.0.0.1:1")
	g.routes["users"].proxies[0].Rewrite = func(r *httputil.ProxyRequest) { r.SetURL(u) }
	if w := request(g, "GET", "/users", ""); w.Code != 502 {
		t.Fatal(w.Code)
	}
	slow := fixture(t, func(w http.ResponseWriter, r *http.Request) { time.Sleep(60 * time.Millisecond); w.WriteHeader(200) }, 10*time.Millisecond)
	if w := request(slow, "GET", "/users", ""); w.Code != 504 {
		t.Fatal(w.Code)
	}
}
func TestAdminAndLimiter(t *testing.T) {
	g := fixture(t, func(w http.ResponseWriter, r *http.Request) {}, time.Second)
	if w := request(g, "GET", "/admin/status", ""); w.Code != 401 {
		t.Fatal(w.Code)
	}
	r := httptest.NewRequest("GET", "/admin/status", nil)
	r.Header.Set("Authorization", "Bearer fixture")
	w := httptest.NewRecorder()
	g.ServeHTTP(w, r)
	if w.Code != 200 || strings.Contains(w.Body.String(), "fixture") || strings.Contains(w.Body.String(), "127.0.0.1") {
		t.Fatal(w.Body.String())
	}
	g.limiter = ratelimit.New(0.001, 1)
	request(g, "GET", "/users", "")
	if w := request(g, "GET", "/users", ""); w.Code != 429 || w.Header().Get("Retry-After") == "" {
		t.Fatal(w.Code)
	}
	if w := request(g, "GET", "/health", ""); w.Code != 200 {
		t.Fatal(w.Code)
	}
}
func TestRoundRobinParallel(t *testing.T) {
	g := fixture(t, func(w http.ResponseWriter, r *http.Request) { w.Write([]byte("A")) }, time.Second)
	b := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.Write([]byte("B")) }))
	defer b.Close()
	u, _ := url.Parse(b.URL)
	other := New(config.Config{Timeout: time.Second, RPS: 1000, Burst: 1000, Upstreams: map[string][]*url.URL{"users": {u}}}, g.log)
	defer other.Close()
	g.routes["users"].proxies = append(g.routes["users"].proxies, other.routes["users"].proxies[0])
	var wg sync.WaitGroup
	counts := map[string]int{}
	var mu sync.Mutex
	for i := 0; i < 100; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			w := request(g, "GET", "/users", "")
			mu.Lock()
			counts[w.Body.String()]++
			mu.Unlock()
		}()
	}
	wg.Wait()
	if counts["A"] != 50 || counts["B"] != 50 {
		t.Fatal(counts)
	}
}

func TestGatewayHeadersHaveSingleAuthoritativeValue(t *testing.T) {
	g := fixture(t, func(w http.ResponseWriter, r *http.Request) {
		w.Header().Add("X-Sentinel-Version", "untrusted-upstream")
		w.Header().Add("X-Request-ID", "untrusted-upstream")
		w.WriteHeader(200)
	}, time.Second)
	w := request(g, "GET", "/users", "")
	if values := w.Result().Header.Values("X-Sentinel-Version"); len(values) != 1 || values[0] != "abc123" {
		t.Fatalf("version values = %v", values)
	}
	if values := w.Result().Header.Values("X-Request-ID"); len(values) != 1 || values[0] == "untrusted-upstream" || values[0] == "" {
		t.Fatalf("request ID values = %v", values)
	}
}
