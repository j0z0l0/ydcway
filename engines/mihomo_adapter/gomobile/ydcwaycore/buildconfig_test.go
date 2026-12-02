package ydcwaycore

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"gopkg.in/yaml.v3"
)

const testLink = "vless://11111111-2222-4333-8444-555555555555@node.example.com:443?security=tls&sni=node.example.com&type=ws&path=%2Fws#demo"

func build(t *testing.T, split bool, home string) map[string]any {
	t.Helper()
	raw, err := BuildConfig(testLink, 42, split, home)
	if err != nil {
		t.Fatalf("BuildConfig: %v", err)
	}
	var cfg map[string]any
	if err := yaml.Unmarshal([]byte(raw), &cfg); err != nil {
		t.Fatalf("yaml: %v\n%s", err, raw)
	}
	return cfg
}

func rulesOf(cfg map[string]any) []string {
	raw, _ := cfg["rules"].([]any)
	out := make([]string, 0, len(raw))
	for _, r := range raw {
		if s, ok := r.(string); ok {
			out = append(out, s)
		}
	}
	return out
}

func TestSplitOffOnlyMatchesProxy(t *testing.T) {
	cfg := build(t, false, "")
	rules := rulesOf(cfg)
	if len(rules) != 1 || !strings.HasPrefix(rules[0], "MATCH,") {
		t.Fatalf("split off should only have MATCH, got %v", rules)
	}
}

func TestSplitOnWithoutGeoDataUsesDomainRule(t *testing.T) {
	dir := t.TempDir()
	cfg := build(t, true, dir)
	rules := rulesOf(cfg)
	if len(rules) != 2 {
		t.Fatalf("want 2 rules, got %v", rules)
	}
	if rules[0] != "DOMAIN-SUFFIX,cn,DIRECT" {
		t.Fatalf("first rule = %q", rules[0])
	}
	for _, r := range rules {
		if strings.HasPrefix(r, "GEOIP,") {
			t.Fatalf("GEOIP must be skipped without geodata, got %v", rules)
		}
	}
}

func TestSplitOnWithGeoDataAddsGeoIP(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "geoip.metadb"), []byte("x"), 0o600); err != nil {
		t.Fatal(err)
	}
	rules := rulesOf(build(t, true, dir))
	want := []string{"DOMAIN-SUFFIX,cn,DIRECT", "GEOIP,CN,DIRECT"}
	if len(rules) < 2 || rules[0] != want[0] || rules[1] != want[1] {
		t.Fatalf("want %v first, got %v", want, rules)
	}
	if !strings.HasPrefix(rules[len(rules)-1], "MATCH,") {
		t.Fatalf("last rule must be MATCH, got %v", rules)
	}
}

func TestTunKeepsV6AndFd(t *testing.T) {
	cfg := build(t, false, "")
	tun, ok := cfg["tun"].(map[string]any)
	if !ok {
		t.Fatal("no tun block")
	}
	if got, _ := tun["file-descriptor"].(int); got != 42 {
		t.Fatalf("fd = %v", tun["file-descriptor"])
	}
	if got, _ := tun["auto-route"].(bool); got {
		t.Fatal("auto-route must stay false on Android")
	}
}
