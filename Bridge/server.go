package main

import (
	"bytes"
	"crypto/rand"
	"crypto/subtle"
	"crypto/tls"
	"embed"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"math/big"
	"net"
	"net/http"
	"strconv"
	"sync"
	"time"
)

//go:embed web/*
var assets embed.FS

const lifetime = time.Hour
const idleLimit = 90 * time.Second
const cookieName = "__Host-desklink"

type input struct {
	Kind             string `json:"kind"`
	X, Y, EndX, EndY float64
	Delta            int    `json:"delta"`
	Text             string `json:"text"`
	Key              string `json:"key"`
	Count            int    `json:"count"`
	App              int    `json:"app"`
}

// app is one launchable Mac app. The Mac sends the list; the viewer opens an app by its index.
type app struct {
	Name string `json:"name"`
	Icon []byte `json:"icon"`
}

const maxApps = 1500
const maxIconBytes = 64 * 1024

type event struct {
	Kind   string `json:"kind"`
	Detail string `json:"detail,omitempty"`
	Input  *input `json:"input,omitempty"`
}
type session struct {
	mu                       sync.Mutex
	host, code, token        string
	attempts                 int
	pairUntil, expires, idle time.Time
	closed, control          bool
	reason                   string
	subnet                   *net.IPNet
	http                     *http.Server
	events                   chan event
	frame                    []byte
	seq                      uint64
	changed                  chan struct{}
	apps                     []app
	appsReady                bool
}

func newSession(host string, subnet *net.IPNet, control bool) *session {
	n, err := rand.Int(rand.Reader, big.NewInt(100000000))
	if err != nil {
		panic(err)
	}
	return &session{host: host, subnet: subnet, control: control, code: fmt.Sprintf("%08d", n), pairUntil: time.Now().Add(3 * time.Minute), changed: make(chan struct{}), events: make(chan event, 64)}
}

func (s *session) invalidate(reason string) { // caller holds mu
	if s.closed {
		return
	}
	s.closed = true
	s.reason = reason
	s.token = ""
	s.code = ""
	s.frame = nil
	close(s.changed)
}
func (s *session) checkTime() {
	now := time.Now()
	if s.token == "" && now.After(s.pairUntil) {
		s.invalidate("Pairing timed out. Start a new session.")
	}
	if s.token != "" && (now.After(s.expires) || now.After(s.idle)) {
		s.invalidate("Your viewing session expired.")
	}
}
func (s *session) valid(r *http.Request) bool { // caller holds mu
	s.checkTime()
	c, err := r.Cookie(cookieName)
	return !s.closed && s.token != "" && err == nil && subtle.ConstantTimeCompare([]byte(c.Value), []byte(s.token)) == 1
}
func (s *session) publish(frame []byte) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed || s.token == "" {
		return
	}
	s.frame = frame
	s.seq++
	close(s.changed)
	s.changed = make(chan struct{})
}

// setApps stores the Mac's app list. Entries with an empty or oversized name are rejected
// so the viewer never shows an app the Mac cannot open by the same index.
func (s *session) setApps(list []app) error {
	if len(list) > maxApps {
		return fmt.Errorf("too many apps")
	}
	for i := range list {
		if list[i].Name == "" || len(list[i].Name) > 256 {
			return fmt.Errorf("invalid app name")
		}
		if len(list[i].Icon) > maxIconBytes || (len(list[i].Icon) > 0 && !bytes.HasPrefix(list[i].Icon, pngMagic)) {
			list[i].Icon = nil
		}
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return nil
	}
	s.apps = list
	s.appsReady = true
	return nil
}

var pngMagic = []byte("\x89PNG\r\n\x1a\n")

