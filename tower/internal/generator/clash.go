package generator

import (
	"math"
	"net/url"
	"sort"
	"strconv"
	"strings"

	"github.com/kenzok8/tower/internal/model"
)

const (
	selectGroupName = "节点选择"
	autoGroupName   = "自动选择"
	directGroupName = "DIRECT"
	rejectGroupName = "REJECT"
)

// generateClash renders a Clash/mihomo YAML configuration. Phase 1 emits a
// minimal-but-valid structure: nodes + a select group + a url-test group.
func generateClash(opts Options) string {
	var b strings.Builder
	ipv6 := true
	dnsServers := []string{"https://223.5.5.5/dns-query", "https://doh.pub/dns-query"}
	fallbackServers := []string{"https://1.1.1.1/dns-query", "https://dns.google/dns-query"}
	if opts.Scheme != nil && opts.Scheme.NetworkSettings != nil {
		if opts.Scheme.NetworkSettings.IPv6Enabled != nil {
			ipv6 = *opts.Scheme.NetworkSettings.IPv6Enabled
		}
		if len(opts.Scheme.NetworkSettings.DNSServers) > 0 {
			dnsServers = opts.Scheme.NetworkSettings.DNSServers
		}
		if len(opts.Scheme.NetworkSettings.FallbackDNSServers) > 0 {
			fallbackServers = opts.Scheme.NetworkSettings.FallbackDNSServers
		}
	}
	b.WriteString(header(opts.Target))
	b.WriteString("mixed-port: 7890\n")
	b.WriteString("allow-lan: false\n")
	b.WriteString("mode: rule\n")
	b.WriteString("log-level: warning\n")
	b.WriteString("ipv6: " + strconv.FormatBool(ipv6) + "\n\n")
	b.WriteString("dns:\n")
	b.WriteString("  enable: true\n")
	b.WriteString("  enhanced-mode: fake-ip\n")
	b.WriteString("  fake-ip-range: 198.18.0.1/16\n")
	b.WriteString("  fake-ip-filter:\n")
	for _, domain := range fakeIPFilter() {
		b.WriteString("    - " + yaml(domain) + "\n")
	}
	b.WriteString("  default-nameserver:\n")
	b.WriteString("    - 223.5.5.5\n")
	b.WriteString("    - 119.29.29.29\n")
	if dnsGroup := clashStrictDNSGroup(opts); dnsGroup != "" {
		// Strict mode: lookups go through the proxy with a Chinese client
		// subnet, so an unlisted foreign name never reaches a domestic
		// resolver and an unlisted Chinese one still gets a Chinese answer.
		// The old `fallback` + `fallback-filter` pair, which asked 1.1.1.1
		// and Google directly for every lookup, is gone.
		b.WriteString("  proxy-server-nameserver:\n")
		for _, server := range dnsServers {
			b.WriteString("    - " + yaml(server) + "\n")
		}
		b.WriteString("  nameserver:\n")
		for _, server := range clashProxiedResolvers(dnsGroup) {
			b.WriteString("    - " + yaml(server) + "\n")
		}
		b.WriteString("  direct-nameserver:\n")
		for _, server := range dnsServers {
			b.WriteString("    - " + yaml(server) + "\n")
		}
	} else {
		b.WriteString("  nameserver:\n")
		for _, server := range dnsServers {
			b.WriteString("    - " + yaml(server) + "\n")
		}
		b.WriteString("  fallback:\n")
		for _, server := range fallbackServers {
			b.WriteString("    - " + yaml(server) + "\n")
		}
		b.WriteString("  fallback-filter:\n")
		b.WriteString("    geoip: true\n")
		b.WriteString("    geoip-code: CN\n")
	}
	b.WriteString("\n")

	names := uniquedNames(opts.Nodes)
	proxySet, groupMembers := clashDialerTargets(opts.Scheme, names)
	b.WriteString("proxies:\n")
	for i, n := range opts.Nodes {
		allowDialer := clashDialerProxyAllowed(n.OpenVPNDialerProxy, names[i], proxySet, groupMembers)
		b.WriteString(clashNodeWithDialer(n, opts.Target, allowDialer))
		b.WriteString("\n")
	}

	b.WriteString("\nproxy-groups:\n")
	if opts.Scheme != nil {
		b.WriteString(clashSchemeGroups(opts.Scheme, names))
	} else {
		b.WriteString(clashSelectGroup(selectGroupName, append(append([]string{}, names...), directGroupName)))
		b.WriteString(clashURLTestGroup(autoGroupName, names))
	}
	if len(opts.plannedProviders) > 0 {
		b.WriteString("\nrule-providers:\n")
		for _, p := range opts.plannedProviders {
			format := p.resource.Format
			if format == "" {
				format = "text"
			}
			behavior := p.resource.Behavior
			if behavior == "" {
				behavior = "classical"
			}
			interval := p.resource.Interval
			if interval <= 0 {
				interval = 86400
			}
			ext := "yaml"
			if format == "mrs" {
				ext = "mrs"
			}
			b.WriteString("  " + yaml(p.id) + ":\n")
			b.WriteString("    type: http\n")
			b.WriteString("    behavior: " + behavior + "\n")
			b.WriteString("    format: " + format + "\n")
			b.WriteString("    path: ./rules/" + p.id + "." + ext + "\n")
			b.WriteString("    url: " + yaml(p.resource.URL) + "\n")
			b.WriteString("    interval: " + strconv.Itoa(interval) + "\n")
		}
	}

	b.WriteString("\nrules:\n")
	if opts.Scheme != nil {
		for _, r := range opts.plannedRules {
			if line := renderRule(r, opts.Target); line != "" {
				b.WriteString("  - " + line + "\n")
			}
		}
	} else {
		b.WriteString("  - MATCH," + selectGroupName + "\n")
	}
	return b.String()
}

