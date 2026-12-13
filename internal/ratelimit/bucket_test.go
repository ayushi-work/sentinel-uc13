package ratelimit

import (
	"testing"
	"time"
)

func TestRefill(t *testing.T) {
	b := New(100, 1)
	if !b.Allow() || b.Allow() {
		t.Fatal("burst")
	}
	time.Sleep(20 * time.Millisecond)
	if !b.Allow() {
		t.Fatal("refill")
	}
}
