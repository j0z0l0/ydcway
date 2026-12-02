// Command mihomo_config turns share links into a runnable mihomo config for
// testing (NW-009 verification helper; not part of the shipped app).
//
// Usage:
//
//	go run ./tools/mihomo_config -links vless.txt -index 0 -out test.yaml -port 17890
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
	linksPath := flag.String("links", "vless.txt", "file with one or more share links (one per line)")
	index := flag.Int("index", 0, "which link to use when the file has several")
	out := flag.String("out", "test.yaml", "output config path")
	port := flag.Int("port", 17890, "mixed-port for the local proxy")
	flag.Parse()

	raw, err := os.ReadFile(*linksPath)
	if err != nil {
		fail(err)
	}
	var lines []string
	for _, l := range strings.Split(string(raw), "\n") {
		l = strings.TrimSpace(l)
		if l != "" {
			lines = append(lines, l)
		}
	}
	if len(lines) == 0 {
		fail(fmt.Errorf("no links in %s", *linksPath))
	}
	if *index < 0 || *index >= len(lines) {
		fail(fmt.Errorf("index %d out of range (%d links)", *index, len(lines)))
	}
	link := lines[*index]

	proxies, err := convert.ConvertsV2Ray([]byte(link))
	if err != nil {
		fail(fmt.Errorf("convert failed: %w", err))
	}
	if len(proxies) == 0 {
		fail(fmt.Errorf("no proxy parsed"))
	}
	name, _ := proxies[0]["name"].(string)
	if name == "" {
		name = "node-1"
		proxies[0]["name"] = name
	}
	cfg := map[string]any{
		"mixed-port": *port,
		"allow-lan":  false,
		"mode":       "rule",
		"log-level":  "warning",
		"proxies":    proxies,
		"rules":      []string{"MATCH," + name},
	}
	b, err := yaml.Marshal(cfg)
	if err != nil {
		fail(err)
	}
	if err := os.WriteFile(*out, b, 0o600); err != nil {
		fail(err)
	}
	fmt.Printf("wrote %s (proxy name=%s)\n", *out, name)
}

func fail(err error) {
	fmt.Fprintln(os.Stderr, "error:", err)
	os.Exit(1)
}