// clashStrictDNSGroup returns the proxy group strict-DNS nameservers resolve
// through, or "" when this target does not take mihomo's `#<proxy>&ecs=`
// nameserver suffix or no group qualifies. Only the Clash app gets the strict
// variant: its mihomo 1.19.33-derived core documents `ecs-override`. A group
// qualifies when it holds nodes only, so the DNS path never lands on DIRECT,
// and its name carries neither `#` nor `&`. Without a scheme the url-test
// group qualifies; with a scheme and no qualifying group the export falls
// back to the standard DNS block instead of inventing a group.
func clashStrictDNSGroup(opts Options) string {
	if opts.Target != model.ClientClashApple || len(opts.Nodes) == 0 {
		return ""
	}
	if opts.Scheme == nil {
		return autoGroupName
	}
	names := uniquedNames(opts.Nodes)
	for _, g := range opts.Scheme.Groups {
		if strings.ContainsAny(g.Name, "#&") {
			continue
		}
		nodesOnly := true
		for _, m := range g.Members {
			if m.Type != model.MemberNodePattern {
				nodesOnly = false
				break
			}
		}
		if !nodesOnly || len(resolveGroupMembers(g, names)) == 0 {
			continue
		}
		return g.Name
	}
	return ""
}

// clashProxiedResolvers returns the resolvers strict-DNS nameservers use:
// the tower-default remote resolvers that honour EDNS Client Subnet, each
// suffixed to resolve through the DNS group with a Chinese client subnet.
func clashProxiedResolvers(group string) []string {
	var out []string
	for _, server := range clashRemoteDNSServers {
		if !dnsSupportsClientSubnet(server) {
			continue
		}
		separator := "#"
		if strings.Contains(server, "#") {
			separator = "&"
		}
		out = append(out, server+separator+group+"&ecs="+chinaClientSubnet+"&ecs-override=true")
	}
	return out
}

const chinaClientSubnet = "114.114.114.0/24"

// clashRemoteDNSServers mirrors upstream's tower-default remote resolvers.
// Google first: it honours EDNS Client Subnet, which lets Tower ask for a
// Chinese answer through the proxy. Cloudflare ignores ECS.
var clashRemoteDNSServers = []string{
	"https://8.8.8.8/dns-query",
	"https://1.1.1.1/dns-query",
}

// dnsSupportsClientSubnet reports whether a resolver answers with the client
// subnet it is given.
func dnsSupportsClientSubnet(value string) bool {
	u, err := url.Parse(value)
	if err != nil {
		return false
	}
	switch strings.ToLower(u.Hostname()) {
	case "dns.google", "8.8.8.8", "8.8.4.4", "dns11.quad9.net", "9.9.9.11", "149.112.112.11":
		return true
	default:
		return false
	}
}

// clashSchemeGroups renders a rule scheme's strategy groups as Clash YAML.
func clashSchemeGroups(scheme *model.RuleScheme, nodeNames []string) string {
	var b strings.Builder
	for _, g := range scheme.Groups {
		b.WriteString("  - name: " + yaml(g.Name) + "\n")
		if g.IconURL != "" {
			b.WriteString("    icon: " + yaml(g.IconURL) + "\n")
		}
		b.WriteString("    type: " + string(g.Kind) + "\n")
		if g.URL != "" {
			b.WriteString("    url: " + yaml(g.URL) + "\n")
		}
		if g.Interval > 0 {
			b.WriteString("    interval: " + strconv.Itoa(g.Interval) + "\n")
		}
		if g.Tolerance > 0 {
			b.WriteString("    tolerance: " + strconv.Itoa(g.Tolerance) + "\n")
		}
		b.WriteString("    proxies:\n")
		members := resolveGroupMembers(g, nodeNames)
		for _, m := range members {
			b.WriteString("      - " + yaml(m) + "\n")
		}
	}
	return b.String()
}

// clashSchemeRules renders a rule scheme's routing rules as Clash YAML.
// clashNode serializes one proxy node to a Clash YAML list item.
func clashNode(node model.ProxyNode, target model.ClientTarget) string {
	return clashNodeWithDialer(node, target, false)
}

