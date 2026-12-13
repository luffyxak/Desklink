package main

import (
	"bytes"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

func testSession(control bool) *session {
	_, n, _ := net.ParseCIDR("127.0.0.0/8")
	return newSession("desk.local:49271", n, control)
}
func call(s *session, method, path, body string, c *http.Cookie) *httptest.ResponseRecorder {
	r := httptest.NewRequest(method, "https://"+s.host+path, strings.NewReader(body))
	r.RemoteAddr = "127.0.0.1:53000"
	r.Header.Set("Origin", "https://"+s.host)
	r.Header.Set("Content-Type", "application/json")
	if c != nil {
		r.AddCookie(c)
	}
	w := httptest.NewRecorder()
	s.serve(w, r)
	return w
}
func pair(t *testing.T, s *session) *http.Cookie {
	t.Helper()
	w := call(s, "POST", "/pair", `{"code":"`+s.code+`"}`, nil)
	if w.Code != 204 {
		t.Fatal(w.Code, w.Body.String())
	}
	c := w.Result().Cookies()[0]
	if !c.Secure || !c.HttpOnly || c.SameSite != http.SameSiteStrictMode || len(c.Value) < 40 {
		t.Fatal("invalid session cookie")
	}
	return c
}
func TestPairViewControlAndEnd(t *testing.T) {
	s := testSession(true)
	for _, path := range []string{"/frame?after=0", "/state"} {
		if w := call(s, "GET", path, "", nil); w.Code != 401 {
			t.Fatal(path, w.Code)
		}
	}
	pin := s.code
	c := pair(t, s)
	if w := call(s, "POST", "/pair", `{"code":"`+pin+`"}`, nil); w.Code != 409 {
		t.Fatal("pair reused")
	}
	if e := <-s.events; e.Kind != "paired" {
		t.Fatal(e)
	}
	s.publish([]byte("frame-a"))
	w := call(s, "GET", "/frame?after=0", "", c)
	if w.Code != 200 || w.Body.String() != "frame-a" || w.Header().Get("X-Frame") != "1" {
		t.Fatal(w.Code)
	}
	w = call(s, "POST", "/input", `{"kind":"drag","x":0.2,"y":0.1,"endX":1,"endY":0.8}`, c)
	if w.Code != 204 {
		t.Fatal(w.Code)
	}
	if e := <-s.events; e.Input.EndY != .8 || e.Input.X != .2 {
		t.Fatal("coordinate round trip")
	}
	if w = call(s, "POST", "/end", "{}", c); w.Code != 204 {
		t.Fatal(w.Code)
	}
	for _, tc := range []struct{ method, path, body string }{{"GET", "/frame?after=0", ""}, {"POST", "/input", `{"kind":"tap"}`}} {
		if w = call(s, tc.method, tc.path, tc.body, c); w.Code != 410 {
			t.Fatal(tc, w.Code)
		}
	}
}
func TestPairingExpiresAndLocksAfterFiveErrors(t *testing.T) {
	s := testSession(false)
	for range 5 {
		if w := call(s, "POST", "/pair", `{"code":"invalid"}`, nil); w.Code != 403 {
			t.Fatal(w.Code)
		}
	}
	if !s.closed {
		t.Fatal("attempt budget")
	}
	s = testSession(false)
	s.pairUntil = time.Now().Add(-time.Second)
	if w := call(s, "POST", "/pair", `{"code":"`+s.code+`"}`, nil); w.Code != 410 {
		t.Fatal(w.Code)
	}
}
func TestViewOnlyValidationAndIdle(t *testing.T) {
	s := testSession(false)
	c := pair(t, s)
	if w := call(s, "POST", "/input", `{"kind":"tap"}`, c); w.Code != 403 {
		t.Fatal(w.Code)
	}
	s.control = true
	for _, body := range []string{`{"kind":"tap","x":1.01}`, `{"kind":"key","key":"custom"}`, `{"kind":"text","text":""}`, `{"kind":"tap","unknown":1}`, `{}{}`} {
		if w := call(s, "POST", "/input", body, c); w.Code != 400 {
			t.Fatal(body, w.Code)
		}
	}
	s.idle = time.Now().Add(-time.Second)
	if w := call(s, "GET", "/state", "", c); w.Code != 410 {
		t.Fatal(w.Code)
	}
}
func TestIdentityPersistenceAndHostname(t *testing.T) {
	dir := t.TempDir()
	host := "desk.local"
	first, err := identity(dir, host)
	if err != nil {
		t.Fatal(err)
	}
	second, err := identity(dir, host)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(first.Certificate[0], second.Certificate[0]) {
		t.Fatal("identity changed")
	}
	der, err := os.ReadFile(filepath.Join(dir, "DeskLink.cer"))
	if err != nil {
		t.Fatal(err)
	}
	root, err := x509.ParseCertificate(der)
	if err != nil {
		t.Fatal(err)
	}
	pool := x509.NewCertPool()
	pool.AddCert(root)
	server := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { io.WriteString(w, "hello") }))
	server.TLS = &tls.Config{Certificates: []tls.Certificate{first}, MinVersion: tls.VersionTLS13}
	server.StartTLS()
	defer server.Close()
	client := http.Client{Transport: &http.Transport{TLSClientConfig: &tls.Config{RootCAs: pool, ServerName: host, MinVersion: tls.VersionTLS13}}}
	defer client.CloseIdleConnections()
	r, err := client.Get(server.URL)
	if err != nil {
		t.Fatal(err)
	}
	r.Body.Close()
	if r.TLS.Version != tls.VersionTLS13 || len(r.TLS.VerifiedChains) == 0 {
		t.Fatal("TLS authentication failed")
	}
	if first.Leaf.VerifyHostname("other.local") == nil {
		t.Fatal("accepted unrelated host")
	}
	fi, _ := os.Stat(filepath.Join(dir, "identity.json"))
	if fi.Mode().Perm() != 0600 {
		t.Fatal(fi.Mode())
	}
}
func TestOriginAndSubnet(t *testing.T) {
	for _, tc := range []struct{ host, origin, remote string }{
		{"desk.local:49271", "https://example.com", "127.0.0.1:50"}, {"other.local", "https://desk.local:49271", "127.0.0.1:50"}, {"desk.local:49271", "https://desk.local:49271", "192.168.1.10:50"},
	} {
		s := testSession(true)
		r := httptest.NewRequest("POST", "/pair", strings.NewReader("{}"))
		r.Host = tc.host
		r.RemoteAddr = tc.remote
		r.Header.Set("Origin", tc.origin)
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		s.serve(w, r)
		if w.Code != 403 {
			t.Fatal(tc, w.Code)
		}
	}
}
func TestConcurrentPairAndFrameRevocation(t *testing.T) {
	s := testSession(true)
	payload := `{"code":"` + s.code + `"}`
	var wg sync.WaitGroup
	outcomes := make(chan *httptest.ResponseRecorder, 2)
	for range 2 {
		wg.Add(1)
		go func() { defer wg.Done(); outcomes <- call(s, "POST", "/pair", payload, nil) }()
	}
	wg.Wait()
	close(outcomes)
	var c *http.Cookie
	for w := range outcomes {
		if w.Code == 204 {
			if c != nil {
				t.Fatal("two successful pairs")
			}
			c = w.Result().Cookies()[0]
		} else if w.Code != 409 {
			t.Fatal(w.Code)
		}
	}
	if c == nil {
		t.Fatal("missing successful pair")
	}
	waiting := make(chan *httptest.ResponseRecorder, 1)
	go func() { waiting <- call(s, "GET", "/frame?after=0", "", c) }()
	call(s, "POST", "/end", "{}", c)
	select {
	case w := <-waiting:
		if w.Code != 410 {
			t.Fatal(w.Code)
		}
	case <-time.After(time.Second):
		t.Fatal("frame worker did not stop")
	}
}
func TestWireFormat(t *testing.T) {
	data, err := json.Marshal(event{Kind: "input", Input: &input{Kind: "tap", X: .3, Y: .7}})
	if err != nil || !bytes.Contains(data, []byte(`"EndX":0`)) || !bytes.Contains(data, []byte(`"kind":"tap"`)) {
		t.Fatal("native input contract")
	}
}

