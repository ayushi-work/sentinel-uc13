package ratelimit

import (
	"sync"
	"time"
)

type Bucket struct {
	mu                     sync.Mutex
	rate, capacity, tokens float64
	last                   time.Time
}

func New(rate float64, burst int) *Bucket {
	return &Bucket{rate: rate, capacity: float64(burst), tokens: float64(burst), last: time.Now()}
}
func (b *Bucket) Allow() bool {
	b.mu.Lock()
	defer b.mu.Unlock()
	now := time.Now()
	b.tokens = min(b.capacity, b.tokens+now.Sub(b.last).Seconds()*b.rate)
	b.last = now
	if b.tokens < 1 {
		return false
	}
	b.tokens--
	return true
}