func clashNodeWithDialer(node model.ProxyNode, target model.ClientTarget, allowDialerProxy bool) string {
	var values []string
	values = append(values,
		"  - name: "+yaml(displayName(node)),
		"    type: "+string(node.Kind),
		"    server: "+yaml(node.Server),
		"    port: "+strconv.Itoa(node.Port),
	)

	switch node.Kind {
	case model.KindShadowsocks:
		values = append(values,
			"    cipher: "+yaml(firstNonEmpty(node.Cipher, "aes-256-gcm")),
			"    password: "+yaml(node.Password),
			"    udp: "+strconv.FormatBool(node.UDPRelayEnabled == nil || *node.UDPRelayEnabled),
		)
		if node.ShadowTLS != nil {
			values = append(values, "    plugin: shadow-tls")
			if node.Fingerprint != "" {
				values = append(values, "    client-fingerprint: "+yaml(node.Fingerprint))
			}
			values = append(values, "    plugin-opts:",
				"      host: "+yaml(node.ShadowTLS.Host),
				"      password: "+yaml(node.ShadowTLS.Password),
				"      version: "+strconv.Itoa(node.ShadowTLS.Version))
			if node.ShadowTLS.SkipCertificateVerification {
				values = append(values, "      skip-cert-verify: true")
			}
		} else if node.Plugin == "v2ray-plugin" {
			values = append(values, "    plugin: v2ray-plugin", "    plugin-opts:", "      mode: websocket")
			if node.PluginMux != nil {
				values = append(values, "      mux: "+strconv.FormatBool(*node.PluginMux))
			}
			if node.TLS {
				values = append(values, "      tls: true")
			}
			if node.HostHeader != "" {
				values = append(values, "      host: "+yaml(node.HostHeader))
			}
			if p := node.ExportablePath(); p != "" {
				values = append(values, "      path: "+yaml(p))
			}
		} else if mode := simpleObfsMode(node); mode != "" {
			values = append(values, "    plugin: obfs", "    plugin-opts:", "      mode: "+yaml(mode))
			if node.ObfsParam != "" {
				values = append(values, "      host: "+yaml(node.ObfsParam))
			}
		}
		if (target == model.ClientShadowrocket || target == model.ClientKaring) &&
			node.TLS && node.Plugin == "" && simpleObfsMode(node) == "" {
			appendClashTransport(node, target, &values)
			appendClashALPN(node, &values)
		}
	case model.KindShadowsocksR:
		values = append(values,
			"    cipher: "+yaml(firstNonEmpty(node.Cipher, "aes-256-cfb")),
			"    password: "+yaml(node.Password),
			"    protocol: "+yaml(firstNonEmpty(node.ProtocolName, "origin")),
			"    obfs: "+yaml(firstNonEmpty(node.Obfs, "plain")),
		)
		if node.ProtocolParam != "" {
			values = append(values, "    protocol-param: "+yaml(node.ProtocolParam))
		}
		if node.ObfsParam != "" {
			values = append(values, "    obfs-param: "+yaml(node.ObfsParam))
		}
	case model.KindVMess:
		values = append(values,
			"    uuid: "+yaml(exportableUUID(node.UUID)),
			"    alterId: "+strconv.Itoa(ptrInt(node.AlterID, 0)),
			"    cipher: "+yaml(firstNonEmpty(node.Cipher, "auto")),
			"    udp: true",
		)
		appendClashTransport(node, target, &values)
	case model.KindVLESS:
		values = append(values,
			"    uuid: "+yaml(exportableUUID(node.UUID)),
			"    udp: true",
		)
		appendClashVLESSEncryption(node, target, &values)
		appendClashTransport(node, target, &values)
	case model.KindTrojan:
		values = append(values,
			"    password: "+yaml(node.Password),
			"    udp: true",
		)
		appendClashTransport(node, target, &values)
	case model.KindHysteria2:
		values = append(values,
			"    password: "+yaml(node.Password),
			"    skip-cert-verify: "+strconv.FormatBool(node.SkipCertificateVerification),
			"    udp: true",
		)
		if node.SNI != "" {
			values = append(values, "    sni: "+yaml(node.SNI))
		}
		if node.PortHopping != "" {
			values = append(values, "    ports: "+yaml(node.PortHopping))
		}
		appendClashALPN(node, &values)
		if node.CertificateFingerprint != "" {
			values = append(values, "    fingerprint: "+yaml(node.CertificateFingerprint))
		}
		if t, p := hysteria2Obfs(node); t != "" {
			values = append(values, "    obfs: "+yaml(t), "    obfs-password: "+yaml(p))
		}
	case model.KindHysteria:
		values = append(values,
			"    auth-str: "+yaml(node.Password),
			"    up: "+strconv.Itoa(ptrInt(node.UpMbps, 50)),
			"    down: "+strconv.Itoa(ptrInt(node.DownMbps, 100)),
			"    skip-cert-verify: "+strconv.FormatBool(node.SkipCertificateVerification),
		)
		if node.SNI != "" {
			values = append(values, "    sni: "+yaml(node.SNI))
		}
		appendClashCertificateFingerprint(node, &values)
		if node.Obfs != "" && !strings.EqualFold(node.Obfs, "none") {
			values = append(values, "    obfs: "+yaml(node.Obfs))
		}
		if node.ProtocolName != "" {
			values = append(values, "    protocol: "+yaml(node.ProtocolName))
		}
		appendClashALPN(node, &values)
	case model.KindTUIC:
		values = append(values,
			"    uuid: "+yaml(exportableUUID(node.UUID)),
			"    password: "+yaml(node.Password),
			"    skip-cert-verify: "+strconv.FormatBool(node.SkipCertificateVerification),
			"    udp: true",
		)
		if node.SNI != "" {
			values = append(values, "    sni: "+yaml(node.SNI))
		}
		if node.CongestionControl != "" {
			values = append(values, "    congestion-controller: "+yaml(node.CongestionControl))
		}
		if node.UDPRelayMode != "" {
			values = append(values, "    udp-relay-mode: "+yaml(node.UDPRelayMode))
		}
		if node.PortHopping != "" {
			values = append(values, "    ports: "+yaml(node.PortHopping))
		}
		appendClashALPN(node, &values)
		appendClashCertificateFingerprint(node, &values)
		appendClashClientFingerprint(node, &values)
	case model.KindWireGuard:
		values = append(values,
			"    private-key: "+yaml(node.WireGuardPrivateKey),
			"    public-key: "+yaml(node.WireGuardPublicKey),
		)
		if node.WireGuardIPv4 != "" {
			values = append(values, "    ip: "+yaml(node.WireGuardIPv4))
		}
		if node.WireGuardIPv6 != "" {
			values = append(values, "    ipv6: "+yaml(node.WireGuardIPv6))
		}
		values = append(values, "    allowed-ips: "+yamlList(csv(node.WireGuardAllowedIPs)))
		if node.WireGuardPreSharedKey != "" {
			values = append(values, "    pre-shared-key: "+yaml(node.WireGuardPreSharedKey))
		}
		if bytes := wireGuardReservedBytes(node); len(bytes) > 0 {
			values = append(values, "    reserved: ["+intsToString(bytes)+"]")
		}
		if node.WireGuardPersistentKeepalive != nil {
			values = append(values, "    persistent-keepalive: "+strconv.Itoa(*node.WireGuardPersistentKeepalive))
		}
		if node.WireGuardMTU != nil {
			values = append(values, "    mtu: "+strconv.Itoa(*node.WireGuardMTU))
		}
		if dns := csv(node.WireGuardDNS); len(dns) > 0 {
			values = append(values, "    dns: "+yamlList(dns))
		}
		if mihomoFamily(target) {
			if len(node.WireGuardAmneziaOption) > 0 {
				appendClashAmneziaWG(&values, node.WireGuardAmneziaOption)
			}
			if node.WireGuardRemoteDNSResolve != nil {
				values = append(values, "    remote-dns-resolve: "+strconv.FormatBool(*node.WireGuardRemoteDNSResolve))
			}
		}
		values = append(values, "    udp: true")
	case model.KindMASQUE:
		if node.MasqueNetwork != "" && node.MasqueNetwork != "quic" {
			values = append(values, "    network: "+yaml(node.MasqueNetwork))
		}
		if node.MasqueURI != "" {
			values = append(values, "    uri: "+yaml(node.MasqueURI))
		}
		if node.SNI != "" {
			values = append(values, "    sni: "+yaml(node.SNI))
		}
		values = append(values,
			"    private-key: "+yaml(node.MasquePrivateKey),
			"    public-key: "+yaml(node.MasquePublicKey),
		)
		if node.MasqueIPv4 != "" {
			values = append(values, "    ip: "+yaml(node.MasqueIPv4))
		}
		if node.MasqueIPv6 != "" {
			values = append(values, "    ipv6: "+yaml(node.MasqueIPv6))
		}
		if node.CongestionControl != "" {
			values = append(values, "    congestion-controller: "+yaml(node.CongestionControl))
		}
		if node.MasqueIPStackMode != "" {
			values = append(values, "    ip-stack:", "      mode: "+yaml(node.MasqueIPStackMode))
		}
		if node.MasqueHandshakeTimeout != nil {
			values = append(values, "    handshake-timeout: "+strconv.Itoa(*node.MasqueHandshakeTimeout))
		}
		if node.MasqueMTU != nil {
			values = append(values, "    mtu: "+strconv.Itoa(*node.MasqueMTU))
		}
		if node.SkipCertificateVerification {
			values = append(values, "    skip-cert-verify: true")
		}
		values = append(values, "    udp: "+strconv.FormatBool(node.UDPRelayEnabled == nil || *node.UDPRelayEnabled))
		if node.MasqueRemoteDNSResolve != nil {
			values = append(values, "    remote-dns-resolve: "+strconv.FormatBool(*node.MasqueRemoteDNSResolve))
		}
		if dns := csv(node.MasqueDNS); len(dns) > 0 {
			values = append(values, "    dns: "+yamlList(dns))
		}
	case model.KindOpenVPN:
		if node.OpenVPNProto != "" {
			values = append(values, "    proto: "+yaml(node.OpenVPNProto))
		}
		if node.OpenVPNDev != "" {
			values = append(values, "    dev: "+yaml(node.OpenVPNDev))
		}
		if node.Cipher != "" {
			values = append(values, "    cipher: "+yaml(node.Cipher))
		}
		if len(node.OpenVPNDataCiphers) > 0 {
			values = append(values, "    data-ciphers: "+yamlList(node.OpenVPNDataCiphers))
		}
		if node.OpenVPNAuth != "" {
			values = append(values, "    auth: "+yaml(node.OpenVPNAuth))
		}
		if node.Username != "" {
			values = append(values, "    username: "+yaml(node.Username))
		}
		if node.Password != "" {
			values = append(values, "    password: "+yaml(node.Password))
		}
		if node.OpenVPNCA != "" {
			values = append(values, "    ca: "+yamlPreserveNewlines(node.OpenVPNCA))
		}
		if node.OpenVPNCert != "" {
			values = append(values, "    cert: "+yamlPreserveNewlines(node.OpenVPNCert))
		}
		if node.OpenVPNKey != "" {
			values = append(values, "    key: "+yamlPreserveNewlines(node.OpenVPNKey))
		}
		if node.OpenVPNTLSAuth != "" {
			values = append(values, "    tls-auth: "+yamlPreserveNewlines(node.OpenVPNTLSAuth))
		}
		if node.OpenVPNTLSCrypt != "" {
			values = append(values, "    tls-crypt: "+yamlPreserveNewlines(node.OpenVPNTLSCrypt))
		}
		if node.OpenVPNTLSCryptV2 != "" {
			values = append(values, "    tls-crypt-v2: "+yamlPreserveNewlines(node.OpenVPNTLSCryptV2))
		}
		if node.OpenVPNKeyDirection != "" {
			values = append(values, "    key-direction: "+yaml(node.OpenVPNKeyDirection))
		}
		if node.OpenVPNCompLZO != "" {
			values = append(values, "    comp-lzo: "+yaml(node.OpenVPNCompLZO))
		}
		if node.OpenVPNPing != nil {
			values = append(values, "    ping: "+strconv.Itoa(*node.OpenVPNPing))
		}
		if node.OpenVPNPingRestart != nil {
			values = append(values, "    ping-restart: "+strconv.Itoa(*node.OpenVPNPingRestart))
		}
		if node.OpenVPNHandshakeTimeout != nil {
			values = append(values, "    handshake-timeout: "+strconv.Itoa(*node.OpenVPNHandshakeTimeout))
		}
		if node.SkipCertificateVerification {
			values = append(values, "    skip-cert-verify: true")
		}
		values = append(values, "    udp: "+strconv.FormatBool(node.UDPRelayEnabled == nil || *node.UDPRelayEnabled))
		if node.OpenVPNRemoteDNSResolve != nil {
			values = append(values, "    remote-dns-resolve: "+strconv.FormatBool(*node.OpenVPNRemoteDNSResolve))
		}
		if dns := csv(node.OpenVPNDNS); len(dns) > 0 {
			values = append(values, "    dns: "+yamlList(dns))
		}
		if allowDialerProxy && node.OpenVPNDialerProxy != "" {
			values = append(values, "    dialer-proxy: "+yaml(node.OpenVPNDialerProxy))
		}
	case model.KindAnyTLS:
		values = append(values,
			"    password: "+yaml(node.Password),
			"    skip-cert-verify: "+strconv.FormatBool(node.SkipCertificateVerification),
			"    udp: true",
		)
		if node.SNI != "" {
			values = append(values, "    sni: "+yaml(node.SNI))
		}
		if node.IdleSessionCheckInterval != nil {
			values = append(values, "    idle-session-check-interval: "+strconv.Itoa(*node.IdleSessionCheckInterval))
		}
		if node.IdleSessionTimeout != nil {
			values = append(values, "    idle-session-timeout: "+strconv.Itoa(*node.IdleSessionTimeout))
		}
		if node.MinIdleSession != nil {
			values = append(values, "    min-idle-session: "+strconv.Itoa(*node.MinIdleSession))
		}
		appendClashALPN(node, &values)
		appendClashCertificateFingerprint(node, &values)
		if target == model.ClientShadowrocket || target == model.ClientKaring {
			values = append(values, "    tls: true")
			appendClashReality(node, target, &values)
		}
		appendClashClientFingerprint(node, &values)
	case model.KindSnell:
		values = append(values, "    psk: "+yaml(node.Password))
		if node.Version != nil {
			values = append(values, "    version: "+strconv.Itoa(*node.Version))
		}
		if ptrInt(node.Version, 4) >= 3 {
			values = append(values, "    udp: true")
		}
		if node.Obfs != "" && !strings.EqualFold(node.Obfs, "none") {
			values = append(values, "    obfs-opts:", "      mode: "+yaml(node.Obfs))
			if node.ObfsParam != "" {
				values = append(values, "      host: "+yaml(node.ObfsParam))
			}
		}
	case model.KindSOCKS5, model.KindHTTP:
		if node.Username != "" {
			values = append(values, "    username: "+yaml(node.Username))
		}
		if node.Password != "" {
			values = append(values, "    password: "+yaml(node.Password))
		}
		values = append(values, "    tls: "+strconv.FormatBool(node.TLS))
		if node.TLS {
			if node.SNI != "" {
				values = append(values, "    sni: "+yaml(node.SNI))
			}
			values = append(values, "    skip-cert-verify: "+strconv.FormatBool(node.SkipCertificateVerification))
			appendClashALPN(node, &values)
			appendClashCertificateFingerprint(node, &values)
			if target == model.ClientShadowrocket || target == model.ClientKaring {
				appendClashReality(node, target, &values)
			}
			appendClashClientFingerprint(node, &values)
		}
	}
	return strings.Join(values, "\n")
}