func TestAppsListIconAndOpen(t *testing.T) {
	s := testSession(true)
	c := pair(t, s)
	<-s.events
	w := call(s, "GET", "/apps", "", c)
	var got struct {
		Ready bool
		Apps  []struct {
			ID   int
			Name string
			Icon bool
		}
	}
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil || got.Ready || len(got.Apps) != 0 {
		t.Fatal("apps before the Mac sends its list", w.Code, w.Body.String())
	}
	if w = call(s, "POST", "/input", `{"kind":"open","app":0}`, c); w.Code != 400 {
		t.Fatal("opened an app that was never listed", w.Code)
	}
	icon := append([]byte("\x89PNG\r\n\x1a\n"), 1, 2, 3)
	if err := s.setApps([]app{{Name: "Safari", Icon: icon}, {Name: "Notes", Icon: []byte("not a png")}}); err != nil {
		t.Fatal(err)
	}
	w = call(s, "GET", "/apps", "", c)
	if json.Unmarshal(w.Body.Bytes(), &got) != nil || !got.Ready || len(got.Apps) != 2 || got.Apps[1].Name != "Notes" || !got.Apps[0].Icon || got.Apps[1].Icon {
		t.Fatal("app list", w.Body.String())
	}
	if w = call(s, "GET", "/appicon?id=0", "", c); w.Code != 200 || !bytes.Equal(w.Body.Bytes(), icon) || w.Header().Get("Content-Type") != "image/png" {
		t.Fatal("icon", w.Code)
	}
	for _, q := range []string{"1", "2", "-1", "x"} {
		if w = call(s, "GET", "/appicon?id="+q, "", c); w.Code != 404 {
			t.Fatal("icon", q, w.Code)
		}
	}
	if w = call(s, "POST", "/input", `{"kind":"open","app":1}`, c); w.Code != 204 {
		t.Fatal(w.Code)
	}
	if e := <-s.events; e.Input.Kind != "open" || e.Input.App != 1 {
		t.Fatal("open round trip", e.Input)
	}
	for _, body := range []string{`{"kind":"open","app":2}`, `{"kind":"open","app":-1}`} {
		if w = call(s, "POST", "/input", body, c); w.Code != 400 {
			t.Fatal(body, w.Code)
		}
	}
	if err := s.setApps([]app{{Name: ""}}); err == nil {
		t.Fatal("accepted an app with no name")
	}
	if err := s.setApps(make([]app, maxApps+1)); err == nil {
		t.Fatal("accepted too many apps")
	}
}

