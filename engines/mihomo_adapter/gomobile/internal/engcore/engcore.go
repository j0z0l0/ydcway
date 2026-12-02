// Package engcore holds the helpers shared by the gomobile wrapper and the
// desktop config tool, so both ends can never disagree about proxy naming,
// parsing and the controller secret again (the nw-<line> mis-attribution and
// the controller-secret regression both came from the two ends drifting).
//
// This package is internal to the gomobile module: the gomobile bind surface
// (ydcwaycore) stays untouched, and gobind never sees these signatures.
package engcore

import (
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strconv"
	"strings"

	"github.com/metacubex/mihomo/common/convert"
)

const (
	// CtrlAddr is the loopback REST controller address on both platforms.
	CtrlAddr = "127.0.0.1:39090"
	// ProxyGroup is the select group every runtime config exposes. The Dart
	// side (EngineProbe) reads its `now` field and switches nodes through it,
	// so the name is a cross-platform contract.
	ProxyGroup = "PROXY"
	// SecretLength is the hex length of the controller secret (16 bytes).
	SecretLength = 32
)

// ProbeName builds the engine-side proxy name for a host:port pair. The Dart
// side derives the same string from the parsed share link, so a delay number
// can never be attributed to the wrong node.
func ProbeName(host string, port int) string {
	return fmt.Sprintf("nw-%s-%d", strings.ReplaceAll(host, ":", "_"), port)
}

// ProbeNameFor extracts host/port from a converted proxy map and returns its
// engine-side name.
func ProbeNameFor(p map[string]any) (string, bool) {
	host, _ := p["server"].(string)
	if host == "" {
		return "", false
	}
	var port int
	switch v := p["port"].(type) {
	case int:
		port = v
	case int64:
		port = int(v)
	case float64:
		port = int(v)
	case string:
		var err error
		port, err = strconv.Atoi(v)
		if err != nil {
			return "", false
		}
	}
	if port <= 0 {
		return "", false
	}
	return ProbeName(host, port), true
}

// ParseLinks converts share links (one per line) into mihomo proxies, each
// named by host:port and de-duplicated. Lines that fail to convert are
// reported on stderr and skipped, never silently dropped from the count.
func ParseLinks(links string) []map[string]any {
	proxies := []map[string]any{}
	seen := map[string]bool{}
	for i, line := range strings.Split(links, "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		ps, err := convert.ConvertsV2Ray([]byte(line))
		if err != nil || len(ps) == 0 {
			fmt.Fprintf(os.Stderr, "ydcway: skip line %d: %v\n", i+1, err)
			continue
		}
		name, ok := ProbeNameFor(ps[0])
		if !ok || seen[name] {
			continue
		}
		seen[name] = true
		ps[0]["name"] = name
		proxies = append(proxies, ps[0])
	}
	return proxies
}

// ResolveServers rewrites domain-based proxy servers to IPv4 literals. With
// fake-ip DNS the engine would otherwise resolve its own upstream into the
// tunnel (seen on Android as "connect error: context deadline exceeded").
// TLS SNI / ws Host stay untouched, so certificates keep working.
func ResolveServers(proxies []map[string]any) {
	for _, p := range proxies {
		host, _ := p["server"].(string)
		if host == "" || net.ParseIP(host) != nil {
			continue
		}
		ips, err := net.LookupIP(host)
		if err != nil || len(ips) == 0 {
			continue
		}
		picked := ips[0]
		for _, ip := range ips {
			if ip.To4() != nil {
				picked = ip
				break
			}
		}
		p["server"] = picked.String()
	}
}

// LoadOrCreateSecret reads the controller secret from path, generating a
// random one on first use. The engine side (Go) is always the creator, the
// Dart side only reads, so both never disagree.
func LoadOrCreateSecret(path string) string {
	if data, err := os.ReadFile(path); err == nil {
		if s := strings.TrimSpace(string(data)); len(s) >= 16 {
			return s
		}
	}
	b := make([]byte, SecretLength/2)
	if _, err := rand.Read(b); err != nil {
		return ""
	}
	s := hex.EncodeToString(b)
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return ""
	}
	if err := os.WriteFile(path, []byte(s), 0o600); err != nil {
		return ""
	}
	return s
}