// appendClashVLESSEncryption writes mihomo's top-level vless `encryption`
// option. Only mihomo-based targets parse it; Stash and Clash Apple treat it as
// an unknown key and may reject the whole proxy.
func appendClashVLESSEncryption(node model.ProxyNode, target model.ClientTarget, values *[]string) {
	if !node.UsesVLESSEncryption() || !mihomoFamily(target) {
		return
	}
	*values = append(*values, "    encryption: "+yaml(node.VLESSEncryption))
}

// mihomoFamily lists the Clash-family clients built on mihomo's option parser.
// It mirrors upstream's mihomoTargets (which includes the Clash app) plus the
// fork-only OpenClash, Nikki and Clashoo targets.
func mihomoFamily(target model.ClientTarget) bool {
	switch target {
	case model.ClientOpenClash, model.ClientNikki, model.ClientClashoo,
		model.ClientClashApple, model.ClientClashVerge, model.ClientMihomoParty, model.ClientFlClash,
		model.ClientClashMi, model.ClientClashMac, model.ClientKaring:
		return true
	}
	return false
}

// clashAcceptsSnell reports whether a Snell node can be written for the
// target. Stash caps at v3; mihomo clients cap at v5 except the Clash app,
// FlClash, Clash Party and Clashoo, whose bundled mihomo 1.19.34 reads v6
// (FlClash from 0.9.4, Clash Party from 2.0.5; the Party core is inferred
// from its prepare script and still needs a device check). Never rewrite
// the version: it must match the server. v6 has no HTTP/TLS obfs (its
// `mode` replaces it) and takes a 12–255 byte PSK; mihomo 1.19.34 `-t`
// rejects both violations, and one bad proxy fails the whole file. Karing
// embeds mihomo but documents no Snell version support, so it stays
// ungated like upstream.
func clashAcceptsSnell(target model.ClientTarget, node model.ProxyNode) bool {
	if node.Kind != model.KindSnell {
		return true
	}
	version := 4
	newest := 5
	switch target {
	case model.ClientStash:
		version = 1
		newest = 3
	case model.ClientClashApple, model.ClientFlClash, model.ClientMihomoParty,
		model.ClientClashoo:
		newest = 6
	case model.ClientClashVerge, model.ClientClashMac, model.ClientClashMi,
		model.ClientOpenClash, model.ClientNikki:
		// newest stays 5.
	default:
		return true
	}
	if node.Version != nil {
		version = *node.Version
	}
	if version < 1 || version > newest {
		return false
	}
	if version == 6 {
		if obfs := node.Obfs; obfs != "" && !strings.EqualFold(obfs, "none") {
			return false
		}
		if psk := len(node.Password); psk < 12 || psk > 255 {
			return false
		}
	}
	return true
}

