'use strict';
import * as fs from 'fs';
import { connect } from 'ubus';
import { cursor } from 'uci';
import { collect_router_ips } from './wan.uc';
import { canon_ip, format_display_ip } from './iputil.uc';

const bus = connect();
const cfg = cursor();

function call(obj, method, args) {
	try {
		return bus.call(obj, method, args ?? {}) ?? {};
	} catch (e) {
		return {};
	}
}

function command(cmd) {
	let p = fs.popen(cmd, 'r');
	if (p == null)
		return '';
	let out = '';
	while (true) {
		let chunk = p.read(65536);
		if (chunk == null) {
			if (fs.error() == 'Interrupted system call')
				continue;
			break;
		}
		if (!length(chunk))
			break;
		out += chunk;
		if (length(out) > 2097152)
			break;
	}
	p.close();
	return out;
}

function num(path) {
	let v = fs.readfile(path);
	return v == null ? null : +trim(v);
}

// Parse optional JSON filter params from rpcd stdin
let req = {};
try {
	if (fs.stdin && !fs.stdin.isatty()) {
		let raw = fs.stdin.read(4096);
		if (raw && length(trim(raw)))
			req = json(raw) ?? {};
	}
} catch (e) {}

let filter_ip = type(req.ip) == 'string' ? trim(req.ip) : '';
let filter_proto = type(req.proto) == 'string' ? lc(trim(req.proto)) : '';
let filter_state = type(req.state) == 'string' ? lc(trim(req.state)) : '';
let filter_q = type(req.q) == 'string' ? lc(trim(req.q)) : '';
let limit = +(req.limit ?? 200);
if (limit != limit || limit < 10)
	limit = 200;
if (limit > 500)
	limit = 500;

// Load custom device names/icons from /etc/config/maofan
let custom_by_mac = {};
cfg.foreach('maofan', 'device', (s) => {
	if (type(s.mac) == 'string') {
		custom_by_mac[lc(s.mac)] = {
			name: (type(s.name) == 'string' && length(trim(s.name))) ? trim(s.name) : null,
			icon: (type(s.icon) == 'string' && length(trim(s.icon))) ? trim(s.icon) : null
		};
	}
});

// Build canonical IP -> device metadata map from host hints, DHCP leases, and neighbor table
let ip_map = {};
let hints = call('luci-rpc', 'getHostHints');
for (let mac, v in hints) {
	let lmac = lc(mac);
	let cust = custom_by_mac[lmac];
	let label = cust?.name ?? v?.name ?? lmac;
	let ic = cust?.icon ?? null;
	for (let ip in (v?.ipaddrs ?? [])) {
		let k = canon_ip(ip);
		if (length(k)) ip_map[k] = { ip: format_display_ip(ip), mac: lmac, name: label, icon: ic };
	}
	for (let ip6 in (v?.ip6addrs ?? [])) {
		let k = canon_ip(ip6);
		if (length(k)) ip_map[k] = { ip: format_display_ip(ip6), mac: lmac, name: label, icon: ic };
	}
}

let leases = call('luci-rpc', 'getDHCPLeases');
for (let lease in (leases?.dhcp_leases ?? [])) {
	if (!lease?.ipaddr || !lease?.macaddr)
		continue;
	let lmac = lc(lease.macaddr);
	let cust = custom_by_mac[lmac];
	let k = canon_ip(lease.ipaddr);
	if (length(k) && !ip_map[k]) {
		ip_map[k] = {
			ip: lease.ipaddr,
			mac: lmac,
			name: cust?.name ?? lease.hostname ?? lmac,
			icon: cust?.icon ?? null
		};
	}
}

let dump = call('network.interface', 'dump', {});
let dump_list = type(dump.interface) == 'array' ? dump.interface : [];
let lan = null;
for (let item in dump_list) {
	if (item?.interface == 'lan') {
		lan = item;
		break;
	}
}
if (!lan)
	lan = call('network.interface.lan', 'status');

let raw_router_ips = collect_router_ips(dump_list);
let router_ips = {};
for (let rip in keys(raw_router_ips))
	router_ips[canon_ip(rip)] = true;
for (let a in (lan['ipv4-address'] ?? []))
	if (a?.address) router_ips[canon_ip(a.address)] = true;
for (let a in (lan['ipv6-address'] ?? []))
	if (a?.address) router_ips[canon_ip(a.address)] = true;
