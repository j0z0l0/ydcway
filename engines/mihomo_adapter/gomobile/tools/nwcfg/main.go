// Command nwcfg builds a tun-free mihomo config for the Windows desktop app
// from share links, so the Flutter side never has to parse vless/ss itself.
//
// Usage:
//
//	nwcfg -links current.txt -out config.yaml -port 17890 -ctrl 39090 -secret-file ctrl_secret.txt
//
// All converted links are exposed as proxies behind a select group named
// PROXY (the Dart UI reads and switches it through the controller); the first
// link is the group's default selection, so the node the UI picked is the one
// traffic uses. Parsing/naming/secret helpers live in internal/engcore, the
// same package the Android wrapper uses, so the two ends cannot drift.
package main

import (
	"flag"
	"fmt"
	"os"

	"github.com/aiydc/ydcway-core/internal/engcore"
	"gopkg.in/yaml.v3"
)

func main() {
	linksPath := flag.String("links", "current.txt", "file with one share link per line")
	out := flag.String("out", "config.yaml", "output config path")
	port := flag.Int("port", 17890, "mixed-port for the local proxy")
	ctrl := flag.Int("ctrl", 39090, "external-controller port (bound to 127.0.0.1)")
	mode := flag.String("mode", "global", "global = everything through the node; split = domestic IPs direct")
	secretFile := flag.String("secret-file", "", "path of the controller secret (created on first use)")
	flag.Parse()

	raw, err := os.ReadFile(*linksPath)
	if err != nil {
		fail(err)
	}
	proxies := engcore.ParseLinks(string(raw))
	if len(proxies) == 0 {
		fail(fmt.Errorf("no proxy parsed from %s", *linksPath))
	}
	engcore.ResolveServers(proxies)

	names := make([]string, 0, len(proxies))
	for _, p := range proxies {
		if n, ok := p["name"].(string); ok {
			names = append(names, n)
		}
	}

	rules := []string{}
	if *mode == "split" {
		// 国内网站直连：先按域名后缀和 IP 归属把国内流量放过去，其余才走节点。
		rules = append(rules,
			"DOMAIN-SUFFIX,cn,DIRECT",
			"GEOIP,CN,DIRECT",
		)
	}
	rules = append(rules, "MATCH,"+engcore.ProxyGroup)

	cfg := map[string]any{
		"mixed-port":          *port,
		"allow-lan":           false,
		"mode":                "rule",
		"log-level":           "info",
		"external-controller": fmt.Sprintf("127.0.0.1:%d", *ctrl),
		"find-process-mode":   "off",
		"profile":             map[string]any{"store-selected": false},
		"dns": map[string]any{
			"enable":        true,
			"enhanced-mode": "fake-ip",
			"nameserver":    []string{"223.5.5.5", "119.29.29.29"},
		},
		"proxies": proxies,
		"proxy-groups": []any{map[string]any{
			"name":    engcore.ProxyGroup,
			"type":    "select",
			"proxies": names,
		}},
		"rules": rules,
	}
	if *secretFile != "" {
		if s := engcore.LoadOrCreateSecret(*secretFile); s != "" {
			cfg["secret"] = s
		}
	}

	b, err := yaml.Marshal(cfg)
	if err != nil {
		fail(err)
	}
	if err := os.WriteFile(*out, b, 0o600); err != nil {
		fail(err)
	}
	fmt.Printf("ok proxies=%d node=%s\n", len(proxies), names[0])
}

func fail(err error) {
	fmt.Fprintf(os.Stderr, "nwcfg: %v\n", err)
	os.Exit(1)
}
