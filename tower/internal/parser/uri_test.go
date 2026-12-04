package parser

import (
	"reflect"
	"testing"
)

func TestSIP003Fields(t *testing.T) {
	cases := []struct {
		in   string
		want []string
	}{
		{"a;b", []string{"a", "b"}},
		{`a\;b`, []string{`a;b`}},
		{`a\\b`, []string{`a\b`}},
		{`a\;b\\c;d`, []string{`a;b\c`, "d"}},
		{"", []string{""}},
		{`a\`, nil},
	}
	for _, tc := range cases {
		got := sip003Fields(tc.in)
		if !reflect.DeepEqual(got, tc.want) {
			t.Errorf("sip003Fields(%q) = %q, want %q", tc.in, got, tc.want)
		}
	}
}

func TestV2RayPluginOptionsEscaped(t *testing.T) {
	opts := v2rayPluginOptions(`v2ray-plugin;mode=websocket;path=/foo\;bar;host=h\;x`)
	if opts == nil {
		t.Fatal("v2rayPluginOptions returned nil")
	}
	if opts.path != "/foo;bar" {
		t.Errorf("path = %q, want %q", opts.path, "/foo;bar")
	}
	if opts.host != "h;x" {
		t.Errorf("host = %q, want %q", opts.host, "h;x")
	}
	if opts.transport != "ws" {
		t.Errorf("transport = %q, want %q", opts.transport, "ws")
	}
	if got := v2rayPluginOptions(`v2ray-plugin;path=/foo\`); got != nil {
		t.Errorf("dangling backslash must fail parsing, got %+v", got)
	}
}

func TestSimpleObfsOptionsEscaped(t *testing.T) {
	mode, host := simpleObfsOptions(`obfs-local;obfs=http;obfs-host=a\;b`)
	if mode != "http" || host != "a;b" {
		t.Errorf("simpleObfsOptions = (%q, %q), want (%q, %q)", mode, host, "http", "a;b")
	}
	if mode, host := simpleObfsOptions(`obfs-local;obfs-host=a\`); mode != "" || host != "" {
		t.Errorf("dangling backslash must fail parsing, got (%q, %q)", mode, host)
	}
}

func TestShadowrocketTrojanWSOptionsEscaped(t *testing.T) {
	opts := shadowrocketTrojanWebSocketOptions(`obfs-local;obfs=ws;host=h\;x`)
	if opts == nil {
		t.Fatal("shadowrocketTrojanWebSocketOptions returned nil")
	}
	if opts.host != "h;x" {
		t.Errorf("host = %q, want %q", opts.host, "h;x")
	}
}
func TestNormalizedSNI(t *testing.T) {
	cases := []struct{ in, want string }{
		{"HTTPS://cover.example.com/", "cover.example.com"},
		{"http://cover.example.com", "cover.example.com"},
		{"http://cover.example.com:8080/x?y=1", "cover.example.com"},
		{"http://user@cover.example.com/", "cover.example.com"},
		{"cover.example.com", "cover.example.com"},
		{"off", "off"},
		{"", ""},
		{"http://", "http://"},
		{"ftp://cover.example.com", "ftp://cover.example.com"},
	}
	for _, tc := range cases {
		if got := normalizedSNI(tc.in); got != tc.want {
			t.Errorf("normalizedSNI(%q) = %q, want %q", tc.in, got, tc.want)
		}
	}
}

func TestArgoSBXLink(t *testing.T) {
	raw := "vless://210d87c9-0000-4000-8000-000000000000@203.0.113.7:55378?type=xhttp&encryption=mlkem768x25519plus.native.0rtt.TestClientKey&mode=auto&security=reality&pbk=TestPublicKeyAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA&sid=2b82f5c8&fp=chrome&flow=xtls-rprx-vision&sni=http://cover.example.com&path=uuid-xh#Argo XHTTP"
	node := ParseURI(raw, "test")
	if node == nil {
		t.Fatal("ParseURI returned nil")
	}
	if node.SNI != "cover.example.com" {
		t.Errorf("sni = %q, want %q", node.SNI, "cover.example.com")
	}
	if node.RealitySupportX25519MLKEM768 != nil {
		t.Errorf("support flag must be unset, got %v", *node.RealitySupportX25519MLKEM768)
	}
	if !node.UsesVLESSMLKEMEncryption() {
		t.Errorf("UsesVLESSMLKEMEncryption must be true for %q", node.VLESSEncryption)
	}
}

func TestSupportX25519MLKEM768FalseIsDropped(t *testing.T) {
	base := "vless://b831381d-6324-4d53-ad4f-8cda48b30811@edge.example.com:11001?security=reality&encryption=none&type=tcp&flow=xtls-rprx-vision&pbk=TestPublicKeyAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA&sid=0123456789abcdef&sni=k0g1h.example.com&fp=chrome"
	if node := ParseURI(base+"&support-x25519mlkem768=false", "test"); node == nil || node.RealitySupportX25519MLKEM768 != nil {
		t.Errorf("an explicit false must be dropped, got %+v", node)
	}
	if node := ParseURI(base+"&support-x25519mlkem768=true", "test"); node == nil || node.RealitySupportX25519MLKEM768 == nil || !*node.RealitySupportX25519MLKEM768 {
		t.Errorf("an explicit true must be kept, got %+v", node)
	}
}

func TestParseEndpointTrailingSlash(t *testing.T) {
	// ss:// links often carry a slash before the query
	// (ss://...@host:8388/?plugin=...); the slash must not eat the port.
	host, port := parseEndpoint("5.6.7.8:8388/")
	if host != "5.6.7.8" || port != 8388 {
		t.Errorf("parseEndpoint(%q) = %q, %d; want %q, %d", "5.6.7.8:8388/", host, port, "5.6.7.8", 8388)
	}
	host, port = parseEndpoint("[fd00::1]:443/")
	if host != "fd00::1" || port != 443 {
		t.Errorf("parseEndpoint(%q) = %q, %d; want %q, %d", "[fd00::1]:443/", host, port, "fd00::1", 443)
	}
}
