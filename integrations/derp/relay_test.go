package main

import (
	"bufio"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"os"
	"sync/atomic"
	"testing"
	"time"

	"tailscale.com/derp"
	"tailscale.com/derp/derpserver"
	"tailscale.com/types/key"
)

func TestProofRequiredAndRevokedPeersDisconnect(t *testing.T) {
	ip := netip.MustParseAddr("127.0.0.1")
	a, b := key.NewNode(), key.NewNode()
	p := &panel{lastTry: time.Now().Add(time.Hour)}
	p.current.Store(&snapshot{Sources: map[netip.Addr]int{ip: 9}, Members: map[string]member{
		a.Public().String(): {15, []int{9}}, b.Public().String(): {15, []int{9}},
	}, at: time.Now()})
	l := newLedger(p, t.TempDir())
	scheme := fmt.Sprintf("zdmesh%d", time.Now().UnixNano())
	http.DefaultTransport.(*http.Transport).RegisterProtocol(scheme, l)
	s := derpserver.New(key.NewNode(), func(string, ...any) {})
	s.SetVerifyClientURL(scheme + "://admission/")
	s.SetVerifyClientURLFailOpen(false)
	defer s.Close()
	ln, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	connect := func(priv key.NodePrivate, permit bool) *derp.Client {
		t.Helper()
		client, err := net.Dial("tcp4", ln.Addr().String())
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { client.Close() })
		client.SetDeadline(time.Now().Add(4 * time.Second))
		incoming, err := (trusted{ln, l}).Accept()
		if err != nil {
			t.Fatal(err)
		}
		m := incoming.(*metered)
		go func() {
			defer l.finish(m)
			s.Accept(context.WithValue(context.Background(), connKey{}, m), incoming,
				bufio.NewReadWriter(bufio.NewReader(incoming), nil), incoming.RemoteAddr().String())
		}()
		c, err := derp.NewClient(priv, client, bufio.NewReadWriter(bufio.NewReader(client), bufio.NewWriter(client)), t.Logf)
		if err != nil {
			t.Fatal(err)
		}
		msg, err := c.Recv()
		if _, ok := msg.(derp.ServerInfoMessage); ok != permit || permit != (err == nil) {
			t.Fatalf("permit %t, got %T %v", permit, msg, err)
		}
		return c
	}
	connect(key.NewNode(), false)
	ca, cb := connect(a, true), connect(b, true)
	if err = ca.Send(cb.PublicKey(), []byte("hello")); err != nil {
		t.Fatal(err)
	}
	msg, err := cb.Recv()
	pkt, ok := msg.(derp.ReceivedPacket)
	if !ok || err != nil || string(pkt.Data) != "hello" || pkt.Source != ca.PublicKey() {
		t.Fatalf("delivery %T: %v", msg, err)
	}
	if l.count() != 2 {
		t.Fatal("unverified peer admitted")
	}
	p.current.Store(&snapshot{at: time.Now()})
	l.revoke()
	for {
		msg, err := cb.Recv()
		if err != nil {
			if errors.Is(err, os.ErrDeadlineExceeded) {
				t.Fatal("peer remained connected after revocation")
			}
			break
		}
		if _, ok := msg.(derp.ReceivedPacket); ok {
			t.Fatal("data delivered after revocation")
		}
	}
}

func TestUsageSurvivesRetryWithoutDuplicating(t *testing.T) {
	secret := []byte("relay-test")
	var attempts atomic.Int32
	bodies := make(chan string, 2)
	backend := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		h := hmac.New(sha256.New, secret)
		fmt.Fprintf(h, "901\n%s\n%s", r.Header.Get("X-Zd-Time"), body)
		if hex.EncodeToString(h.Sum(nil)) != r.Header.Get("X-Zd-Signature") {
			t.Error("bad signature")
		}
		bodies <- string(body)
		if attempts.Add(1) == 1 {
			w.WriteHeader(503)
			return
		}
		io.WriteString(w, `{"accepted":true}`)
	}))
	defer backend.Close()
	p := &panel{url: backend.URL, region: "901", secret: secret, client: backend.Client()}
	dir := t.TempDir()
	l := newLedger(p, dir)
	for _, count := range []uint64{11, 23} {
		m := new(metered)
		m.up.Add(count)
		m.down.Add(44)
		l.active[m] = session{route{6, 71}, "test"}
		l.finish(m)
		l.finish(m)
	}
	if err := l.flush(t.Context()); err == nil {
		t.Fatal("outage lost")
	}
	l = newLedger(p, dir)
	if err := l.flush(t.Context()); err != nil {
		t.Fatal(err)
	}
	body := <-bodies
	if body != <-bodies {
		t.Fatal("batch changed across restart")
	}
	var decoded struct {
		Via   int
		Items []usage
	}
	if err := json.Unmarshal([]byte(body), &decoded); err != nil || decoded.Via != 6 || len(decoded.Items) != 1 || decoded.Items[0] != (usage{71, 34, 88}) {
		t.Fatal(body)
	}
	if files, _ := os.ReadDir(dir); len(files) != 0 {
		t.Fatal("acknowledged batch retained")
	}
}

func TestRouteRequiresFreshMembershipAndTrustedEgress(t *testing.T) {
	ip := netip.MustParseAddr("192.0.2.1")
	s := &snapshot{Sources: map[netip.Addr]int{ip: 3}, Members: map[string]member{"valid": {5, []int{3}}, "wrong": {6, []int{7}}}, at: time.Now()}
	if _, ok := s.lookup("valid", ip); !ok {
		t.Fatal("missing route")
	}
	for _, k := range []string{"wrong", "unknown"} {
		if _, ok := s.lookup(k, ip); ok {
			t.Fatal("bad member")
		}
	}
	if _, ok := s.lookup("valid", ip.Next()); ok {
		t.Fatal("non-proxy peer")
	}
	s.at = time.Now().Add(-maxAge - time.Second)
	if _, ok := s.lookup("valid", ip); ok {
		t.Fatal("stale admission")
	}
}
