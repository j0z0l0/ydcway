// Package ydcwaycore is a thin wrapper around mihomo, exported to Android
// through gomobile bind (NW-009 combined PoC, ADR-003 path A: in-process
// embedding, GPL-3.0).
//
// Design constraints:
//   - Minimal surface: BuildConfig / BuildProbeConfig / Start / Stop / Version only.
//   - On Android the VpnService fd is passed via mihomo's tun.file-descriptor
//     (the fd must be valid in the caller's process, see
//     docs/engine-mihomo-evaluation.md 5.1).
//   - No credential handling here: configs are built by the Kotlin layer and
//     credentials live only in the app's private storage.
//
// NOTE: keep all comments ASCII-only. gomobile copies doc comments into the
// generated Java facade and javac runs with the platform default encoding,
// so non-ASCII comments break the AAR build on non-UTF-8 systems.
package ydcwaycore

import (
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"sync"
	"time"

	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/hub/executor"
	"github.com/metacubex/mihomo/hub/route"
	mlog "github.com/metacubex/mihomo/log"
	"gopkg.in/yaml.v3"

	"github.com/aiydc/ydcway-core/internal/engcore"
)

// hasGeoData reports whether dir holds a geodata database mihomo can load.
// Naming mirrors constant.Path.MMDB / GeoIP dat discovery so a file the engine
// would find is exactly what we count here.
func hasGeoData(dir string) bool {
	if dir == "" {
		return false
	}
	for _, name := range []string{"geoip.metadb", "Country.mmdb", "geoip.db", "GeoIP.dat"} {
		if st, err := os.Stat(filepath.Join(dir, name)); err == nil && !st.IsDir() && st.Size() > 0 {
			return true
		}
	}
	return false
}

// buildVersion is injected by the build script via -ldflags.
var buildVersion = "unknown"

const ctrlSecretPath = "/data/data/com.aiydc.ydcway/files/ctrl_secret.txt"

var (
	logOnce sync.Once
	logFile *os.File
)

// startLogCapture subscribes to mihomo's internal log channel and mirrors the
// events into a file. On Android the process stdout is not readable (logcat
// does not receive it), so this is the only way to observe engine internals.
// The file is rotated at 2 MiB (E-3): an append-only debug log on a phone
// grows unbounded otherwise.
func startLogCapture(path string) {
	logOnce.Do(func() {
		if info, err := os.Stat(path); err == nil && info.Size() > 2<<20 {
			_ = os.Rename(path, path+".old")
		}
		f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o600)
		if err != nil {
			return
		}
		logFile = f
		sub := mlog.Subscribe()
		go func() {
			for ev := range sub {
				fmt.Fprintf(f, "%s [%s] %s\n",
					time.Now().Format("15:04:05.000"), ev.LogLevel.String(), ev.Payload)
			}
		}()
	})
}

// BuildConfig builds a complete runtime config from share links (vless:// etc,
// one per line, as supported by mihomo's converter): parsed proxies + a select
// group named PROXY + tun(file-descriptor) + DNS + a MATCH rule pointing at
// the group. The first link stays the group's default selection, so the node
// the UI picked is the one traffic uses until the UI switches it through the
// controller (no tunnel rebuild, no dead window).
//
// split routes domestic traffic directly: CN domain suffixes and CN IP ranges
// bypass the node, everything else goes through the selected proxy. The GEOIP
// rule needs a geodata file in homeDir (geoip.metadb / Country.mmdb / geoip.db);
// when it is missing the rule is left out instead of failing the whole config,
// so a device without the database still connects (just without IP-level split).
func BuildConfig(links string, fd int, split bool, homeDir string) (string, error) {
	if links == "" {
		return "", errors.New("ydcwaycore: empty links")
	}
	if fd <= 0 {
		return "", errors.New("ydcwaycore: invalid tun fd")
	}
	if homeDir != "" {
		// mihomo resolves geodata relative to its home dir; the Android layer
		// copies geoip.metadb into the app's files dir before calling this.
		constant.SetHomeDir(homeDir)
	}
	proxies := engcore.ParseLinks(links)
	if len(proxies) == 0 {
		return "", errors.New("ydcwaycore: no proxies parsed from links")
	}
	engcore.ResolveServers(proxies)
	rules := make([]string, 0, 3)
	if split {
		rules = append(rules, "DOMAIN-SUFFIX,cn,DIRECT")
		if hasGeoData(homeDir) {
			rules = append(rules, "GEOIP,CN,DIRECT")
		}
	}
	rules = append(rules, "MATCH,"+engcore.ProxyGroup)
	return marshalRuntimeConfig(proxies, map[string]any{
		"rules": rules,
		// IPv6: VpnService routes ::/0 into the tunnel, so the engine must own
		// the v6 side. ipv6 turns on the v6 fake-ip pool (names resolve into
		// the pool, so dual-stack lookups can fall back to a working egress);
		// without it the gvisor stack drops every v6 packet the system routes
		// in and v6 sites stall until the client gives up.
		"ipv6": true,
		"tun": map[string]any{
			// fd comes from VpnService.establish(): routes/permissions were set
			// by the system; the engine must not touch them (auto-route on
			// non-root Android would route its own egress back into the tunnel).
			"enable":                true,
			"file-descriptor":       fd,
			"stack":                 "gvisor",
			"mtu":                   1500,
			"auto-route":            false,
			"auto-detect-interface": false,
			"dns-hijack":            []string{"any:53"},
			// Mirror the VpnService v6 address. mihomo parses these as
			// netip.Prefix, so the CIDR suffix is mandatory: a bare address
			// fails config parse and aborts the whole engine start, leaving
			// the established TUN blackholing all phone traffic.
			"inet6-address": []string{"fdfe:dcba:9876::1/126"},
		},
		// No "log" key: mihomo has no log.file config option. Engine log
		// capture happens in startLogCapture (channel subscription to
		// mihomo.log with 2 MiB rotation); a YAML log block is dead config.
	}), nil
}

