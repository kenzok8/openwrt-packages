package parser

import "testing"

func TestClashSupportX25519MLKEM768FalseIsDropped(t *testing.T) {
	text := `proxies:
  - name: "R"
    type: vless
    server: edge.example.com
    port: 11001
    uuid: b831381d-6324-4d53-ad4f-8cda48b30811
    network: tcp
    tls: true
    servername: k0g1h.example.com
    reality-opts:
      public-key: TestPublicKeyAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
      short-id: 0123456789abcdef
      support-x25519mlkem768: false
    client-fingerprint: chrome
    flow: xtls-rprx-vision
`
	content := parseClashYAML(text, "test")
	if len(content.Nodes) != 1 {
		t.Fatalf("parseClashYAML nodes = %d, rejected %d", len(content.Nodes), content.RejectedLineCount)
	}
	if content.Nodes[0].RealitySupportX25519MLKEM768 != nil {
		t.Errorf("an explicit false must be dropped, got %v", *content.Nodes[0].RealitySupportX25519MLKEM768)
	}
}