// appendClashReality writes the REALITY options block. support-x25519mlkem768
// is only emitted for mihomo-based targets; other Clash-family parsers may
// reject the unknown key. Karing runs its own core and documents no such
// field. A VLESS node with Xray's mlkem768x25519plus encryption runs on an
// Xray new enough to require the key share, but share links have no field
// for it, so such nodes get it without the toggle.
func appendClashReality(node model.ProxyNode, target model.ClientTarget, values *[]string) {
	if !node.UsesReality() {
		return
	}
	*values = append(*values, "    reality-opts:", "      public-key: "+yaml(node.RealityPublicKey))
	if node.RealityShortID != "" {
		*values = append(*values, "      short-id: "+yaml(node.RealityShortID))
	}
	if (node.RealitySupportX25519MLKEM768 != nil && *node.RealitySupportX25519MLKEM768 ||
		node.UsesVLESSMLKEMEncryption()) && mihomoFamily(target) && target != model.ClientKaring {
		*values = append(*values, "      support-x25519mlkem768: true")
	}
	*values = append(*values, "    client-fingerprint: "+yaml(firstNonEmpty(node.Fingerprint, "chrome")))
}

func appendClashALPN(node model.ProxyNode, values *[]string) {
	entries := csv(node.ALPN)
	if len(entries) == 0 {
		return
	}
	*values = append(*values, "    alpn: "+yamlList(entries))
}