func (s *session) serve(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Referrer-Policy", "no-referrer")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Content-Security-Policy", "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' blob:; connect-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'")
	ip, _, _ := net.SplitHostPort(r.RemoteAddr)
	if r.Host != s.host || !s.subnet.Contains(net.ParseIP(ip)) {
		http.Error(w, "Local connections only", 403)
		return
	}
	if r.Method == http.MethodPost && (r.Header.Get("Origin") != "https://"+s.host || r.Header.Get("Content-Type") != "application/json") {
		http.Error(w, "Invalid origin or content type", 403)
		return
	}
	if r.Method == http.MethodGet {
		files := map[string][2]string{"/": {"index.html", "text/html; charset=utf-8"}, "/app.js": {"app.js", "text/javascript"}, "/keys.js": {"keys.js", "text/javascript"}, "/style.css": {"style.css", "text/css"}, "/icon.png": {"icon.png", "image/png"}, "/manifest.webmanifest": {"manifest.webmanifest", "application/manifest+json"}}
		if f, ok := files[r.URL.Path]; ok {
			b, err := assets.ReadFile("web/" + f[0])
			if err != nil {
				http.NotFound(w, r)
				return
			}
			w.Header().Set("Content-Type", f[1])
			w.Write(b)
			return
		}
	}
	var pair struct{ Code string }
	var in input
	if r.Method == "POST" {
		switch r.URL.Path {
		case "/pair":
			if !decode(w, r, &pair) {
				return
			}
		case "/input":
			if !decode(w, r, &in) {
				return
			}
		}
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	s.checkTime()
	if s.closed {
		http.Error(w, "Session ended", 410)
		return
	}
	if r.Method == "POST" && r.URL.Path == "/pair" {
		if s.token != "" {
			http.Error(w, "This session is already paired", 409)
			return
		}
		if subtle.ConstantTimeCompare([]byte(pair.Code), []byte(s.code)) != 1 {
			s.attempts++
			if s.attempts >= 5 {
				s.invalidate("Too many incorrect codes. Start a new session.")
			}
			http.Error(w, "Incorrect or expired code", 403)
			return
		}
		secret := make([]byte, 32)
		if _, err := rand.Read(secret); err != nil {
			http.Error(w, "Pairing unavailable", 500)
			return
		}
		s.token = base64.RawURLEncoding.EncodeToString(secret)
		s.code = ""
		s.expires = time.Now().Add(lifetime)
		s.idle = time.Now().Add(idleLimit)
		http.SetCookie(w, &http.Cookie{Name: cookieName, Value: s.token, Path: "/", HttpOnly: true, Secure: true, SameSite: http.SameSiteStrictMode})
		// Never block while holding the session lock. A fresh session has an empty queue.
		select {
		case s.events <- event{Kind: "paired"}:
		default:
		}
		w.WriteHeader(204)
		return
	}
	if !s.valid(r) {
		http.Error(w, "Pair with your Mac", 401)
		return
	}
	s.idle = time.Now().Add(idleLimit)
	switch {
	case r.Method == "GET" && r.URL.Path == "/state":
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]any{"control": s.control})
	case r.Method == "GET" && r.URL.Path == "/frame":
		after, err := strconv.ParseUint(r.URL.Query().Get("after"), 10, 64)
		if err != nil {
			http.Error(w, "Invalid frame number", 400)
			return
		}
		if s.seq == after || s.frame == nil {
			changed := s.changed
			s.mu.Unlock()
			select {
			case <-changed:
			case <-time.After(2 * time.Second):
			case <-r.Context().Done():
			}
			s.mu.Lock()
		}
		if !s.valid(r) {
			http.Error(w, "Session ended", 410)
			return
		}
		if s.seq == after || s.frame == nil {
			w.WriteHeader(204)
			return
		}
		frame := s.frame
		seq := s.seq
		s.mu.Unlock()
		w.Header().Set("Content-Type", "image/jpeg")
		w.Header().Set("X-Frame", strconv.FormatUint(seq, 10))
		w.Write(frame)
		s.mu.Lock()
	case r.Method == "GET" && r.URL.Path == "/apps":
		if !s.control {
			http.Error(w, "View only", 403)
			return
		}
		type entry struct {
			ID   int    `json:"id"`
			Name string `json:"name"`
			Icon bool   `json:"icon"`
		}
		list := make([]entry, len(s.apps))
		for i, a := range s.apps {
			list[i] = entry{i, a.Name, len(a.Icon) > 0}
		}
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]any{"ready": s.appsReady, "apps": list})
	case r.Method == "GET" && r.URL.Path == "/appicon":
		id, err := strconv.Atoi(r.URL.Query().Get("id"))
		if !s.control || err != nil || id < 0 || id >= len(s.apps) || len(s.apps[id].Icon) == 0 {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", "image/png")
		w.Write(s.apps[id].Icon)
	case r.Method == "POST" && r.URL.Path == "/input":
		if !s.control {
			http.Error(w, "View only", 403)
			return
		}
		if !in.valid() || (in.Kind == "open" && in.App >= len(s.apps)) {
			http.Error(w, "Invalid input", 400)
			return
		}
		select {
		case s.events <- event{Kind: "input", Input: &in}:
			w.WriteHeader(204)
		default:
			http.Error(w, "Busy", 429)
		}
	case r.Method == "POST" && r.URL.Path == "/end":
		s.invalidate("The iPhone disconnected.")
		w.WriteHeader(204)
	default:
		http.NotFound(w, r)
	}
}
func decode(w http.ResponseWriter, r *http.Request, out any) bool {
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8192))
	decoder.DisallowUnknownFields()
	if decoder.Decode(out) != nil || decoder.Decode(&struct{}{}) != io.EOF {
		http.Error(w, "Invalid request", 400)
		return false
	}
	return true
}
func (i input) valid() bool {
	for _, v := range []float64{i.X, i.Y, i.EndX, i.EndY} {
		if math.IsNaN(v) || v < 0 || v > 1 {
			return false
		}
	}
	switch i.Kind {
	case "tap", "double", "right", "drag", "move":
		return true
	case "scroll":
		return i.Delta >= -1600 && i.Delta <= 1600
	case "text":
		return len(i.Text) > 0 && len(i.Text) <= 1024
	case "open":
		return i.App >= 0
	case "key":
		if i.Count < 0 || i.Count > 500 {
			return false
		}
		switch i.Key {
		case "return", "delete", "tab", "escape", "left", "right", "up", "down", "copy", "cut", "paste", "selectAll", "undo", "find", "spotlight", "switchApp", "closeWindow", "missionControl", "lock":
			return true
		}
	}
	return false
}