for (let p in (lan['ipv6-prefix-assignment'] ?? []))
	if (p?.['local-address']?.address) router_ips[canon_ip(p['local-address'].address)] = true;
router_ips[canon_ip('127.0.0.1')] = true;
router_ips[canon_ip('::1')] = true;

for (let line in split(command('ip neigh show 2>/dev/null'), '\n')) {
	let m = match(line, /^([0-9a-fA-F:.]+) dev ([A-Za-z0-9_.:-]+).*lladdr ([0-9a-fA-F:]{17}) /);
	if (!m || m[2] != lan.l3_device)
		continue;
	let ip = m[1], lmac = lc(m[3]);
	let k = canon_ip(ip);
	if (length(k) && !ip_map[k]) {
		let cust = custom_by_mac[lmac];
		let hint_name = hints[lmac]?.name ?? hints[uc(lmac)]?.name ?? null;
		ip_map[k] = { ip: format_display_ip(ip), mac: lmac, name: cust?.name ?? hint_name ?? lmac, icon: cust?.icon ?? null };
	}
}

let filter_ip_canon = length(filter_ip) && filter_ip != '__router__' ? canon_ip(filter_ip) : '';
let filter_mac = length(filter_ip_canon)
	? (ip_map[filter_ip_canon]?.mac ?? (match(filter_ip, /^[0-9a-fA-F:]{17}$/) ? lc(filter_ip) : null))
	: null;

const SERVICE_PORTS = {
	'21': 'FTP', '22': 'SSH', '23': 'Telnet', '25': 'SMTP', '53': 'DNS',
	'80': 'HTTP', '110': 'POP3', '123': 'NTP', '143': 'IMAP', '443': 'HTTPS',
	'445': 'SMB', '465': 'SMTPS', '587': 'SMTP', '853': 'DoT', '993': 'IMAPS',
	'1194': 'OpenVPN', '1883': 'MQTT', '3306': 'MySQL', '3389': 'RDP',
	'3478': 'STUN', '5222': 'XMPP', '5228': 'FCM', '5353': 'mDNS',
	'5432': 'PGSQL', '6379': 'Redis', '7890': 'Proxy', '7891': 'Proxy',
	'8080': 'HTTP', '8443': 'HTTPS', '9090': 'Admin', '51820': 'WireGuard'
};

function guess_service(proto, dport) {
	if (proto == 'udp' && dport == 443)
		return 'QUIC';
	return SERVICE_PORTS['' + dport] ?? null;
}

function state_group(proto, raw_state, assured) {
	if (proto == 'tcp') {
		if (raw_state == 'ESTABLISHED')
			return 'established';
		if (raw_state == 'TIME_WAIT' || raw_state == 'CLOSE_WAIT' || raw_state == 'FIN_WAIT' || raw_state == 'LAST_ACK' || raw_state == 'CLOSE')
			return 'closing';
		return 'other';
	}
	if (proto == 'udp')
		return assured ? 'established' : 'other';
	return 'other';
}

let raw_ct = fs.readfile('/proc/net/nf_conntrack') ?? '';
let summary = {
	total: 0,
	max: num('/proc/sys/net/netfilter/nf_conntrack_max') ?? 0,
	tcp: 0,
	tcp_established: 0,
	tcp_closing: 0,
	udp: 0,
	udp_assured: 0,
	other: 0
};

let by_device = {};
let entries = [];

