package main

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"crypto/tls"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"slices"
	"strconv"
	"sync"
	"sync/atomic"
	"time"
)

const maxAge = 70 * time.Second

type member struct {
	User uint64 `json:"user"`
	Via  []int  `json:"via"`
}

type snapshot struct {
	Sources map[netip.Addr]int `json:"sources"`
	Members map[string]member  `json:"members"`
	at      time.Time
}

func (s *snapshot) lookup(key string, ip netip.Addr) (route, bool) {
	if s == nil || time.Since(s.at) > maxAge {
		return route{}, false
	}
	id := s.Sources[ip.Unmap()]
	m := s.Members[key]
	return route{id, m.User}, id > 0 && m.User > 0 && slices.Contains(m.Via, id)
}

type panel struct {
	url, region string
	secret      []byte
	client      *http.Client
	current     atomic.Pointer[snapshot]
	refresh     sync.Mutex
	lastTry     time.Time
}

func newPanel(c config, secret []byte) *panel {
	dialer := net.Dialer{Timeout: 4 * time.Second}
	return &panel{
		url:    "https://" + c.Control + "/api/v1/zd-headscale/relay",
		region: strconv.Itoa(c.Region),
		secret: bytes.TrimSpace(secret),
		client: &http.Client{
			Timeout:       6 * time.Second,
			CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
			Transport: &http.Transport{
				TLSClientConfig: &tls.Config{MinVersion: tls.VersionTLS12},
				IdleConnTimeout: 45 * time.Second,
				DialContext: func(ctx context.Context, network, addr string) (net.Conn, error) {
					if addr != c.Control {
						return nil, errors.New("invalid control address")
					}
					return dialer.DialContext(ctx, "tcp", c.Origin)
				},
			},
		},
	}
}

func (p *panel) post(ctx context.Context, data []byte, result any) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, p.url, bytes.NewReader(data))
	if err != nil {
		return err
	}
	ts := strconv.FormatInt(time.Now().Unix(), 10)
	mac := hmac.New(sha256.New, p.secret)
	io.WriteString(mac, p.region+"\n"+ts+"\n")
	mac.Write(data)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json")
	req.Header.Set("X-Zd-Region", p.region)
	req.Header.Set("X-Zd-Time", ts)
	req.Header.Set("X-Zd-Signature", hex.EncodeToString(mac.Sum(nil)))
	res, err := p.client.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return fmt.Errorf("panel HTTP status %d", res.StatusCode)
	}
	return json.NewDecoder(io.LimitReader(res.Body, 4<<20)).Decode(result)
}

func (p *panel) sync(ctx context.Context, connections int) error {
	p.refresh.Lock()
	defer p.refresh.Unlock()
	if time.Since(p.lastTry) < time.Second {
		return nil
	}
	p.lastTry = time.Now()
	var s snapshot
	data := fmt.Appendf(nil, `{"action":"sync","connections":%d}`, connections)
	if err := p.post(ctx, data, &s); err != nil {
		return err
	}
	if len(s.Sources) == 0 || s.Members == nil {
		return errors.New("invalid membership response")
	}
	s.at = time.Now()
	p.current.Store(&s)
	return nil
}

func (p *panel) known(ip netip.Addr) bool {
	s := p.current.Load()
	return s != nil && time.Since(s.at) <= maxAge && s.Sources[ip.Unmap()] > 0
}
