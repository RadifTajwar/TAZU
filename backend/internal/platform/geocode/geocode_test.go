package geocode

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func TestShortName(t *testing.T) {
	cases := []struct {
		name string
		addr map[string]string
		want string
	}{
		{"Chankharpul", map[string]string{"suburb": "Bangshal"}, "Chankharpul, Bangshal"},
		{"", map[string]string{"road": "Mirpur Road", "suburb": "Dhanmondi"}, "Mirpur Road, Dhanmondi"},
		{"", map[string]string{"neighbourhood": "Moghbazar"}, "Moghbazar"},
		{"Gulshan 1", map[string]string{"suburb": "Gulshan 1"}, "Gulshan 1"},
		{"", map[string]string{}, ""},
	}
	for _, c := range cases {
		if got := ShortName(c.name, c.addr); got != c.want {
			t.Errorf("ShortName(%q, %v) = %q, want %q", c.name, c.addr, got, c.want)
		}
	}
}

func TestReverse(t *testing.T) {
	calls := 0
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls++
		if r.URL.Path != "/reverse" || r.URL.Query().Get("lat") != "23.723600" || r.UserAgent() == "" {
			http.Error(w, "bad request", 400)
			return
		}
		_, _ = w.Write([]byte(`{"name":"","address":{"road":"North South Road","suburb":"Bangshal"}}`))
	}))
	defer srv.Close()
	g := New(srv.URL, "en", nil)
	g.gap = 10 * time.Millisecond
	name, err := g.Name(context.Background(), 23.7236, 90.3985)
	if err != nil || name != "North South Road, Bangshal" {
		t.Fatalf("Name = %q, %v", name, err)
	}
	if off, _ := New("", "", nil).Name(context.Background(), 1, 2); off != "" {
		t.Fatal("disabled geocoder returned a name")
	}
}

func TestRequestsAreSpacedOut(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write([]byte(`{"name":"X","address":{}}`))
	}))
	defer srv.Close()
	g := New(srv.URL, "en", nil)
	g.gap = 50 * time.Millisecond
	start := time.Now()
	for i := range 3 {
		if _, err := g.Name(context.Background(), 23.7+float64(i), 90.4); err != nil {
			t.Fatal(err)
		}
	}
	if time.Since(start) < 100*time.Millisecond {
		t.Fatalf("3 requests in %v: not spaced %v apart", time.Since(start), g.gap)
	}
}
