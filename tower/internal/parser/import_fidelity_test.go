package parser

import (
	"encoding/base64"
	"testing"

	"github.com/kenzok8/tower/internal/model"
)

const (
	fidelityUUID = "11111111-2222-3333-4444-555555555555"
	fidelityKey  = "jNXHt1yRo0vDuchQlIP6Z0ZvjT3KtzVI-T4E7RoLJS0"
)

func vmessJSON(fields string) string {
	return "vmess://" + base64.StdEncoding.EncodeToString([]byte(
		`{"v":"2","ps":"v","add":"1.2.3.4","port":"443","id":"`+fidelityUUID+`","net":"tcp",`+fields+`}`))
}

func TestSingleSecretUserinfo(t *testing.T) {
	cases := map[string]string{
		"hysteria2://user:pass@1.2.3.4:443?sni=a.com": "user:pass",
		"hy2://user:pa:ss@1.2.3.4:443,5000-6000":      "user:pa:ss",
		"trojan://user:pass@1.2.3.4:443":              "user:pass",
		"anytls://user:pass@1.2.3.4:443":              "user:pass",
		"trojan://plain@1.2.3.4:443":                  "plain",
		"trojan://us%3Apw@1.2.3.4:443":                "us:pw",
		"trojan://a%2541b@1.2.3.4:443":                "a%41b",
	}
	for link, want := range cases {
		n := ParseURI(link, "s")
		if n == nil {
			t.Errorf("%s: rejected", link)
		} else if n.Password != want {
			t.Errorf("%s: password = %q, want %q", link, n.Password, want)
		}
	}
	if n := ParseURI("socks5://user:pass@1.2.3.4:1080", "s"); n == nil || n.Username != "user" || n.Password != "pass" {
		t.Errorf("socks5 userinfo = %+v", n)
	}
	if n := ParseURI("tuic://"+fidelityUUID+":pass@1.2.3.4:443", "s"); n == nil || n.UUID != fidelityUUID || n.Password != "pass" {
		t.Errorf("tuic userinfo = %+v", n)
	}
}

func TestLegacyVMessVerification(t *testing.T) {
	base := "vmess://" + base64.StdEncoding.EncodeToString([]byte("auto:"+fidelityUUID+"@1.2.3.4:443")) + "?tls=1"
	cases := map[string]bool{
		"":                                      false,
		"&tls-verification=1":                   false,
		"&tls-verification=0":                   true,
		"&allowInsecure=1":                      true,
		"&allowInsecure=0":                      false,
		"&allowInsecure=0&tls-verification=0":   false,
		"&allowInsecure=1&tls-verification=1":   true,
		"&allowInsecure=&tls-verification=true": false,
	}
	for suffix, want := range cases {
		n := ParseURI(base+suffix, "s")
		if n == nil {
			t.Errorf("%q: rejected", suffix)
		} else if n.SkipCertificateVerification != want {
			t.Errorf("%q: skip = %v, want %v", suffix, n.SkipCertificateVerification, want)
		}
	}
}

func TestUnusableLinksRejected(t *testing.T) {
	legacy := base64.StdEncoding.EncodeToString([]byte("auto:" + fidelityUUID + "@1.2.3.4:443"))
	for _, link := range []string{
		"trojan://pw@1.2.3.4:443?security=none&type=grpc",
		"vless://" + fidelityUUID + "@1.2.3.4:443?security=reality&sni=a.com",
		"vless://" + legacy + "?security=reality&sni=a.com",
		"trojan://pw@1.2.3.4:443?security=reality&sni=a.com",
		vmessJSON(`"tls":"reality","sni":"a.com"`),
		"vmess://" + legacy + "?tls=reality",
		"vmess://" + fidelityUUID + "@1.2.3.4:443?security=reality&sni=a.com",
		"vmess://ws+tls:" + fidelityUUID + "-0@1.2.3.4:443",
	} {
		if n := ParseURI(link, "s"); n != nil {
			t.Errorf("%s: imported as %+v", link, n)
		}
	}
	for _, link := range []string{
		"trojan://pw@1.2.3.4:443",
		"trojan://pw@1.2.3.4:443?security=tls",
		"vless://" + fidelityUUID + "@1.2.3.4:443?security=none",
		"vless://" + legacy + "?tls=1",
		vmessJSON(`"tls":""`),
	} {
		if ParseURI(link, "s") == nil {
			t.Errorf("%s: rejected", link)
		}
	}
}

func TestVMessReality(t *testing.T) {
	legacy := base64.StdEncoding.EncodeToString([]byte("auto:" + fidelityUUID + "@1.2.3.4:443"))
	for _, link := range []string{
		vmessJSON(`"tls":"reality","sni":"a.com","pbk":"` + fidelityKey + `","sid":"01","fp":"chrome"`),
		"vmess://" + fidelityUUID + "@1.2.3.4:443?security=reality&sni=a.com&fp=chrome&sid=01&pbk=" + fidelityKey,
		"vmess://" + legacy + "?tls=reality&sni=a.com&fp=chrome&sid=01&pbk=" + fidelityKey,
	} {
		n := ParseURI(link, "s")
		if n == nil {
			t.Errorf("%s: rejected", link)
			continue
		}
		if n.Kind != model.KindVMess || n.UUID != fidelityUUID || n.Cipher != "auto" || !n.TLS || n.SNI != "a.com" ||
			n.RealityPublicKey != fidelityKey || n.RealityShortID != "01" || n.Fingerprint != "chrome" {
			t.Errorf("%s: %+v", link, n)
		}
	}
}

