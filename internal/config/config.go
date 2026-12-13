package config

import (
	"fmt"
	"net/url"
	"os"
	"strconv"
	"strings"
	"time"
)

type Config struct {
	Port, Version, AdminToken, LogLevel string
	Upstreams                           map[string][]*url.URL
	Timeout                             time.Duration
	RPS                                 float64
	Burst                               int
}

func Load() (Config, error) {
	c := Config{Port: env("PORT", "8080"), Version: env("APP_VERSION", "local"), AdminToken: os.Getenv("ADMIN_TOKEN"), LogLevel: env("LOG_LEVEL", "info"), Upstreams: map[string][]*url.URL{}}
	port, e := strconv.Atoi(c.Port)
	if e != nil || port < 1 || port > 65535 {
		return c, fmt.Errorf("invalid PORT")
	}
	c.Timeout, e = time.ParseDuration(env("UPSTREAM_TIMEOUT", "3s"))
	if e != nil || c.Timeout <= 0 || c.Timeout > 20*time.Second {
		return c, fmt.Errorf("UPSTREAM_TIMEOUT must be positive and at most 20s")
	}
	c.RPS, e = strconv.ParseFloat(env("RATE_LIMIT_RPS", "100"), 64)
	if e != nil || !(c.RPS > 0) || c.RPS > 1e6 {
		return c, fmt.Errorf("invalid RATE_LIMIT_RPS")
	}
	c.Burst, e = strconv.Atoi(env("RATE_LIMIT_BURST", "200"))
	if e != nil || c.Burst < 1 || c.Burst > 1000000 {
		return c, fmt.Errorf("invalid RATE_LIMIT_BURST")
	}
	for _, name := range []string{"users", "products", "orders"} {
		raw := os.Getenv(strings.ToUpper(name) + "_UPSTREAMS")
		if raw == "" {
			return c, fmt.Errorf("%s_UPSTREAMS is required", strings.ToUpper(name))
		}
		for _, item := range strings.Split(raw, ",") {
			u, err := url.Parse(strings.TrimSpace(item))
			if err != nil || u.Hostname() == "" || (u.Scheme != "http" && u.Scheme != "https") || u.User != nil || u.RawQuery != "" || u.Fragment != "" || (u.Path != "" && u.Path != "/") {
				return c, fmt.Errorf("invalid upstream for %s", name)
			}
			c.Upstreams[name] = append(c.Upstreams[name], u)
		}
	}
	return c, nil
}
func env(k, d string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return d
}
