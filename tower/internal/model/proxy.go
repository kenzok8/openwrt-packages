package model

import (
	"strings"
	"unicode"
)

// ProxyKind identifies the wire protocol of a proxy node. The raw values match
// the subscription URI scheme names used across the ecosystem.
type ProxyKind string

const (
	KindShadowsocks  ProxyKind = "ss"
	KindShadowsocksR ProxyKind = "ssr"
	KindVMess        ProxyKind = "vmess"
	KindVLESS        ProxyKind = "vless"
	KindTrojan       ProxyKind = "trojan"
	KindHysteria     ProxyKind = "hysteria"
	KindHysteria2    ProxyKind = "hysteria2"
	KindTUIC         ProxyKind = "tuic"
	KindWireGuard    ProxyKind = "wireguard"
	KindMASQUE       ProxyKind = "masque"
	KindOpenVPN      ProxyKind = "openvpn"
	KindAnyTLS       ProxyKind = "anytls"
	KindSnell        ProxyKind = "snell"
	KindSOCKS5       ProxyKind = "socks5"
	KindHTTP         ProxyKind = "http"
	KindUnknown      ProxyKind = "unknown"
)

// ShadowTLSOptions carries the ShadowTLS wrapper parameters. It mirrors the
// Swift ShadowTLSOptions: version is 1-3, host is the SNI/cover domain, and
// the password is the ShadowTLS handshake secret (empty only for v1).
type ShadowTLSOptions struct {
	Version                     int    `json:"version"`
	Host                        string `json:"host"`
	Password                    string `json:"password"`
	SkipCertificateVerification bool   `json:"skip_cert_verify,omitempty"`
}

// IsValid mirrors the Swift isValid: version 1-3, a host with no whitespace
// or commas, and a password except for v1 (which has no password field).
func (o ShadowTLSOptions) IsValid() bool {
	if o.Version < 1 || o.Version > 3 || o.Host == "" {
		return false
	}
	if strings.ContainsAny(o.Host, ",") {
		return false
	}
	for _, r := range o.Host {
		if unicode.IsSpace(r) {
			return false
		}
	}
	return o.Version == 1 || o.Password != ""
}