for (let line in split(raw_ct, '\n')) {
	if (!length(line))
		continue;
	let tokens = split(trim(line), /\s+/);
	if (length(tokens) < 6)
		continue;

	let proto = lc(tokens[2]);
	let timeout = +tokens[4] || 0;
	let raw_state = '';
	let idx = 5;
	if (proto == 'tcp' && idx < length(tokens) && index(tokens[idx], '=') < 0) {
		raw_state = tokens[idx];
		idx++;
	}

	let src_ip = null, dst_ip = null, src_port = null, dst_port = null;
	let total_bytes = 0, total_pkts = 0, assured = false;

	for (let i = idx; i < length(tokens); i++) {
		let tok = tokens[i];
		if (tok == '[ASSURED]') {
			assured = true;
			continue;
		}
		let eq = index(tok, '=');
		if (eq <= 0)
			continue;
		let k = substr(tok, 0, eq);
		let v = substr(tok, eq + 1);
		if (k == 'src' && src_ip == null)
			src_ip = v;
		else if (k == 'dst' && dst_ip == null)
			dst_ip = v;
		else if (k == 'sport' && src_port == null)
			src_port = +v;
		else if (k == 'dport' && dst_port == null)
			dst_port = +v;
		else if (k == 'bytes')
			total_bytes += (+v || 0);
		else if (k == 'packets')
			total_pkts += (+v || 0);
	}

	if (!src_ip || !dst_ip)
		continue;

	summary.total++;
	let grp = state_group(proto, raw_state, assured);
	if (proto == 'tcp') {
		summary.tcp++;
		if (grp == 'established') summary.tcp_established++;
		else if (grp == 'closing') summary.tcp_closing++;
	} else if (proto == 'udp') {
		summary.udp++;
		if (assured) summary.udp_assured++;
	} else {
		summary.other++;
	}

	// Determine owning local device (prefer known LAN client, then router itself, else src_ip)
	let src_canon = canon_ip(src_ip);
	let dst_canon = canon_ip(dst_ip);
	let src_disp = format_display_ip(src_ip);
	let dst_disp = format_display_ip(dst_ip);
	let owner_ip = src_disp;
	let dev = ip_map[src_canon];
	if (!dev && ip_map[dst_canon]) {
		owner_ip = dst_disp;
		dev = ip_map[dst_canon];
	}
	let is_router = !dev && (router_ips[src_canon] || router_ips[dst_canon]);
	let dev_key = is_router ? '__router__' : (dev ? dev.mac : owner_ip);
	let dev_name = is_router ? '路由器自身' : (dev ? dev.name : owner_ip);
	let dev_icon = is_router ? 'router' : (dev ? dev.icon : null);
	let dev_mac = dev ? dev.mac : null;

	let agg = by_device[dev_key];
	if (!agg) {
		agg = {
			key: dev_key,
			ip: is_router ? (lan['ipv4-address']?.[0]?.address ?? src_disp) : (dev?.ip ?? owner_ip),
			mac: dev_mac,
			name: dev_name,
			icon: dev_icon,
			is_router: is_router,
			count: 0,
			tcp: 0,
			udp: 0
		};
		by_device[dev_key] = agg;
	}
	agg.count++;
	if (proto == 'tcp') agg.tcp++;
	else if (proto == 'udp') agg.udp++;

	// Apply filters for detailed rows
	if (length(filter_ip)) {
		if (filter_ip == '__router__') {
			if (!is_router) continue;
		} else if (
			src_canon != filter_ip_canon &&
			dst_canon != filter_ip_canon &&
			(!filter_mac || dev_mac != filter_mac)
		) {
			continue;
		}
	}
	if (length(filter_proto) && filter_proto != 'all' && proto != filter_proto)
		continue;
	if (length(filter_state) && filter_state != 'all' && grp != filter_state)
		continue;

	let svc = dst_port != null ? guess_service(proto, dst_port) : null;
	if (length(filter_q)) {
		let hay = lc(
			dev_name + ' ' + src_disp + ':' + (src_port ?? '') + ' ' +
			dst_disp + ':' + (dst_port ?? '') + ' ' + proto + ' ' +
			(svc ?? '') + ' ' + (dev_mac ?? '')
		);
		if (index(hay, filter_q) < 0)
			continue;
	}

	push(entries, {
		proto,
		state: raw_state || (assured ? 'ASSURED' : 'ACTIVE'),
		state_group: grp,
		src_ip: src_disp,
		src_port,
		dst_ip: dst_disp,
		dst_port,
		service: svc,
		device_name: dev_name,
		device_mac: dev_mac,
		device_icon: dev_icon,
		is_router: is_router,
		timeout,
		bytes: total_bytes,
		packets: total_pkts
	});
}

let devices_ranked = values(by_device);
sort(devices_ranked, (a, b) => b.count - a.count);

sort(entries, (a, b) => {
	let sa = a.state_group == 'established' ? 2 : (a.state_group == 'closing' ? 0 : 1);
	let sb = b.state_group == 'established' ? 2 : (b.state_group == 'closing' ? 0 : 1);
	if (sb != sa) return sb - sa;
	if (b.bytes != a.bytes) return b.bytes - a.bytes;
	return b.timeout - a.timeout;
});

let matched = length(entries);
if (matched > limit)
	entries = slice(entries, 0, limit);

print({
	time: time(),
	summary,
	devices: slice(devices_ranked, 0, 24),
	matched,
	limit,
	entries
}, '\n');
