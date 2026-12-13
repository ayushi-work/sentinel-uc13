package middleware

import (
	"net/http"
)

type Recorder struct {
	http.ResponseWriter
	Status   int
	Category string
}

func (r *Recorder) WriteHeader(s int) {
	if r.Status != 0 {
		return
	}
	r.Status = s
	r.ResponseWriter.WriteHeader(s)
}
func (r *Recorder) Write(p []byte) (int, error) {
	if r.Status == 0 {
		r.WriteHeader(200)
	}
	return r.ResponseWriter.Write(p)
}
func (r *Recorder) Unwrap() http.ResponseWriter { return r.ResponseWriter }
