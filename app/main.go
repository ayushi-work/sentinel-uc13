package main

import (
	"fmt"
	"net/http"
	"os"
)

func main() {
	version := os.Getenv("APP_VERSION")
	if version == "" {
		version = "dev"
	}
	fault := os.Getenv("FAULT") == "true" // set only for the rollback demo

	http.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		// Always healthy, so ECS and the ALB keep the task and only real traffic sees the fault.
		fmt.Fprint(w, "ok")
	})
	http.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if fault {
			http.Error(w, "simulated fault", http.StatusInternalServerError)
			return
		}
		fmt.Fprintf(w, "hello from version %s", version)
	})
	http.ListenAndServe(":8080", nil)
}
