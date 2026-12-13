package proxy

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httputil"
	"sentinel/internal/config"
	"sentinel/internal/middleware"
	"sentinel/internal/ratelimit"
	"strings"
	"sync/atomic"
	"time"
)

type route struct {
	next    atomic.Uint64
	proxies []*httputil.ReverseProxy
}
type Gateway struct {
	config    config.Config
	routes    map[string]*route
	limiter   *ratelimit.Bucket
	log       *slog.Logger
	transport *http.Transport
}

func New(c config.Config, log *slog.Logger) *Gateway {
	tr := &http.Transport{Proxy: nil, DialContext: (&net.Dialer{Timeout: c.Timeout, KeepAlive: 30 * time.Second}).DialContext, ResponseHeaderTimeout: c.Timeout, IdleConnTimeout: 30 * time.Second, MaxIdleConns: 100, MaxIdleConnsPerHost: 20, ForceAttemptHTTP2: true, TLSHandshakeTimeout: c.Timeout}
	g := &Gateway{config: c, routes: map[string]*route{}, limiter: ratelimit.New(c.RPS, c.Burst), log: log, transport: tr}
	for name, urls := range c.Upstreams {
		rt := &route{}
		for _, u := range urls {
			target := u
			p := &httputil.ReverseProxy{Transport: tr, Rewrite: func(pr *httputil.ProxyRequest) {
				pr.SetURL(target)
				pr.Out.Host = target.Host
				pr.Out.Header.Del("Forwarded")
				pr.Out.Header.Del("X-Forwarded-For")
				pr.Out.Header.Del("X-Forwarded-Host")
				pr.Out.Header.Del("X-Forwarded-Proto")
				pr.Out.Header.Del("Authorization")
				pr.SetXForwarded()
			}, ErrorHandler: func(w http.ResponseWriter, r *http.Request, e error) {
				status := 502
				var ne net.Error
				category := "upstream_connection"
				if errors.Is(e, context.DeadlineExceeded) || (errors.As(e, &ne) && ne.Timeout()) {
					status = 504
					category = "upstream_timeout"
				}
				if rec, ok := w.(*middleware.Recorder); ok {
					rec.Category = category
				}
				reply(w, status, map[string]string{"error": http.StatusText(status)})
			}, ModifyResponse: func(r *http.Response) error {
				// Gateway headers are already set on the response writer.
				// Strip upstream copies so ReverseProxy cannot append duplicate values.
				r.Header.Del("X-Sentinel-Version")
				r.Header.Del("X-Request-ID")
				return nil
			}, ErrorLog: slog.NewLogLogger(log.Handler(), slog.LevelDebug)}
			rt.proxies = append(rt.proxies, p)
		}
		g.routes[name] = rt
	}
	return g
}
func reply(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}
func (g *Gateway) Close() { g.transport.CloseIdleConnections() }
func (g *Gateway) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	start := time.Now()
	var id [16]byte
	_, _ = rand.Read(id[:])
	rid := hex.EncodeToString(id[:])
	r.Header.Set("X-Request-ID", rid)
	w.Header().Set("X-Request-ID", rid)
	w.Header().Set("X-Sentinel-Version", g.config.Version)
	rec := &middleware.Recorder{ResponseWriter: w}
	routeName := "unmatched"
	defer func() {
		status := rec.Status
		if status == 0 {
			status = 200
		}
		attrs := []any{"request_id", rid, "method", r.Method, "route", routeName, "status", status, "duration_ms", float64(time.Since(start).Microseconds()) / 1000, "version", g.config.Version}
		if rec.Category != "" {
			attrs = append(attrs, "error_category", rec.Category)
		}
		g.log.Info("request", attrs...)
	}()
	if r.Method == "GET" && r.URL.Path == "/health" {
		routeName = "health"
		reply(rec, 200, map[string]string{"status": "ok"})
		return
	}
	if r.Method == "GET" && r.URL.Path == "/version" {
		routeName = "version"
		reply(rec, 200, map[string]string{"version": g.config.Version, "git_sha": g.config.Version})
		return
	}
	if !g.limiter.Allow() {
		rec.Header().Set("Retry-After", "1")
		reply(rec, 429, map[string]string{"error": "rate limited"})
		return
	}
	if r.URL.Path == "/admin/status" {
		routeName = "admin"
		actual := sha256.Sum256([]byte(r.Header.Get("Authorization")))
		expected := sha256.Sum256([]byte("Bearer " + g.config.AdminToken))
		if g.config.AdminToken == "" || subtle.ConstantTimeCompare(actual[:], expected[:]) != 1 {
			reply(rec, 401, map[string]string{"error": "unauthorized"})
			return
		}
		if r.Method != "GET" {
			reply(rec, 405, map[string]string{"error": "method not allowed"})
			return
		}
		reply(rec, 200, map[string]any{"version": g.config.Version, "routes": []string{"users", "products", "orders"}})
		return
	}
	for name, rt := range g.routes {
		if r.URL.Path != "/"+name && !strings.HasPrefix(r.URL.Path, "/"+name+"/") {
			continue
		}
		routeName = name
		if r.Method != "GET" && !(name == "orders" && r.Method == "POST") {
			reply(rec, 405, map[string]string{"error": "method not allowed"})
			return
		}
		// Buffer a bounded body before proxying so oversized chunked bodies reliably return 413.
		if r.Body != nil {
			body, e := io.ReadAll(io.LimitReader(r.Body, (1<<20)+1))
			_ = r.Body.Close()
			if e != nil {
				reply(rec, 400, map[string]string{"error": "invalid body"})
				return
			}
			if len(body) > 1<<20 {
				reply(rec, 413, map[string]string{"error": "body too large"})
				return
			}
			r.Body = io.NopCloser(strings.NewReader(string(body)))
			r.ContentLength = int64(len(body))
		}
		ctx, cancel := context.WithTimeout(r.Context(), g.config.Timeout)
		defer cancel()
		rt.proxies[(rt.next.Add(1)-1)%uint64(len(rt.proxies))].ServeHTTP(rec, r.WithContext(ctx))
		return
	}
	reply(rec, 404, map[string]string{"error": "route not found"})
}
