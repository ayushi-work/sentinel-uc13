package server

import (
	"context"
	"net"
	"net/http"
	"testing"
	"time"
)

func TestShutdownDrains(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	l, e := net.Listen("tcp", "127.0.0.1:0")
	if e != nil {
		t.Fatal(e)
	}
	started := make(chan struct{})
	release := make(chan struct{})
	done := make(chan error, 1)
	go func() {
		done <- Run(ctx, New("", http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { close(started); <-release; w.Write([]byte("ok")) })), l)
	}()
	client := make(chan error, 1)
	go func() {
		r, e := http.Get("http://" + l.Addr().String())
		if e == nil {
			r.Body.Close()
		}
		client <- e
	}()
	<-started
	cancel()
	select {
	case <-done:
		t.Fatal("did not drain")
	case <-time.After(20 * time.Millisecond):
	}
	close(release)
	if e := <-client; e != nil {
		t.Fatal(e)
	}
	if e := <-done; e != nil {
		t.Fatal(e)
	}
}