// ProxyNode is a fully parsed proxy endpoint. It mirrors the Swift ProxyNode so
// every protocol's connection parameters survive the parser→generator round
// trip without lossy compression.
type ProxyNode struct {
	ID       string    `json:"id"`
	SourceID string    `json:"source_id,omitempty"`
	Kind     ProxyKind `json:"kind"`
	Name     string    `json:"name"`
	Server   string    `json:"server"`
	Port     int       `json:"port"`

	Cipher   string `json:"cipher,omitempty"`
	Password string `json:"password,omitempty"`
	UUID     string `json:"uuid,omitempty"`
	Username string `json:"username,omitempty"`

	Transport     string `json:"transport,omitempty"`
	TransportMode string `json:"transport_mode,omitempty"`
	Plugin        string `json:"plugin,omitempty"`
	PluginMux     *bool  `json:"plugin_mux,omitempty"`
	// ShadowTLS is the ShadowTLS wrapper around an SS or Snell node (Surge
	// shadow-tls-* keys, Clash plugin-opts, or an ss:// SIP003 plugin).
	// Non-nil implies Plugin == "shadow-tls".
	ShadowTLS *ShadowTLSOptions `json:"shadow_tls,omitempty"`

	TLS        bool   `json:"tls,omitempty"`
	SNI        string `json:"sni,omitempty"`
	HostHeader string `json:"host_header,omitempty"`
	Path       string `json:"path,omitempty"`
	ALPN       string `json:"alpn,omitempty"`

	RealityPublicKey       string `json:"reality_public_key,omitempty"`
	RealityShortID         string `json:"reality_short_id,omitempty"`
	CertificateFingerprint string `json:"certificate_fingerprint,omitempty"`
	Fingerprint            string `json:"fingerprint,omitempty"`
	Flow                   string `json:"flow,omitempty"`
	// VLESSEncryption is Xray's VLESS encryption layer, unrelated to REALITY.
	// mihomo accepts it as a top-level vless option; sing-box has no equivalent.
	VLESSEncryption string `json:"vless_encryption,omitempty"`
	// RealitySpiderX is REALITY's spiderX path. Only the vless:// URI dialect
	// carries it; Clash reality-opts and sing-box's reality block do not.
	RealitySpiderX string `json:"reality_spider_x,omitempty"`
	// RealitySupportX25519MLKEM768 is the REALITY/TLS-layer X25519MLKEM768
	// key-share switch (mihomo reality-opts). A nil pointer means "unset";
	// only an explicit true is kept when parsing — a false value is
	// dropped, matching upstream.
	RealitySupportX25519MLKEM768 *bool `json:"reality_support_x25519mlkem768,omitempty"`

	SkipCertificateVerification bool `json:"skip_cert_verify,omitempty"`

	AlterID       *int   `json:"alter_id,omitempty"`
	ProtocolName  string `json:"protocol_name,omitempty"`
	ProtocolParam string `json:"protocol_param,omitempty"`
	Obfs          string `json:"obfs,omitempty"`
	ObfsParam     string `json:"obfs_param,omitempty"`

	IdleSessionCheckInterval *int `json:"idle_session_check_interval,omitempty"`
	IdleSessionTimeout       *int `json:"idle_session_timeout,omitempty"`
	MinIdleSession           *int `json:"min_idle_session,omitempty"`

	Version *int `json:"version,omitempty"`

	CongestionControl string `json:"congestion_control,omitempty"`
	UDPRelayMode      string `json:"udp_relay_mode,omitempty"`
	UDPRelayEnabled   *bool  `json:"udp_relay_enabled,omitempty"`
	PortHopping       string `json:"port_hopping,omitempty"`
	UpMbps            *int   `json:"up_mbps,omitempty"`
	DownMbps          *int   `json:"down_mbps,omitempty"`

	WireGuardPrivateKey          string `json:"wireguard_private_key,omitempty"`
	WireGuardPublicKey           string `json:"wireguard_public_key,omitempty"`
	WireGuardPreSharedKey        string `json:"wireguard_preshared_key,omitempty"`
	WireGuardIPv4                string `json:"wireguard_ipv4,omitempty"`
	WireGuardIPv6                string `json:"wireguard_ipv6,omitempty"`
	WireGuardAllowedIPs          string `json:"wireguard_allowed_ips,omitempty"`
	WireGuardReserved            string `json:"wireguard_reserved,omitempty"`
	WireGuardMTU                 *int           `json:"wireguard_mtu,omitempty"`
	WireGuardPersistentKeepalive *int           `json:"wireguard_persistent_keepalive,omitempty"`
	WireGuardDNS                 string         `json:"wireguard_dns,omitempty"`
	WireGuardAmneziaOption       map[string]any `json:"wireguard_amnezia_option,omitempty"`
	WireGuardRemoteDNSResolve    *bool          `json:"wireguard_remote_dns_resolve,omitempty"`

	MasquePrivateKey       string `json:"masque_private_key,omitempty"`
	MasquePublicKey        string `json:"masque_public_key,omitempty"`
	MasqueIPv4             string `json:"masque_ipv4,omitempty"`
	MasqueIPv6             string `json:"masque_ipv6,omitempty"`
	MasqueURI              string `json:"masque_uri,omitempty"`
	MasqueNetwork          string `json:"masque_network,omitempty"`
	MasqueIPStackMode      string `json:"masque_ip_stack_mode,omitempty"`
	MasqueHandshakeTimeout *int   `json:"masque_handshake_timeout,omitempty"`
	MasqueMTU              *int   `json:"masque_mtu,omitempty"`
	MasqueRemoteDNSResolve *bool  `json:"masque_remote_dns_resolve,omitempty"`
	MasqueDNS              string `json:"masque_dns,omitempty"`

	OpenVPNProto            string   `json:"openvpn_proto,omitempty"`
	OpenVPNDev              string   `json:"openvpn_dev,omitempty"`
	OpenVPNDataCiphers      []string `json:"openvpn_data_ciphers,omitempty"`
	OpenVPNAuth             string   `json:"openvpn_auth,omitempty"`
	OpenVPNCA               string   `json:"openvpn_ca,omitempty"`
	OpenVPNCert             string   `json:"openvpn_cert,omitempty"`
	OpenVPNKey              string   `json:"openvpn_key,omitempty"`
	OpenVPNTLSAuth          string   `json:"openvpn_tls_auth,omitempty"`
	OpenVPNTLSCrypt         string   `json:"openvpn_tls_crypt,omitempty"`
	OpenVPNTLSCryptV2       string   `json:"openvpn_tls_crypt_v2,omitempty"`
	OpenVPNKeyDirection     string   `json:"openvpn_key_direction,omitempty"`
	OpenVPNCompLZO          string   `json:"openvpn_comp_lzo,omitempty"`
	OpenVPNPing             *int     `json:"openvpn_ping,omitempty"`
	OpenVPNPingRestart      *int     `json:"openvpn_ping_restart,omitempty"`
	OpenVPNHandshakeTimeout *int     `json:"openvpn_handshake_timeout,omitempty"`
	OpenVPNRemoteDNSResolve *bool    `json:"openvpn_remote_dns_resolve,omitempty"`
	OpenVPNDNS              string   `json:"openvpn_dns,omitempty"`
	OpenVPNDialerProxy      string   `json:"openvpn_dialer_proxy,omitempty"`

	RawURI string `json:"raw_uri,omitempty"`

	IsSubscriptionMetadata *bool  `json:"is_subscription_metadata,omitempty"`
	CountryOverride        string `json:"country_override,omitempty"`
	EffectiveRegion        string `json:"effective_region,omitempty"`
}

// UsesReality reports whether the node negotiates REALITY rather than plain TLS.
func (n *ProxyNode) UsesReality() bool {
	return n.RealityPublicKey != ""
}

// UsesVLESSEncryption reports whether the node carries Xray's VLESS encryption
// layer, which only mihomo can express among the generated formats.
func (n *ProxyNode) UsesVLESSEncryption() bool {
	return n.Kind == KindVLESS && n.VLESSEncryption != ""
}

// UsesVLESSMLKEMEncryption reports whether the node uses Xray's ML-KEM
// VLESS encryption (`mlkem768x25519plus.…`), which only servers that also
// accept X25519MLKEM768 in REALITY can run.
func (n *ProxyNode) UsesVLESSMLKEMEncryption() bool {
	return n.Kind == KindVLESS && strings.HasPrefix(strings.ToLower(n.VLESSEncryption), "mlkem768x25519plus.")
}

// ExportablePath returns the transport path with a leading slash, matching what
// every client accepts. Empty input stays empty.
func (n *ProxyNode) ExportablePath() string {
	if n.Path == "" {
		return ""
	}
	if n.Path[0] == '/' {
		return n.Path
	}
	return "/" + n.Path
}

// IsLocal reports whether the node was added manually rather than parsed from a
// subscription source.
func (n *ProxyNode) IsLocal() bool {
	return n.SourceID == ""
}

// SupportsUDP reports whether the node's protocol can carry UDP traffic.
func (n *ProxyNode) SupportsUDP() bool {
	switch n.Kind {
	case KindHTTP, KindUnknown:
		return false
	case KindSnell:
		v := 4
		if n.Version != nil {
			v = *n.Version
		}
		return v >= 3
	default:
		return true
	}
}