func appendClashClientFingerprint(node model.ProxyNode, values *[]string) {
	if node.UsesReality() || node.Fingerprint == "" {
		return
	}
	*values = append(*values, "    client-fingerprint: "+yaml(node.Fingerprint))
}

func appendClashCertificateFingerprint(node model.ProxyNode, values *[]string) {
	if node.CertificateFingerprint == "" {
		return
	}
	*values = append(*values, "    fingerprint: "+yaml(node.CertificateFingerprint))
}

// appendClashTransport writes the transport + TLS block shared by
// vmess/vless/trojan.
func appendClashTransport(node model.ProxyNode, target model.ClientTarget, values *[]string) {
	*values = append(*values,
		"    tls: "+strconv.FormatBool(node.TLS),
		"    skip-cert-verify: "+strconv.FormatBool(node.SkipCertificateVerification),
	)
	if node.SNI != "" {
		// `servername` belongs to VMess/VLESS; mihomo ignores it on Trojan
		// and falls back to the server address.
		key := "servername"
		if node.Kind == model.KindTrojan {
			key = "sni"
		}
		*values = append(*values, "    "+key+": "+yaml(node.SNI))
	}
	appendClashCertificateFingerprint(node, values)
	appendClashReality(node, target, values)
	if node.Kind == model.KindVLESS && node.Flow != "" {
		*values = append(*values, "    flow: "+yaml(node.Flow))
	}
	appendClashClientFingerprint(node, values)

	transport := node.Transport
	if transport != "" && transport != "tcp" {
		network := transport
		if network == "httpupgrade" {
			network = "ws"
		}
		*values = append(*values, "    network: "+yaml(network))
		switch transport {
		case "ws", "httpupgrade":
			*values = append(*values, "    ws-opts:", "      path: "+yaml(firstNonEmpty(node.ExportablePath(), "/")))
			if host := exportableTransportHost(node); host != "" {
				*values = append(*values, "      headers:", "        Host: "+yaml(host))
			}
			if transport == "httpupgrade" {
				*values = append(*values, "      v2ray-http-upgrade: true")
			}
		case "grpc":
			*values = append(*values, "    grpc-opts:")
			if node.Path != "" {
				service := strings.TrimPrefix(node.Path, "/")
				*values = append(*values, "      grpc-service-name: "+yaml(service))
			}
		case "http":
			*values = append(*values, "    http-opts:", "      path: ["+yaml(firstNonEmpty(node.ExportablePath(), "/"))+"]")
			if node.HostHeader != "" {
				*values = append(*values, "      headers:", "        Host: ["+yaml(node.HostHeader)+"]")
			}
		case "h2":
			*values = append(*values, "    h2-opts:", "      path: "+yaml(firstNonEmpty(node.ExportablePath(), "/")))
			if node.HostHeader != "" {
				*values = append(*values, "      host: ["+yaml(node.HostHeader)+"]")
			}
		case "xhttp":
			*values = append(*values, "    xhttp-opts:", "      path: "+yaml(firstNonEmpty(node.ExportablePath(), "/")))
			if node.HostHeader != "" {
				*values = append(*values, "      host: "+yaml(node.HostHeader))
			}
			if node.TransportMode != "" {
				*values = append(*values, "      mode: "+yaml(node.TransportMode))
			}
		}
	}
}