// marshalRuntimeConfig assembles the shared skeleton both platforms use:
// loopback controller with a per-install secret, fake-ip DNS, one select group
// named PROXY holding every proxy, and MATCH -> PROXY.
func marshalRuntimeConfig(proxies []map[string]any, extra map[string]any) string {
	names := make([]string, 0, len(proxies))
	for _, p := range proxies {
		if n, ok := p["name"].(string); ok {
			names = append(names, n)
		}
	}
	cfg := map[string]any{
		"mixed-port":          17890,
		"allow-lan":           false,
		"mode":                "rule",
		"log-level":           "info",
		"external-controller": engcore.CtrlAddr,
		"secret":              engcore.LoadOrCreateSecret(ctrlSecretPath),
		"find-process-mode":   "off",
		"profile":             map[string]any{"store-selected": false},
		"dns": map[string]any{
			"enable":        true,
			"enhanced-mode": "fake-ip",
			// v6 fake-ip pool, matching the tunnel v6 address (tun inet6
			// fdfe:dcba:9876::1/126). No default exists in mihomo; without
			// it, ipv6: true leaves AAAA on real addresses and v6 egress
			// through a v4-only node fails instead of falling back.
			// Width matters: the pool math (fakeip/pool.go) skips the first
			// four addresses (host/gateway), so /126 (4 addresses total)
			// is rejected with "ipnet don't have valid ip" -- /120 it is.
			"fake-ip-range6": "fdfe:dcba:9876::/120",
			"nameserver":     []string{"223.5.5.5", "119.29.29.29"},
		},
		"proxies": proxies,
		"proxy-groups": []any{map[string]any{
			"name":    engcore.ProxyGroup,
			"type":    "select",
			"proxies": names,
		}},
		"rules": []string{"MATCH," + engcore.ProxyGroup},
	}
	for k, v := range extra {
		cfg[k] = v
	}
	b, _ := yaml.Marshal(cfg)
	return string(b)
}

// BuildProbeConfig builds a tun-free config that exposes every link as its own
// proxy (name nw-host-port) behind a url-test group. The app uses it to
// measure which public nodes really work before offering them to the user;
// the controller is the same loopback port as the normal engine.
func BuildProbeConfig(links string) (string, error) {
	proxies := engcore.ParseLinks(links)
	if len(proxies) == 0 {
		return "", errors.New("ydcwaycore: no probeable links")
	}
	names := make([]string, 0, len(proxies))
	for _, p := range proxies {
		if n, ok := p["name"].(string); ok {
			names = append(names, n)
		}
	}
	cfg := map[string]any{
		"mode":                "rule",
		"log-level":           "warning",
		"external-controller": engcore.CtrlAddr,
		"secret":              engcore.LoadOrCreateSecret(ctrlSecretPath),
		"proxies":             proxies,
		"proxy-groups": []any{map[string]any{
			"name":     "auto",
			"type":     "url-test",
			"proxies":  names,
			"url":      "https://www.gstatic.com/generate_204",
			"interval": 600,
		}},
		"rules": []string{"MATCH,auto"},
	}
	b, err := yaml.Marshal(cfg)
	if err != nil {
		return "", err
	}
	return string(b), nil
}

var (
	engineMu          sync.Mutex
	controllerStarted bool
)

// ensureController starts the loopback REST controller once per process.
//
// mihomo's ReCreateServer only binds listeners and never closes the previous
// ones, so calling it twice panics on "address already in use" and aborts the
// whole process. The controller keeps running across Stop(), and it always
// serves whatever config the executor currently holds, so once is enough.
// It is loopback-only and secret-protected (SECURITY.md: the Stage 0 probe
// config had a secret, the production configs had dropped it - restored).
func ensureController() {
	if controllerStarted {
		return
	}
	ln, err := net.Listen("tcp", engcore.CtrlAddr)
	if err != nil {
		return
	}
	_ = ln.Close()
	route.ReCreateServer(&route.Config{
		Addr:   engcore.CtrlAddr,
		Secret: engcore.LoadOrCreateSecret(ctrlSecretPath),
	})
	controllerStarted = true
}

// Start parses and applies a mihomo (Clash) YAML config.
func Start(rawConfig string) error {
	if rawConfig == "" {
		return errors.New("ydcwaycore: empty config")
	}
	engineMu.Lock()
	defer engineMu.Unlock()
	startLogCapture("/data/data/com.aiydc.ydcway/files/mihomo.log")
	cfg, err := executor.ParseWithBytes([]byte(rawConfig))
	if err != nil {
		return err
	}
	// force=true: apply immediately on first start (same as CMFA startTun).
	executor.ApplyConfig(cfg, true)
	// ApplyConfig starts the inbound listeners but not the REST controller;
	// that normally lives in hub.Parse. The app UI reads delay / exit / traffic
	// from the controller, so make sure it is listening (loopback, secret).
	ensureController()
	return nil
}

// Stop shuts the engine down and releases the tun and routes.
func Stop() {
	engineMu.Lock()
	defer engineMu.Unlock()
	executor.Shutdown()
}

// Version returns the mihomo version identifier injected at build time.
func Version() string {
	return buildVersion
}
