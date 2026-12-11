package main

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"fmt"
	"net"
	"net/http"
	"strings"
	"sync"
	"time"
)

const profilePort = "49270"
const profileLifetime = 10 * time.Minute

// profileOffer serves this Mac's certificate profile over plain HTTP for a few minutes,
// so the iPhone can fetch it by scanning a QR code instead of using AirDrop.
// The profile holds only a public certificate. The random path keeps casual visitors out,
// and the fingerprint shown on the Mac lets the owner confirm what the iPhone received.
type profileOffer struct {
	mu      sync.Mutex
	path    string
	data    []byte
	subnet  *net.IPNet
	until   time.Time
	served  int
	server  *http.Server
	stopped bool
}

func newProfileOffer(data []byte, subnet *net.IPNet) (*profileOffer, error) {
	token := make([]byte, 16)
	if _, err := rand.Read(token); err != nil {
		return nil, err
	}
	return &profileOffer{path: "/" + base64.RawURLEncoding.EncodeToString(token) + "/DeskLink.mobileconfig", data: data, subnet: subnet, until: time.Now().Add(profileLifetime)}, nil
}

func (o *profileOffer) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	ip, _, _ := net.SplitHostPort(r.RemoteAddr)
	o.mu.Lock()
	defer o.mu.Unlock()
	if o.stopped || time.Now().After(o.until) || !o.subnet.Contains(net.ParseIP(ip)) || r.Method != http.MethodGet || r.URL.Path != o.path {
		http.NotFound(w, r)
		return
	}
	o.served++
	w.Header().Set("Content-Type", "application/x-apple-aspen-config")
	w.Header().Set("Content-Disposition", `attachment; filename="DeskLink.mobileconfig"`)
	w.Write(o.data)
}

func (o *profileOffer) stop() {
	o.mu.Lock()
	o.stopped = true
	server := o.server
	o.mu.Unlock()
	if server != nil {
		server.Close()
	}
}

func (o *profileOffer) listen(ip net.IP) (string, error) {
	ln, err := net.Listen("tcp4", net.JoinHostPort(ip.String(), profilePort))
	if err != nil {
		return "", err
	}
	server := &http.Server{Handler: o, ReadHeaderTimeout: 4 * time.Second, ReadTimeout: 5 * time.Second, WriteTimeout: 8 * time.Second, IdleTimeout: 10 * time.Second, MaxHeaderBytes: 8192}
	o.mu.Lock()
	o.server = server
	o.mu.Unlock()
	go server.Serve(ln)
	time.AfterFunc(time.Until(o.until), o.stop)
	return "http://" + net.JoinHostPort(ip.String(), profilePort) + o.path, nil
}

// fingerprint formats the start of a certificate's SHA-256 digest the way iOS shows it:
// upper-case hex pairs separated by spaces.
func fingerprint(der []byte, pairs int) string {
	sum := sha256.Sum256(der)
	parts := make([]string, 0, pairs)
	for _, b := range sum[:pairs] {
		parts = append(parts, fmt.Sprintf("%02X", b))
	}
	return strings.Join(parts, " ")
}