func TestVMessURLForm(t *testing.T) {
	n := ParseURI("vmess://"+fidelityUUID+"@1.2.3.4:443?encryption=aes-128-gcm&alterId=2&security=tls&type=ws&path=%2Fa&host=h.com&sni=a.com#x", "s")
	if n == nil {
		t.Fatal("rejected")
	}
	if n.UUID != fidelityUUID || n.Cipher != "aes-128-gcm" || n.AlterID == nil || *n.AlterID != 2 ||
		!n.TLS || n.Transport != "ws" || n.Path != "/a" || n.HostHeader != "h.com" || n.Name != "x" {
		t.Errorf("%+v", n)
	}
}

func parseOne(t *testing.T, yaml string) model.ProxyNode {
	t.Helper()
	p := Parse([]byte("proxies:\n"+yaml), "s")
	if len(p.Nodes) != 1 || p.RejectedLineCount != 0 {
		t.Fatalf("nodes=%d rejected=%d for %s", len(p.Nodes), p.RejectedLineCount, yaml)
	}
	return p.Nodes[0]
}

func TestClashListFields(t *testing.T) {
	for _, alpn := range []string{"[h2, http/1.1]", `"h2,http/1.1"`, "\n      - h2\n      - http/1.1"} {
		n := parseOne(t, "  - name: e\n    type: trojan\n    server: 1.2.3.4\n    port: 443\n    password: p\n    alpn: "+alpn+"\n")
		if n.ALPN != "h2,http/1.1" {
			t.Errorf("alpn %q = %q", alpn, n.ALPN)
		}
	}
	wg := "  - {name: w, type: wireguard, server: 1.2.3.4, port: 443, private-key: a, public-key: b, ip: 10.0.0.2"
	n := parseOne(t, wg+", reserved: [1, 2, 3], allowed-ips: [10.0.0.0/8], dns: [1.1.1.1, 8.8.8.8]}\n")
	if n.WireGuardReserved != "1,2,3" || n.WireGuardAllowedIPs != "10.0.0.0/8" || n.WireGuardDNS != "1.1.1.1,8.8.8.8" {
		t.Errorf("wireguard lists: %q %q %q", n.WireGuardReserved, n.WireGuardAllowedIPs, n.WireGuardDNS)
	}
	if n := parseOne(t, wg+"}\n"); n.WireGuardAllowedIPs != "0.0.0.0/0,::/0" || n.WireGuardReserved != "" {
		t.Errorf("wireguard defaults: %q %q", n.WireGuardAllowedIPs, n.WireGuardReserved)
	}
	n = parseOne(t, "  - {name: h, type: vmess, server: 1.2.3.4, port: 80, uuid: "+fidelityUUID+", network: http, http-opts: {path: [/a], headers: {Host: [h.com]}}}\n")
	if n.Path != "/a" || n.HostHeader != "h.com" {
		t.Errorf("http-opts: path %q host %q", n.Path, n.HostHeader)
	}
}

func TestClashSnellWrappers(t *testing.T) {
	head := "  - {name: e, type: snell, server: 1.2.3.4, port: 443, psk: password12345, version: 4"
	for _, opts := range []string{
		", obfs-opts: {mode: shadow-tls, host: a.com, password: s, version: 3}}\n",
		", plugin: shadow-tls, plugin-opts: {host: a.com, password: s, version: 3}}\n",
	} {
		n := parseOne(t, head+opts)
		if n.Plugin != "shadow-tls" || n.ShadowTLS == nil || n.ShadowTLS.Host != "a.com" ||
			n.ShadowTLS.Password != "s" || n.ShadowTLS.Version != 3 || n.Obfs != "" {
			t.Errorf("%s: %+v %+v", opts, n, n.ShadowTLS)
		}
	}
	if n := parseOne(t, head+", obfs-opts: {mode: http, host: a.com}}\n"); n.Obfs != "http" || n.ObfsParam != "a.com" {
		t.Errorf("http obfs = %q %q", n.Obfs, n.ObfsParam)
	}
	if n := parseOne(t, head+"}\n"); n.Obfs != "" || n.ShadowTLS != nil {
		t.Errorf("plain snell = %+v", n)
	}
	for _, opts := range []string{
		", obfs-opts: {mode: shadow-tls, host: a.com, version: 3}}\n",
		", obfs-opts: {mode: other}}\n",
		", plugin: other}\n",
	} {
		if p := Parse([]byte("proxies:\n"+head+opts), "s"); len(p.Nodes) != 0 || p.RejectedLineCount != 1 {
			t.Errorf("%s: nodes=%d rejected=%d", opts, len(p.Nodes), p.RejectedLineCount)
		}
	}
}