func TestAppsNeedControl(t *testing.T) {
	s := testSession(false)
	c := pair(t, s)
	s.setApps([]app{{Name: "Safari", Icon: []byte("\x89PNG\r\n\x1a\n")}})
	if w := call(s, "GET", "/apps", "", c); w.Code != 403 {
		t.Fatal(w.Code)
	}
	if w := call(s, "GET", "/appicon?id=0", "", c); w.Code != 404 {
		t.Fatal(w.Code)
	}
	if w := call(s, "GET", "/apps", "", nil); w.Code != 401 {
		t.Fatal("apps without pairing", w.Code)
	}
}

func TestKeyRepeatCount(t *testing.T) {
	s := testSession(true)
	c := pair(t, s)
	<-s.events
	if w := call(s, "POST", "/input", `{"kind":"key","key":"delete","count":12}`, c); w.Code != 204 {
		t.Fatal(w.Code)
	}
	if e := <-s.events; e.Input.Count != 12 || e.Input.Key != "delete" {
		t.Fatal("count round trip", e.Input)
	}
	for _, body := range []string{`{"kind":"key","key":"delete","count":501}`, `{"kind":"key","key":"delete","count":-1}`} {
		if w := call(s, "POST", "/input", body, c); w.Code != 400 {
			t.Fatal(body, w.Code)
		}
	}
}
