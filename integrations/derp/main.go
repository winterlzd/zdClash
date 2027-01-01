package main

import (
	"bufio"
	"context"
	"crypto/tls"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"golang.org/x/time/rate"
	"tailscale.com/derp"
	"tailscale.com/derp/derpserver"
	"tailscale.com/net/stun"
	"tailscale.com/types/key"
)

type config struct {
	Listen, STUN, Control, Origin, Host string
	Region                              int
}

func loadKey(path string) (key.NodePrivate, error) {
	var priv key.NodePrivate
	bs, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		priv = key.NewNode()
		bs, err = priv.MarshalText()
		if err == nil {
			err = writeAtomic(path, bs)
		}
		return priv, err
	}
	if err != nil {
		return priv, err
	}
	err = priv.UnmarshalText(bs)
	return priv, err
}

type trusted struct {
	net.Listener
	ledger *ledger
}

func (t trusted) Accept() (net.Conn, error) {
	for {
		c, err := t.Listener.Accept()
		if err != nil {
			return nil, err
		}
		addr := c.RemoteAddr().(*net.TCPAddr).AddrPort().Addr().Unmap()
		if !t.ledger.panel.known(addr) || t.ledger.blocked.Load() {
			c.Close()
			continue
		}
		return &metered{Conn: c, ip: addr}, nil
	}
}

func relayHandler(server *derpserver.Server, l *ledger) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/derp/probe", derpserver.ProbeHandler)
	mux.HandleFunc("/derp/latency-check", derpserver.ProbeHandler)
	mux.HandleFunc("GET /derp", func(w http.ResponseWriter, r *http.Request) {
		if !strings.EqualFold(r.Header.Get("Upgrade"), "derp") {
			http.Error(w, "DERP upgrade required", http.StatusUpgradeRequired)
			return
		}
		raw, ok := r.Context().Value(connKey{}).(*metered)
		if !ok {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		conn, rw, err := http.NewResponseController(w).Hijack()
		if err != nil {
			return
		}
		defer l.finish(raw)
		defer conn.Close()
		if r.Header.Get(derp.FastStartHeader) != "1" {
			conn.SetWriteDeadline(time.Now().Add(8 * time.Second))
			if _, err = fmt.Fprintf(conn, "HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\nUpgrade: DERP\r\nDerp-Version: %d\r\nDerp-Public-Key: %s\r\n\r\n", derp.ProtocolVersion, server.PublicKey().UntypedHexString()); err != nil {
				return
			}
		}
		ctx := context.WithValue(context.Background(), connKey{}, raw)
		server.Accept(ctx, conn, bufio.NewReadWriter(rw.Reader, nil), conn.RemoteAddr().String())
	})
	return mux
}

func serveSTUN(udp *net.UDPConn) error {
	limit := rate.NewLimiter(500, 1000)
	var buf [1024]byte
	for {
		n, peer, err := udp.ReadFromUDPAddrPort(buf[:])
		if err != nil {
			return err
		}
		if !limit.Allow() {
			continue
		}
		tx, err := stun.ParseBindingRequest(buf[:n])
		if err != nil {
			continue
		}
		udp.WriteToUDPAddrPort(stun.Response(tx, peer), peer)
	}
}

func run(ctx context.Context, c config, creds, state string) error {
	secret, err := os.ReadFile(filepath.Join(creds, "token"))
	if err != nil {
		return err
	}
	api := newPanel(c, secret)
	if len(api.secret) != 64 {
		return errors.New("invalid relay credential")
	}
	if err = api.sync(ctx, 0); err != nil {
		return err
	}
	cert, err := tls.LoadX509KeyPair(filepath.Join(creds, "cert.pem"), filepath.Join(creds, "key.pem"))
	if err != nil {
		return err
	}
	if cert.Leaf == nil || cert.Leaf.VerifyHostname(c.Host) != nil {
		return errors.New("wrong certificate name")
	}
	priv, err := loadKey(filepath.Join(state, "node.key"))
	if err != nil {
		return err
	}
	dir := filepath.Join(state, "batches")
	if err = os.MkdirAll(dir, 0700); err != nil {
		return err
	}
	l := newLedger(api, dir)
	http.DefaultTransport.(*http.Transport).RegisterProtocol("zdmesh", l)
	server := derpserver.New(priv, func(string, ...any) {})
	server.SetVerifyClientURL("zdmesh://admission/")
	server.SetVerifyClientURLFailOpen(false)
	tlsConfig := &tls.Config{
		MinVersion: tls.VersionTLS12, NextProtos: []string{"http/1.1"},
		GetCertificate: func(hi *tls.ClientHelloInfo) (*tls.Certificate, error) {
			if !strings.EqualFold(hi.ServerName, c.Host) {
				return nil, denied
			}
			return &cert, nil
		},
	}
	server.ModifyTLSConfigToAddMetaCert(tlsConfig)
	listener, err := net.Listen("tcp4", c.Listen)
	if err != nil {
		return err
	}
	defer listener.Close()
	endpoint, err := net.ResolveUDPAddr("udp4", c.STUN)
	if err != nil {
		return err
	}
	udp, err := net.ListenUDP("udp4", endpoint)
	if err != nil {
		return err
	}
	defer udp.Close()
	httpd := &http.Server{
		Handler:        relayHandler(server, l),
		MaxHeaderBytes: 8192, ReadHeaderTimeout: 10 * time.Second, IdleTimeout: 30 * time.Second,
		ConnContext: func(ctx context.Context, c net.Conn) context.Context {
			return context.WithValue(ctx, connKey{}, c.(*tls.Conn).NetConn().(*metered))
		},
	}
	events := make(chan error, 2)
	go func() { events <- serveSTUN(udp) }()
	go func() { events <- httpd.Serve(tls.NewListener(trusted{listener, l}, tlsConfig)) }()
	log.Printf("region %d ready", c.Region)
	tick := time.NewTicker(20 * time.Second)
	defer tick.Stop()
	defer func() {
		httpd.Close()
		server.Close()
		for i := 0; i < 50 && l.count() > 0; i++ {
			time.Sleep(20 * time.Millisecond)
		}
		timeout, cancel := context.WithTimeout(context.Background(), 7*time.Second)
		defer cancel()
		if err := l.flush(timeout); err != nil {
			log.Printf("final usage pending: %v", err)
		}
	}()
	for {
		select {
		case <-ctx.Done():
			return nil
		case err := <-events:
			return err
		case <-tick.C:
			if err = api.sync(ctx, l.count()); err != nil {
				log.Printf("membership unavailable: %v", err)
			}
			l.revoke()
			if err = l.flush(ctx); err != nil {
				log.Printf("usage pending: %v", err)
			}
		}
	}
}

func main() {
	path := flag.String("config", "/etc/zd-derp/config.json", "configuration path")
	flag.Parse()
	bs, err := os.ReadFile(*path)
	if err != nil {
		log.Fatal(err)
	}
	var cfg config
	if err = json.Unmarshal(bs, &cfg); err != nil {
		log.Fatal(err)
	}
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer cancel()
	if err = run(ctx, cfg, os.Getenv("CREDENTIALS_DIRECTORY"), os.Getenv("STATE_DIRECTORY")); err != nil {
		log.Fatal(err)
	}
}
