package main

import (
	"context"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"os"
	"os/signal"
	"sentinel/internal/config"
	"sentinel/internal/proxy"
	"sentinel/internal/server"
	"syscall"
	"time"
)

var version = "local"

func main() {
	if len(os.Args) > 1 && os.Args[1] == "healthcheck" {
		port := os.Getenv("PORT")
		if port == "" {
			port = "8080"
		}
		c := http.Client{Timeout: 2 * time.Second}
		r, e := c.Get("http://127.0.0.1:" + port + "/health")
		if e != nil {
			os.Exit(1)
		}
		r.Body.Close()
		if r.StatusCode != 200 {
			os.Exit(1)
		}
		return
	}
	if os.Getenv("APP_VERSION") == "" {
		os.Setenv("APP_VERSION", version)
	}
	c, e := config.Load()
	if e != nil {
		fmt.Fprintln(os.Stderr, e)
		os.Exit(1)
	}
	level := slog.LevelInfo
	if e = level.UnmarshalText([]byte(c.LogLevel)); e != nil {
		fmt.Fprintln(os.Stderr, "invalid LOG_LEVEL")
		os.Exit(1)
	}
	log := slog.New(slog.NewJSONHandler(os.Stdout, &slog.HandlerOptions{Level: level}))
	g := proxy.New(c, log)
	defer g.Close()
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()
	l, e := net.Listen("tcp", ":"+c.Port)
	if e != nil {
		log.Error("listen failed")
		os.Exit(1)
	}
	log.Info("gateway ready", "port", c.Port, "version", c.Version)
	if e = server.Run(ctx, server.New(":"+c.Port, g), l); e != nil {
		log.Error("server failed", "error", e)
		os.Exit(1)
	}
}
