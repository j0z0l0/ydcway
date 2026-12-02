// Command probe_config turns many share links into one mihomo config whose
// single outbound is a url-test group, so a batch of nodes can be probed in one
// run (NW-009 verification helper; not part of the shipped app).
//
// Usage:
//
//	go run ./tools/probe_config -links ok.txt -out all.yaml -port 17890
//
// It prints the proxy count and the group name on success.
package main

import (
	"flag"
	"fmt"
	"os"
	"strings"

	"github.com/metacubex/mihomo/common/convert"
	"gopkg.in/yaml.v3"
)

func main() {
	linksPath := flag.String("links", "vless.txt", "file with one share link per line")
	out := flag.String("out", "all.yaml", "output config path")
	port := flag.Int("port", 17890, "mixed-port for the local proxy")
	ctrl := flag.Int("ctrl", 39090, "external-controller port (bound to 127.0.0.1)")
	flag.Parse()

	raw, err := os.ReadFile(*linksPath)
	if err != nil {
		fail(err)
	}
	var lines []string
	for _, l := range strings.Split(string(raw), "\n") {
		l = strings.TrimSpace(l)
		if l != "" && !strings.HasPrefix(l, "#") {
			lines = append(lines, l)
		}
	}
	if len(lines) == 0 {
		fail(fmt.Errorf("no links in %s", *linksPath))
	}

	var proxies []map[string]any
	var names []string
	seen := map[string]bool{}
	for i, link := range lines {
		ps, err := convert.ConvertsV2Ray([]byte(link))
		if err != nil || len(ps) == 0 {
			fmt.Fprintf(os.Stderr, "skip line %d: %v\n", i+1, err)
			continue
		}
		for _, p := range ps {
			name := fmt.Sprintf("n%03d", len(names)+1)
			p["name"] = name
			proxies = append(proxies, p)
			names = append(names, name)
			seen[name] = true
		}
	}
	if len(proxies) == 0 {
		fail(fmt.Errorf("no proxy parsed from %d links", len(lines)))
	}

	cfg := map[string]any{
		"mixed-port":          *port,
		"allow-lan":           false,
		"mode":                "rule",
		"log-level":           "info",
		"external-controller": fmt.Sprintf("127.0.0.1:%d", *ctrl),
		"proxies":             proxies,
		"proxy-groups": []map[string]any{{
			"name":     "auto",
			"type":     "url-test",
			"proxies":  names,
			"url":      "https://www.gstatic.com/generate_204",
			"interval": 600,
			"timeout":  5000,
		}},
		"rules": []string{"MATCH,auto"},
	}
	b, err := yaml.Marshal(cfg)
	if err != nil {
		fail(err)
	}
	if err := os.WriteFile(*out, b, 0o600); err != nil {
		fail(err)
	}
	fmt.Printf("wrote %s (%d proxies, group=auto)\n", *out, len(proxies))
}

func fail(err error) {
	fmt.Fprintln(os.Stderr, "error:", err)
	os.Exit(1)
}
