package mock

import (
	"encoding/json"
	"io"
	"net/http"
	"os"
)

func Handler(service string) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		if r.URL.Path == "/health" {
			json.NewEncoder(w).Encode(map[string]string{"status": "ok"})
			return
		}
		host, _ := os.Hostname()
		body, _ := io.ReadAll(io.LimitReader(r.Body, 1<<20))
		json.NewEncoder(w).Encode(map[string]any{"service": service, "path": r.URL.Path, "method": r.Method, "query": r.URL.Query(), "payload": map[string]string{"message": "mock " + service}, "body": string(body), "instance": host})
	})
}