func clashSelectGroup(name string, nodeNames []string) string {
	var b strings.Builder
	b.WriteString("  - name: " + yaml(name) + "\n")
	b.WriteString("    type: select\n")
	b.WriteString("    proxies:\n")
	if len(nodeNames) == 0 {
		b.WriteString("      - DIRECT\n")
	} else {
		for _, n := range dedupStrings(nodeNames) {
			b.WriteString("      - " + yaml(n) + "\n")
		}
	}
	return b.String()
}

func clashURLTestGroup(name string, nodeNames []string) string {
	if len(nodeNames) == 0 {
		return clashSelectGroup(name, []string{directGroupName})
	}
	var b strings.Builder
	b.WriteString("  - name: " + yaml(name) + "\n")
	b.WriteString("    type: url-test\n")
	b.WriteString("    url: http://www.gstatic.com/generate_204\n")
	b.WriteString("    interval: 300\n")
	b.WriteString("    tolerance: 50\n")
	b.WriteString("    proxies:\n")
	for _, n := range dedupStrings(nodeNames) {
		b.WriteString("      - " + yaml(n) + "\n")
	}
	return b.String()
}

func hysteria2Obfs(node model.ProxyNode) (string, string) {
	if node.Kind != model.KindHysteria2 {
		return "", ""
	}
	t := strings.TrimSpace(node.Obfs)
	p := strings.TrimSpace(node.ObfsParam)
	if t == "" || strings.EqualFold(t, "none") || p == "" {
		return "", ""
	}
	return t, p
}

