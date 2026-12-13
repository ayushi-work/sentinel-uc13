package main

import (
	"context"
	"fmt"
	"net"
	"os"
	"os/signal"
	"sentinel/internal/mock"
	"sentinel/internal/server"
	"syscall"
)

func main() {
	name := os.Getenv("SERVICE_NAME")
	if name != "users" && name != "products" && name != "orders" {
		fmt.Fprintln(os.Stderr, "SERVICE_NAME must be users, products or orders")
		os.Exit(1)
	}
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	ctx, cancel := signal.NotifyContext(context.Background(), syscall.SIGTERM, syscall.SIGINT)
	defer cancel()
	l, e := net.Listen("tcp", ":"+port)
	if e == nil {
		e = server.Run(ctx, server.New(":"+port, mock.Handler(name)), l)
	}
	if e != nil {
		fmt.Fprintln(os.Stderr, e)
		os.Exit(1)
	}
}