type candidate struct {
	name    string
	flags   net.Flags
	network *net.IPNet
}

// pickNetwork prefers a private address on a running Wi-Fi or Ethernet interface.
// A self-assigned 169.254 address is used only when nothing better exists.
func pickNetwork(list []candidate) (*net.IPNet, error) {
	var fallback *net.IPNet
	for _, c := range list {
		if len(c.name) < 3 || c.name[:2] != "en" || c.flags&net.FlagUp == 0 || c.flags&net.FlagRunning == 0 || c.flags&net.FlagPointToPoint != 0 {
			continue
		}
		n := c.network
		if n == nil || n.IP.To4() == nil {
			continue
		}
		if n.IP.IsPrivate() {
			return n, nil
		}
		if fallback == nil && n.IP.IsLinkLocalUnicast() {
			fallback = n
		}
	}
	if fallback != nil {
		return fallback, nil
	}
	return nil, fmt.Errorf("Connect the Mac to a private Wi-Fi or Ethernet network, then try again.")
}
func localNetwork() (*net.IPNet, error) {
	list, err := net.Interfaces()
	if err != nil {
		return nil, err
	}
	var all []candidate
	for _, iface := range list {
		addrs, _ := iface.Addrs()
		for _, a := range addrs {
			if n, ok := a.(*net.IPNet); ok {
				all = append(all, candidate{iface.Name, iface.Flags, n})
			}
		}
	}
	return pickNetwork(all)
}
func listen(s *session, cert tls.Certificate, ip net.IP) error {
	ln, err := net.Listen("tcp4", net.JoinHostPort(ip.String(), "49271"))
	if err != nil {
		return err
	}
	s.http = &http.Server{Handler: http.HandlerFunc(s.serve), ReadHeaderTimeout: 4 * time.Second, ReadTimeout: 5 * time.Second, WriteTimeout: 8 * time.Second, IdleTimeout: 15 * time.Second, MaxHeaderBytes: 8192}
	cfg := &tls.Config{Certificates: []tls.Certificate{cert}, MinVersion: tls.VersionTLS13}
	go func() {
		err := s.http.Serve(tls.NewListener(ln, cfg))
		if err != nil && err != http.ErrServerClosed {
			s.mu.Lock()
			s.invalidate("The local network listener stopped.")
			s.mu.Unlock()
		}
	}()
	return nil
}
