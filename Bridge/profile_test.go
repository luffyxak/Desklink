package main

import (
	"crypto/sha256"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func offerCall(o *profileOffer, method, path, remote string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(method, "http://192.168.1.5:49270"+path, nil)
	r.RemoteAddr = remote
	w := httptest.NewRecorder()
	o.ServeHTTP(w, r)
	return w
}

func TestProfileOfferServesOnlyItsPath(t *testing.T) {
	_, subnet, _ := net.ParseCIDR("192.168.1.0/24")
	o, err := newProfileOffer([]byte("<plist/>"), subnet)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasSuffix(o.path, "/DeskLink.mobileconfig") || len(o.path) < 30 {
		t.Fatal("weak path", o.path)
	}
	w := offerCall(o, "GET", o.path, "192.168.1.20:5000")
	if w.Code != 200 || w.Body.String() != "<plist/>" || w.Header().Get("Content-Type") != "application/x-apple-aspen-config" {
		t.Fatal(w.Code, w.Header())
	}
	for _, tc := range []struct{ method, path, remote string }{
		{"GET", "/DeskLink.mobileconfig", "192.168.1.20:5000"},
		{"GET", o.path + "x", "192.168.1.20:5000"},
		{"POST", o.path, "192.168.1.20:5000"},
		{"GET", o.path, "10.0.0.8:5000"},
	} {
		if w := offerCall(o, tc.method, tc.path, tc.remote); w.Code != 404 {
			t.Fatal(tc, w.Code)
		}
	}
	o.until = time.Now().Add(-time.Second)
	if w := offerCall(o, "GET", o.path, "192.168.1.20:5000"); w.Code != 404 {
		t.Fatal("expired offer still served")
	}
	other, _ := newProfileOffer([]byte("x"), subnet)
	if other.path == o.path {
		t.Fatal("paths repeat")
	}
}

func TestProfileOfferListenAndStop(t *testing.T) {
	_, subnet, _ := net.ParseCIDR("127.0.0.0/8")
	o, _ := newProfileOffer([]byte("profile"), subnet)
	url, err := o.listen(net.ParseIP("127.0.0.1"))
	if err != nil {
		t.Skip("port in use:", err)
	}
	r, err := http.Get(url)
	if err != nil {
		t.Fatal(err)
	}
	body, _ := io.ReadAll(r.Body)
	r.Body.Close()
	if r.StatusCode != 200 || string(body) != "profile" {
		t.Fatal(r.StatusCode, string(body))
	}
	o.stop()
	client := http.Client{Timeout: time.Second}
	if r, err := client.Get(url); err == nil {
		r.Body.Close()
		t.Fatal("server still answering after stop")
	}
}

func TestFingerprintMatchesIOSLayout(t *testing.T) {
	der := []byte("certificate")
	sum := sha256.Sum256(der)
	want := fmt.Sprintf("%02X %02X %02X", sum[0], sum[1], sum[2])
	if got := fingerprint(der, 3); got != want {
		t.Fatal(got, want)
	}
}

func TestPickNetworkPrefersPrivateRunningInterface(t *testing.T) {
	mk := func(cidr string) *net.IPNet {
		ip, n, _ := net.ParseCIDR(cidr)
		n.IP = ip
		return n
	}
	up := net.FlagUp | net.FlagRunning
	got, err := pickNetwork([]candidate{
		{"lo0", up, mk("127.0.0.1/8")},
		{"en0", net.FlagUp, mk("192.168.50.2/24")},
		{"en1", up, mk("169.254.10.2/16")},
		{"en3", up, mk("fe80::1/64")},
		{"en5", up | net.FlagPointToPoint, mk("10.9.0.2/24")},
		{"en7", up, mk("192.168.1.30/24")},
	})
	if err != nil || got.IP.String() != "192.168.1.30" {
		t.Fatal(got, err)
	}
	got, err = pickNetwork([]candidate{{"en1", up, mk("169.254.10.2/16")}})
	if err != nil || got.IP.String() != "169.254.10.2" {
		t.Fatal("link-local fallback", got, err)
	}
	if _, err = pickNetwork([]candidate{{"en0", up, mk("8.8.8.8/24")}}); err == nil {
		t.Fatal("accepted public address")
	}
}

func TestNewInputKinds(t *testing.T) {
	s := testSession(true)
	c := pair(t, s)
	<-s.events
	for _, body := range []string{`{"kind":"move","x":0.5,"y":0.25}`, `{"kind":"key","key":"lock"}`, `{"kind":"key","key":"missionControl"}`, `{"kind":"key","key":"closeWindow"}`} {
		if w := call(s, "POST", "/input", body, c); w.Code != 204 {
			t.Fatal(body, w.Code)
		}
		<-s.events
	}
}

func TestPairedEventDoesNotBlockWhenQueueIsFull(t *testing.T) {
	s := testSession(true)
	for range cap(s.events) {
		s.events <- event{Kind: "input"}
	}
	done := make(chan int, 1)
	go func() { done <- call(s, "POST", "/pair", `{"code":"`+s.code+`"}`, nil).Code }()
	select {
	case code := <-done:
		if code != 204 {
			t.Fatal(code)
		}
	case <-time.After(time.Second):
		t.Fatal("pairing blocked on a full event queue")
	}
}
