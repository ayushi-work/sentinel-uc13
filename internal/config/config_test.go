package config

import "testing"

func TestLoad(t *testing.T) {
	for _, k := range []string{"USERS_UPSTREAMS", "PRODUCTS_UPSTREAMS", "ORDERS_UPSTREAMS"} {
		t.Setenv(k, "http://localhost:8080")
	}
	t.Setenv("PORT", "8080")
	if _, e := Load(); e != nil {
		t.Fatal(e)
	}
	for _, v := range []string{"ftp://localhost", "http://user:secret@localhost", "http://localhost?a=b", "http://localhost/base", ""} {
		t.Setenv("USERS_UPSTREAMS", v)
		if _, e := Load(); e == nil {
			t.Fatalf("accepted %q", v)
		}
	}
}
