package generator

import (
	"encoding/base64"
	"strings"
	"testing"

	"github.com/kenzok8/tower/internal/model"
	"github.com/kenzok8/tower/internal/parser"
)

const testRealityKey = "jNXHt1yRo0vDuchQlIP6Z0ZvjT3KtzVI-T4E7RoLJS0"

func parsed(t *testing.T, link string) model.ProxyNode {
	t.Helper()
	n := parser.ParseURI(link, "s")
	if n == nil {
		t.Fatalf("%s: rejected", link)
	}
	return *n
}

func TestClashServerNameKey(t *testing.T) {
	trojan := parsed(t, "trojan://pw@1.2.3.4:443?sni=a.com")
	vless := parsed(t, "vless://"+testUUID+"@1.2.3.4:443?security=tls&sni=a.com")
	for _, target := range []model.ClientTarget{model.ClientClashoo, model.ClientStash, model.ClientOpenClash, model.ClientKaring} {
		if out := clashNode(trojan, target); !strings.Contains(out, "    sni: \"a.com\"") || strings.Contains(out, "servername") {
			t.Errorf("%s trojan:\n%s", target, out)
		}
		if out := clashNode(vless, target); !strings.Contains(out, "    servername: \"a.com\"") {
			t.Errorf("%s vless:\n%s", target, out)
		}
	}
}

func TestInferredTransportHost(t *testing.T) {
	q := "?security=tls&path=%2Fa&sni=cdn.com&type="
	cases := []struct{ link, want string }{
		{"vless://" + testUUID + "@1.2.3.4:443" + q + "ws", "cdn.com"},
		{"trojan://pw@1.2.3.4:443" + q + "ws", "cdn.com"},
		{"vmess://" + testUUID + "@1.2.3.4:443" + q + "httpupgrade", "cdn.com"},
		{"vless://" + testUUID + "@best.example.com:443" + q + "ws", "cdn.com"},
		{"vless://" + testUUID + "@cdn.com:443" + q + "ws", ""},
		{"vless://" + testUUID + "@1.2.3.4:443" + q + "ws&host=h.com", "h.com"},
		{"vless://" + testUUID + "@1.2.3.4:443" + q + "grpc", ""},
		{"vless://" + testUUID + "@1.2.3.4:443?type=ws&sni=cdn.com", ""},
		{"vless://" + testUUID + "@1.2.3.4:443?type=ws&security=reality&sni=cdn.com&pbk=" + testRealityKey, ""},
	}
	for _, tc := range cases {
		n := parsed(t, tc.link)
		if got := exportableTransportHost(n); got != tc.want {
			t.Errorf("%s: host = %q, want %q", tc.link, got, tc.want)
		}
		if tc.want != "" && !strings.Contains(clashNode(n, model.ClientClashoo), `Host: "`+tc.want+`"`) {
			t.Errorf("%s: Clash output lacks Host", tc.link)
		}
	}

	clash := parsed(t, cases[3].link)
	clash.RawURI = "clash://local/best.example.com"
	if got := exportableTransportHost(clash); got != "" {
		t.Errorf("Clash domain endpoint inferred %q", got)
	}
	// A complete domain link is shared as written.
	if got := Link(parsed(t, cases[3].link)); got != cases[3].link {
		t.Errorf("link rebuilt: %s", got)
	}
}

func TestVMessRealityExport(t *testing.T) {
	n := parsed(t, "vmess://"+testUUID+"@1.2.3.4:443?security=reality&sni=a.com&fp=chrome&sid=01&pbk="+testRealityKey+"#v")
	for _, target := range []model.ClientTarget{model.ClientClashoo, model.ClientClashooSB} {
		out, err := Generate(Options{Target: target, Nodes: []model.ProxyNode{n}})
		if err != nil || !strings.Contains(out, testRealityKey) {
			t.Errorf("%s: err=%v, key kept=%v", target, err, strings.Contains(out, testRealityKey))
		}
	}
	for _, target := range []model.ClientTarget{model.ClientSurge, model.ClientSurgeMac, model.ClientShadowrocket, model.ClientDAE, model.ClientHonk} {
		if Expressible(target, n) {
			t.Errorf("%s accepts a node it cannot write", target)
		}
	}
	n.RawURI = ""
	back := parsed(t, Link(n))
	if back.RealityPublicKey != testRealityKey || back.RealityShortID != "01" || back.UUID != testUUID || back.Name != "v" {
		t.Errorf("round trip: %+v", back)
	}
}

func TestPlainVMessURLSharedAsJSON(t *testing.T) {
	link := Link(parsed(t, "vmess://"+testUUID+"@1.2.3.4:443?security=tls&type=ws&path=%2Fa&host=h.com&fp=chrome#x"))
	raw, err := base64.StdEncoding.DecodeString(strings.TrimPrefix(link, "vmess://"))
	if err != nil {
		t.Fatalf("not JSON form: %s", link)
	}
	for _, want := range []string{`"id":"` + testUUID, `"host":"h.com"`, `"path":"/a"`, `"tls":"tls"`, `"fp":"chrome"`} {
		if !strings.Contains(string(raw), want) {
			t.Errorf("missing %s in %s", want, raw)
		}
	}
}

// A node the target cannot carry must not make the export's plan digest differ
// from the preflight the caller approved.
func TestPreflightDigestMatchesExport(t *testing.T) {
	plain := parsed(t, "vless://"+testUUID+"@1.2.3.4:443?security=tls&sni=a.com#ok")
	wrapped := model.ProxyNode{
		Kind: model.KindShadowsocks, Name: "wrapped", Server: "1.2.3.4", Port: 443, Cipher: "aes-128-gcm", Password: "p",
		Plugin: "shadow-tls", ShadowTLS: &model.ShadowTLSOptions{Version: 3, Host: "a.com", Password: "s"},
	}
	opts := Options{Target: model.ClientClashooSB, Nodes: []model.ProxyNode{plain, wrapped}, Strict: true}
	opts.PlanDigest = Preflight(opts).PlanDigest
	out, err := Generate(opts)
	if err != nil {
		t.Fatalf("export refused its own preflight: %v", err)
	}
	if strings.Contains(out, "wrapped") {
		t.Error("ShadowTLS node exported without its wrapper")
	}
}