func simpleObfsMode(node model.ProxyNode) string {
	if node.Kind != model.KindShadowsocks {
		return ""
	}
	mode := strings.ToLower(strings.TrimSpace(node.Obfs))
	if mode == "http" || mode == "tls" {
		return mode
	}
	return ""
}

func wireGuardReservedBytes(node model.ProxyNode) []int {
	var out []int
	for _, s := range csv(node.WireGuardReserved) {
		n, err := strconv.Atoi(s)
		if err != nil || n < 0 || n > 255 {
			return nil
		}
		out = append(out, n)
	}
	return out
}

func ptrInt(p *int, def int) int {
	if p == nil {
		return def
	}
	return *p
}

func firstNonEmpty(vals ...string) string {
	for _, v := range vals {
		if v != "" {
			return v
		}
	}
	return ""
}

func dedupStrings(in []string) []string {
	seen := map[string]struct{}{}
	out := make([]string, 0, len(in))
	for _, s := range in {
		if _, ok := seen[s]; ok {
			continue
		}
		seen[s] = struct{}{}
		out = append(out, s)
	}
	return out
}

func intsToString(ints []int) string {
	parts := make([]string, len(ints))
	for i, n := range ints {
		parts[i] = strconv.Itoa(n)
	}
	return strings.Join(parts, ", ")
}

func appendClashAmneziaWG(values *[]string, opts map[string]any) {
	keys := make([]string, 0, len(opts))
	for k := range opts {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	lines := make([]string, 0, len(keys))
	for _, k := range keys {
		if rendered, ok := yamlScalarValue(opts[k]); ok {
			lines = append(lines, "      "+k+": "+rendered)
		}
	}
	if len(lines) == 0 {
		return
	}
	*values = append(*values, "    amnezia-wg-option:")
	*values = append(*values, lines...)
}

func yamlScalarValue(v any) (string, bool) {
	switch t := v.(type) {
	case string:
		return yaml(t), true
	case int:
		return strconv.Itoa(t), true
	case int64:
		return strconv.FormatInt(t, 10), true
	case uint64:
		return strconv.FormatUint(t, 10), true
	case float64:
		if math.IsNaN(t) || math.IsInf(t, 0) {
			return "", false
		}
		if math.Trunc(t) == t && t >= -9007199254740992 && t <= 9007199254740992 {
			return strconv.FormatInt(int64(t), 10), true
		}
		return strconv.FormatFloat(t, 'f', -1, 64), true
	case bool:
		return strconv.FormatBool(t), true
	default:
		return "", false
	}
}

func yamlPreserveNewlines(value string) string {
	escaped := strings.ReplaceAll(value, "\r\n", "\n")
	escaped = strings.ReplaceAll(escaped, "\r", "\n")
	escaped = strings.ReplaceAll(escaped, "\\", "\\\\")
	escaped = strings.ReplaceAll(escaped, "\"", "\\\"")
	escaped = strings.ReplaceAll(escaped, "\n", "\\n")
	return "\"" + escaped + "\""
}

func clashDialerTargets(scheme *model.RuleScheme, nodeNames []string) (map[string]bool, map[string]map[string]bool) {
	proxySet := make(map[string]bool, len(nodeNames))
	for _, name := range nodeNames {
		proxySet[name] = true
	}
	groupMembers := map[string]map[string]bool{}
	if scheme != nil {
		for _, g := range scheme.Groups {
			members := resolveGroupMembers(g, nodeNames)
			set := make(map[string]bool, len(members))
			for _, m := range members {
				set[m] = true
			}
			groupMembers[g.Name] = set
		}
	} else {
		all := make(map[string]bool, len(nodeNames))
		for _, name := range nodeNames {
			all[name] = true
		}
		groupMembers[selectGroupName] = all
		groupMembers[autoGroupName] = all
	}
	return proxySet, groupMembers
}

// clashDialerProxyAllowed only keeps dialer-proxy when the referenced proxy or
// group exists in the exported file and does not reference the node itself.
func clashDialerProxyAllowed(dialerProxy, selfName string, proxySet map[string]bool, groupMembers map[string]map[string]bool) bool {
	dp := strings.TrimSpace(dialerProxy)
	if dp == "" || dp == selfName {
		return false
	}
	if proxySet[dp] {
		return true
	}
	if members, ok := groupMembers[dp]; ok {
		return !members[selfName]
	}
	return false
}
