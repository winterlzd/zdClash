package main

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"tailscale.com/tailcfg"
)

type route struct {
	via  int
	user uint64
}

type usage struct {
	User uint64 `json:"user"`
	Up   uint64 `json:"up"`
	Down uint64 `json:"down"`
}

type connKey struct{}

type metered struct {
	net.Conn
	ip       netip.Addr
	up, down atomic.Uint64
}

func (c *metered) Read(b []byte) (int, error) {
	n, err := c.Conn.Read(b)
	c.up.Add(uint64(n))
	return n, err
}

func (c *metered) Write(b []byte) (int, error) {
	n, err := c.Conn.Write(b)
	c.down.Add(uint64(n))
	return n, err
}

type session struct {
	route
	key string
}

type ledger struct {
	panel   *panel
	dir     string
	mu      sync.Mutex
	active  map[*metered]session
	pending map[route]usage
	blocked atomic.Bool
}

func newLedger(p *panel, dir string) *ledger {
	return &ledger{panel: p, dir: dir, active: make(map[*metered]session), pending: make(map[route]usage)}
}

func (l *ledger) count() int {
	l.mu.Lock()
	defer l.mu.Unlock()
	return len(l.active)
}

var denied = errors.New("relay admission denied")

// derpserver calls this in-process protocol only after verifying the client's proof of key ownership.
func (l *ledger) RoundTrip(r *http.Request) (*http.Response, error) {
	defer r.Body.Close()
	c, ok := r.Context().Value(connKey{}).(*metered)
	var req tailcfg.DERPAdmitClientRequest
	if !ok || l.blocked.Load() || json.NewDecoder(io.LimitReader(r.Body, 4096)).Decode(&req) != nil || req.Source.Unmap() != c.ip || !l.panel.known(c.ip) {
		return nil, denied
	}
	key := req.NodePublic.String()
	rt, ok := l.panel.current.Load().lookup(key, c.ip)
	if !ok {
		if err := l.panel.sync(r.Context(), l.count()); err != nil {
			return nil, denied
		}
		rt, ok = l.panel.current.Load().lookup(key, c.ip)
		if !ok {
			return nil, denied
		}
	}
	l.mu.Lock()
	l.active[c] = session{rt, key}
	l.mu.Unlock()
	return &http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(`{"Allow":true}`)), Header: make(http.Header)}, nil
}

func (l *ledger) collect(c *metered, rt route) {
	up, down := c.up.Swap(0), c.down.Swap(0)
	if up == 0 && down == 0 {
		return
	}
	u := l.pending[rt]
	u.User = rt.user
	u.Up += up
	u.Down += down
	l.pending[rt] = u
}

func (l *ledger) finish(c *metered) {
	l.mu.Lock()
	defer l.mu.Unlock()
	if s, ok := l.active[c]; ok {
		l.collect(c, s.route)
		delete(l.active, c)
	}
}

func (l *ledger) revoke() {
	s := l.panel.current.Load()
	var stop []*metered
	l.mu.Lock()
	for c, session := range l.active {
		if rt, ok := s.lookup(session.key, c.ip); !ok || rt != session.route || l.blocked.Load() {
			stop = append(stop, c)
		}
	}
	l.mu.Unlock()
	for _, c := range stop {
		c.Close()
	}
}

func (l *ledger) save() error {
	l.mu.Lock()
	for c, s := range l.active {
		l.collect(c, s.route)
	}
	pending := l.pending
	l.pending = make(map[route]usage)
	l.mu.Unlock()
	groups := make(map[int][]usage)
	for rt, u := range pending {
		groups[rt.via] = append(groups[rt.via], u)
	}
	for via, items := range groups {
		for len(items) > 0 {
			n := min(len(items), 512)
			var id [16]byte
			rand.Read(id[:])
			batch := fmt.Sprintf("%x", id)
			data, err := json.Marshal(map[string]any{"action": "usage", "batch": batch, "via": via, "items": items[:n]})
			if err != nil {
				return err
			}
			name := filepath.Join(l.dir, batch+".json")
			if err = writeAtomic(name, data); err != nil {
				l.mu.Lock()
				for rt, u := range pending {
					v := l.pending[rt]
					v.User = rt.user
					v.Up += u.Up
					v.Down += u.Down
					l.pending[rt] = v
				}
				l.mu.Unlock()
				return err
			}
			for _, u := range items[:n] {
				delete(pending, route{via, u.User})
			}
			items = items[n:]
		}
	}
	return nil
}

func writeAtomic(path string, data []byte) error {
	f, err := os.CreateTemp(filepath.Dir(path), ".batch-")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if _, err = f.Write(data); err == nil {
		err = f.Sync()
	}
	cerr := f.Close()
	if err != nil {
		return err
	}
	if cerr != nil {
		return cerr
	}
	return os.Rename(f.Name(), path)
}

func (l *ledger) flush(ctx context.Context) error {
	if err := l.save(); err != nil {
		l.blocked.Store(true)
		return err
	}
	files, err := filepath.Glob(filepath.Join(l.dir, "*.json"))
	if err != nil {
		return err
	}
	l.blocked.Store(len(files) > 256)
	for _, name := range files {
		if info, err := os.Stat(name); err == nil && time.Since(info.ModTime()) > 28*24*time.Hour {
			return errors.New("expired usage batch needs review")
		}
		data, err := os.ReadFile(name)
		if err != nil {
			return err
		}
		var out struct{ Accepted bool }
		if err = l.panel.post(ctx, data, &out); err != nil {
			return err
		}
		if !out.Accepted {
			return errors.New("batch not accepted")
		}
		if err = os.Remove(name); err != nil {
			return err
		}
	}
	l.blocked.Store(false)
	return nil
}
