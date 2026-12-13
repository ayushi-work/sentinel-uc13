package main

import (
	"fmt"
	"net/http"
	"os"
)

// newMux builds the routes. With fault=true the real route fails but /health still passes,
// so ECS and the ALB keep the task and only real traffic sees the fault (used for the rollback demo).
func newMux(greeting, version string, fault bool) *http.ServeMux {
	mux := http.NewServeMux()
	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprint(w, "ok")
	})
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if fault {
			http.Error(w, "simulated fault", http.StatusInternalServerError)
			return
		}
		fmt.Fprintf(w, "%s from version %s", greeting, version)
	})
	return mux
}

func main() {
	// GREETING comes from SSM Parameter Store, injected by ECS.
	http.ListenAndServe(":8080", newMux(os.Getenv("GREETING"), os.Getenv("APP_VERSION"), os.Getenv("FAULT") == "true"))
}
