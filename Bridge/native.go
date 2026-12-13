package main

/*
#include <stdlib.h>
*/
import "C"
import (
	"encoding/json"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"regexp"
	"sync"
	"unsafe"
)

var current struct {
	sync.RWMutex
	s          *session
	generation uint64
}
var offer struct {
	sync.Mutex
	o *profileOffer
}
var localName = regexp.MustCompile(`^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.local$`)

func result(v any) *C.char { b, _ := json.Marshal(v); return C.CString(string(b)) }

//export deskPrepare
func deskPrepare(dir, host *C.char) *C.char {
	h := C.GoString(host)
	if !localName.MatchString(h) {
		return C.CString("Set a local hostname in System Settings > General > Sharing.")
	}
	_, err := identity(C.GoString(dir), h)
	if err != nil {
		return C.CString(err.Error())
	}
	return nil
}

// deskOfferProfile serves the certificate profile at a short-lived local address.
// It returns JSON with the address and the root certificate fingerprint, or an error.
//
//export deskOfferProfile
func deskOfferProfile(dir, profile *C.char) *C.char {
	offer.Lock()
	defer offer.Unlock()
	if offer.o != nil {
		offer.o.stop()
		offer.o = nil
	}
	data, err := os.ReadFile(C.GoString(profile))
	if err != nil || len(data) == 0 || len(data) > 64*1024 {
		return result(map[string]string{"error": "Could not read the certificate profile."})
	}
	root, err := os.ReadFile(filepath.Join(C.GoString(dir), "DeskLink.cer"))
	if err != nil {
		return result(map[string]string{"error": "Could not read the certificate."})
	}
	n, err := localNetwork()
	if err != nil {
		return result(map[string]string{"error": err.Error()})
	}
	o, err := newProfileOffer(data, n)
	if err != nil {
		return result(map[string]string{"error": err.Error()})
	}
	url, err := o.listen(n.IP)
	if err != nil {
		return result(map[string]string{"error": fmt.Sprintf("Could not offer the certificate: %v", err)})
	}
	offer.o = o
	return result(map[string]any{"url": url, "fingerprint": fingerprint(root, 8), "minutes": int(profileLifetime.Minutes())})
}

//export deskStopProfile
func deskStopProfile() {
	offer.Lock()
	defer offer.Unlock()
	if offer.o != nil {
		offer.o.stop()
		offer.o = nil
	}
}

//export deskStart
func deskStart(dir, host *C.char, allow C.int) *C.char {
	current.Lock()
	defer current.Unlock()
	if current.s != nil {
		return result(map[string]string{"error": "A session is already open."})
	}
	h := C.GoString(host)
	if !localName.MatchString(h) {
		return result(map[string]string{"error": "Invalid Mac local hostname."})
	}
	n, err := localNetwork()
	if err != nil {
		return result(map[string]string{"error": err.Error()})
	}
	cert, err := identity(C.GoString(dir), h)
	if err != nil {
		return result(map[string]string{"error": err.Error()})
	}
	s := newSession(net.JoinHostPort(h, "49271"), n, allow != 0)
	// Copy pairing data before admitting any HTTPS requests.
	code := s.code
	if err = listen(s, cert, n.IP); err != nil {
		return result(map[string]string{"error": fmt.Sprintf("Could not start sharing: %v", err)})
	}
	current.s = s
	current.generation++
	return result(map[string]any{"code": code, "url": "https://" + s.host, "generation": current.generation})
}

//export deskStop
func deskStop() {
	current.Lock()
	s := current.s
	current.s = nil
	current.Unlock()
	if s != nil {
		s.http.Close()
		s.mu.Lock()
		s.invalidate("Sharing stopped.")
		s.mu.Unlock()
	}
}

//export deskNext
func deskNext() *C.char {
	current.RLock()
	defer current.RUnlock()
	s := current.s
	if s == nil {
		return nil
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	s.checkTime()
	if s.closed {
		return result(event{Kind: "ended", Detail: s.reason})
	}
	select {
	case e := <-s.events:
		return result(e)
	default:
		return nil
	}
}

// deskSetApps hands the viewer the Mac's app list for the current session.
// The JSON is an array of {"name", "icon"} with the icon as base64 PNG.
//
//export deskSetApps
func deskSetApps(generation C.ulonglong, list *C.char) {
	var apps []app
	if json.Unmarshal([]byte(C.GoString(list)), &apps) != nil {
		return
	}
	current.RLock()
	defer current.RUnlock()
	if current.s != nil && uint64(generation) == current.generation {
		current.s.setApps(apps)
	}
}

//export deskPublish
func deskPublish(generation C.ulonglong, data unsafe.Pointer, length C.int) {
	current.RLock()
	defer current.RUnlock()
	if current.s != nil && uint64(generation) == current.generation && length > 0 && length <= 12*1024*1024 {
		current.s.publish(C.GoBytes(data, length))
	}
}
func main() {}
