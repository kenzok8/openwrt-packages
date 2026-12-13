'use strict';
import * as fs from 'fs';
import { connect } from 'ubus';
import { cursor } from 'uci';
import { collect_router_ips } from './wan.uc';
import { canon_ip, format_display_ip } from './iputil.uc';
import {
	WELL_KNOWN_IPS,
	parse_rate_state_tsv,
	serialize_rate_state_tsv,
	compute_single_flow_rate,
	create_graph_accumulator
} from './connections-graph.uc';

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
let group_by = (req.group_by == 'ip_port' || req.group_by == 'subnet') ? req.group_by : 'ip';
let scope = (req.scope == 'all') ? 'all' : 'external';
let weight = (req.weight == 'count' || req.weight == 'bytes') ? req.weight : 'rate';
let view_mode = (req.view == 'graph' || req.view == 'list') ? req.view : 'both';
let want_graph = view_mode != 'list';
let want_list = view_mode != 'graph';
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

let canon_cache = {};
let disp_cache = {};
function fast_canon(raw) {
	if (index(raw, ':') < 0)
		return raw;
	if (length(raw) == 39 && index(raw, '::') < 0 && index(raw, '%') < 0 && index(raw, '/') < 0)
		return lc(raw);
	let c = canon_cache[raw];
	if (!c) {
		c = canon_ip(raw);
		canon_cache[raw] = c;
	}
	return c;
}
function fast_disp(raw) {
	if (index(raw, ':') < 0)
		return raw;
	let d = disp_cache[raw];
	if (!d) {
		d = format_display_ip(raw);
		disp_cache[raw] = d;
	}
	return d;
}

// Build LAN IPv4 subnet helper & canonical IP -> device metadata map (#40)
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

function ipv4_to_int(s) {
	if (type(s) != 'string')
		return null;
	let m = match(s, /^(\d+)\.(\d+)\.(\d+)\.(\d+)$/);
	if (!m)
		return null;
	let a = +m[1], b = +m[2], c = +m[3], d = +m[4];
	if (a > 255 || b > 255 || c > 255 || d > 255)
		return null;
	return ((a << 24) | (b << 16) | (c << 8) | d);
}

let lan_zone_nets = { lan: true };
cfg.foreach('firewall', 'zone', (z) => {
	let zn = lc(trim('' + (z?.name ?? '')));
	if (zn == 'lan' || match(zn, /^(lan|guest|iot)/)) {
		let nets = type(z.network) == 'array' ? z.network : split(trim('' + (z.network ?? '')), /\s+/);
		for (let n in nets)
			if (length(n)) lan_zone_nets[n] = true;
	}
});

let lan_devs = {};
let lan_subnets = [];
let router_macs = {};
for (let item in dump_list) {
	let iname = item?.interface;
	let ldev = item?.l3_device ?? item?.device;
	if (!lan_zone_nets[iname] && !(type(ldev) == 'string' && substr(ldev, 0, 3) == 'br-'))
		continue;
	if (type(ldev) == 'string' && match(ldev, /^[A-Za-z0-9_.:-]+$/)) {
		lan_devs[ldev] = true;
		let lmac = lc(trim(fs.readfile('/sys/class/net/' + ldev + '/address') ?? ''));
		if (length(lmac) == 17)
			router_macs[lmac] = true;
	}
	for (let a in (item?.['ipv4-address'] ?? [])) {
		let base = ipv4_to_int(a?.address);
		let plen = type(a?.mask) == 'int' ? a.mask : 24;
		if (base != null && plen >= 0 && plen <= 32) {
			let mask = plen == 0 ? 0 : ((-1) << (32 - plen));
			push(lan_subnets, { net: base & mask, mask: mask });
		}
	}
}
if (!length(keys(lan_devs))) {
	let fallback_dev = lan?.l3_device ?? lan?.device ?? 'br-lan';
	if (type(fallback_dev) == 'string' && match(fallback_dev, /^[A-Za-z0-9_.:-]+$/)) {
		lan_devs[fallback_dev] = true;
		let lmac = lc(trim(fs.readfile('/sys/class/net/' + fallback_dev + '/address') ?? ''));
		if (length(lmac) == 17)
			router_macs[lmac] = true;
	}
}
function is_in_lan_subnet(ip) {
	let v = ipv4_to_int(ip);
	if (v == null)
		return false;
	for (let s in lan_subnets) {
		if ((v & s.mask) == s.net)
			return true;
	}
	return false;
}

let raw_router_ips = collect_router_ips(dump_list);
let router_ips = {};
for (let rip in keys(raw_router_ips))
	router_ips[fast_canon(rip)] = true;
for (let a in (lan?.['ipv4-address'] ?? []))
	if (a?.address) router_ips[fast_canon(a.address)] = true;
for (let a in (lan?.['ipv6-address'] ?? []))
	if (a?.address) router_ips[fast_canon(a.address)] = true;
for (let p in (lan?.['ipv6-prefix-assignment'] ?? []))
	if (p?.['local-address']?.address) router_ips[fast_canon(p['local-address'].address)] = true;
router_ips[fast_canon('127.0.0.1')] = true;
router_ips[fast_canon('::1')] = true;

let ip_map = {};
let verified_client_macs = {};

// 1) DHCP leases are guaranteed LAN clients
let leases = call('luci-rpc', 'getDHCPLeases');
for (let lease in (leases?.dhcp_leases ?? [])) {
	if (!lease?.ipaddr || !lease?.macaddr)
		continue;
	let lmac = lc(lease.macaddr);
	if (router_macs[lmac])
		continue;
	verified_client_macs[lmac] = true;
	let cust = custom_by_mac[lmac];
	let k = fast_canon(lease.ipaddr);
	if (length(k) && !router_ips[k]) {
		ip_map[k] = {
			ip: lease.ipaddr,
			mac: lmac,
			name: cust?.name ?? lease.hostname ?? lmac,
			icon: cust?.icon ?? null,
			is_client: true
		};
	}
}

// 2) Active LAN neighbor table entries are verified LAN clients
let hints = call('luci-rpc', 'getHostHints');
for (let line in split(command('ip neigh show 2>/dev/null'), '\n')) {
	if (!length(line))
		continue;
	let cols = split(trim(line), ' ');
	if (length(cols) < 5)
		continue;
	let ip = cols[0];
	let dev_idx = -1, mac_idx = -1;
	for (let ci = 1; ci < length(cols) - 1; ci++) {
		if (cols[ci] == 'dev' && dev_idx < 0) dev_idx = ci + 1;
		else if (cols[ci] == 'lladdr' && mac_idx < 0) { mac_idx = ci + 1; break; }
	}
	if (dev_idx < 0 || mac_idx < 0 || !lan_devs[cols[dev_idx]])
		continue;
	let raw_mac = cols[mac_idx];
	if (length(raw_mac) != 17)
		continue;
	let lmac = lc(raw_mac);
	if (router_macs[lmac])
		continue;
	verified_client_macs[lmac] = true;
	let k = fast_canon(ip);
	if (length(k) && !router_ips[k] && !ip_map[k]) {
		let cust = custom_by_mac[lmac];
		let hint_name = hints[lmac]?.name ?? hints[uc(lmac)]?.name ?? null;
		ip_map[k] = { ip: fast_disp(ip), mac: lmac, name: cust?.name ?? hint_name ?? lmac, icon: cust?.icon ?? null, is_client: true };
	}
}

// 3) Enrich from luci-rpc host hints (only mark as client when MAC is verified on LAN or IP is in LAN subnet)
for (let mac, v in hints) {
	let lmac = lc(mac);
	if (router_macs[lmac])
		continue;
	let cust = custom_by_mac[lmac];
	let label = cust?.name ?? v?.name ?? lmac;
	let ic = cust?.icon ?? null;
	for (let ip in (v?.ipaddrs ?? [])) {
		let k = fast_canon(ip);
		if (!length(k) || router_ips[k])
			continue;
		let is_lan = verified_client_macs[lmac] || is_in_lan_subnet(ip);
		if (!ip_map[k]) {
			if (is_lan)
				ip_map[k] = { ip: fast_disp(ip), mac: lmac, name: label, icon: ic, is_client: true };
		} else if (!ip_map[k].name || ip_map[k].name == lmac) {
			ip_map[k].name = label;
		}
	}
	for (let ip6 in (v?.ip6addrs ?? [])) {
		let k = fast_canon(ip6);
		if (!length(k) || router_ips[k])
			continue;
		if (!ip_map[k] && verified_client_macs[lmac]) {
			let disp6 = (length(ip6) != 39 && index(ip6, '%') < 0) ? lc(ip6) : fast_disp(ip6);
			ip_map[k] = { ip: disp6, mac: lmac, name: label, icon: ic, is_client: true };
		}
	}
}

let filter_ip_canon = length(filter_ip) && filter_ip != '__router__' ? fast_canon(filter_ip) : '';
let filter_mac = length(filter_ip_canon)
	? (ip_map[filter_ip_canon]?.mac ?? (match(filter_ip, /^[0-9a-fA-F:]{17}$/) ? lc(filter_ip) : null))
	: null;

let hosts_map = {};
let mono = null;
const RATE_STATE_FILE = '/tmp/maofan-conn-rate-state.tsv';
let prev_state = null;
let prev_flows = null;
let prev_truncated = false;
let dt = null;
let rate_ready = false;
let save_rate_state = false;

if (want_graph) {
	try {
		let raw_hosts = fs.readfile('/etc/hosts') ?? '';
		for (let line in split(raw_hosts, '\n')) {
			let hash = index(line, '#');
			if (hash >= 0)
				line = substr(line, 0, hash);
			line = trim(line);
			if (!length(line))
				continue;
			let cols = split(line, /\s+/);
			if (length(cols) < 2)
				continue;
			let hk = canon_ip(cols[0]);
			let hname = cols[1];
			if (!length(hk) || !length(hname))
				continue;
			if (hname == 'localhost' || hname == 'ip6-localhost' || hname == 'ip6-loopback' || hname == 'ip6-allnodes' || hname == 'ip6-allrouters')
				continue;
			if (!hosts_map[hk])
				hosts_map[hk] = hname;
		}
	} catch (e) {}

	try {
		let up = fs.readfile('/proc/uptime');
		if (up) {
			let utoks = split(trim(up), /\s+/);
			if (length(utoks))
				mono = +utoks[0];
		}
	} catch (e) {}

	try {
		let raw_state = fs.readfile(RATE_STATE_FILE);
		if (raw_state && length(raw_state))
			prev_state = parse_rate_state_tsv(raw_state);
	} catch (e) {}

	dt = (prev_state && mono != null) ? (mono - prev_state.mono) : null;
	rate_ready = (dt != null && dt >= 0.4 && dt <= 15.0);
	save_rate_state = (dt == null || dt >= 0.4);
	if (rate_ready) {
		prev_flows = prev_state.flows;
		prev_truncated = !!prev_state.truncated;
	}
}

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

let summary = {
	total: 0,
	max: num('/proc/sys/net/netfilter/nf_conntrack_max') ?? 0,
	tcp: 0,
	tcp_established: 0,
	tcp_closing: 0,
	udp: 0,
	udp_assured: 0,
	other: 0,
	client_count: 0,
	remote_count: 0
};

let by_device = {};
let entries = [];
let matched = 0;
let current_flows = want_graph ? {} : null;
let flow_count = 0;
let cur_truncated = false;
let has_any_bytes = false;

let graph_acc = want_graph ? create_graph_accumulator({
	group_by,
	scope,
	weight,
	rate_ready,
	router_ips,
	ip_map,
	hosts_map,
	single_device: length(filter_ip) > 0
}) : null;

let ct_file = fs.open('/proc/net/nf_conntrack', 'r');
if (ct_file != null) {
	let line;
	while ((line = ct_file.read('line')) != null && length(line)) {
		let tline = trim(line);
		if (!length(tline))
			continue;
		let tokens = [];
		for (let p in split(tline, ' '))
			if (length(p)) push(tokens, p);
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
		let s2 = null, icmp_id = null;
		let b1 = null, b2 = null, p1 = null, p2 = null;
		let assured = false, unreplied = false, offload = false;

		for (let i = idx; i < length(tokens); i++) {
			let tok = tokens[i];
			let c0 = substr(tok, 0, 1);
			if (c0 != 's' && c0 != 'd' && c0 != 'b' && c0 != 'p' && c0 != 'i' && c0 != '[')
				continue;
			if (tok == '[ASSURED]') {
				assured = true;
				continue;
			}
			if (tok == '[UNREPLIED]') {
				unreplied = true;
				continue;
			}
			if (tok == '[OFFLOAD]' || tok == '[HW_OFFLOAD]') {
				offload = true;
				continue;
			}
			let eq = index(tok, '=');
			if (eq <= 0)
				continue;
			let k = substr(tok, 0, eq);
			let v = substr(tok, eq + 1);
			if (k == 'src') {
				if (src_ip == null) src_ip = v;
				else if (s2 == null) s2 = v;
			} else if (k == 'dst' && dst_ip == null) {
				dst_ip = v;
			} else if (k == 'sport' && src_port == null) {
				src_port = +v;
			} else if (k == 'dport' && dst_port == null) {
				dst_port = +v;
			} else if (k == 'id' && icmp_id == null) {
				icmp_id = v;
			} else if (k == 'bytes') {
				if (b1 == null) b1 = (+v || 0);
				else if (b2 == null) b2 = (+v || 0);
			} else if (k == 'packets') {
				if (p1 == null) p1 = (+v || 0);
				else if (p2 == null) p2 = (+v || 0);
			}
		}

		if (!src_ip || !dst_ip)
			continue;

		let total_bytes = (b1 ?? 0) + (b2 ?? 0);
		let total_pkts = (p1 ?? 0) + (p2 ?? 0);
		if (b1 != null && b2 != null)
			has_any_bytes = true;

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

		// Determine owning local device and normalized remote endpoint
		let src_canon = fast_canon(src_ip);
		let dst_canon = fast_canon(dst_ip);

		let owner_raw = src_ip;
		let dev = ip_map[src_canon];
		let remote_canon = dst_canon;
		let remote_raw = dst_ip;
		let remote_port = dst_port;
		let direction = 'out';
		let tx_bytes = b1 ?? 0;
		let rx_bytes = b2 ?? 0;

		if (!dev && ip_map[dst_canon]) {
			owner_raw = dst_ip;
			dev = ip_map[dst_canon];
			remote_canon = src_canon;
			remote_raw = src_ip;
			direction = 'in';
			rx_bytes = b1 ?? 0;
			tx_bytes = b2 ?? 0;
		} else if (!dev && s2) {
			let s2_canon = fast_canon(s2);
			if (ip_map[s2_canon]) {
				owner_raw = s2;
				dev = ip_map[s2_canon];
				remote_canon = src_canon;
				remote_raw = src_ip;
				direction = 'in';
				rx_bytes = b1 ?? 0;
				tx_bytes = b2 ?? 0;
			}
		}

		let is_router = !dev && (router_ips[src_canon] || router_ips[dst_canon]);
		if (is_router && !router_ips[src_canon] && router_ips[dst_canon]) {
			remote_canon = src_canon;
			remote_raw = src_ip;
			direction = 'in';
			rx_bytes = b1 ?? 0;
			tx_bytes = b2 ?? 0;
		}

		let dev_ip = is_router ? (lan?.['ipv4-address']?.[0]?.address ?? fast_disp(owner_raw)) : (dev?.ip ?? fast_disp(owner_raw));
		let dev_key = is_router ? '__router__' : (dev ? dev.mac : dev_ip);
		let dev_name = is_router ? '路由器自身' : (dev ? dev.name : dev_ip);
		let dev_icon = is_router ? 'router' : (dev ? dev.icon : null);
		let dev_mac = dev ? dev.mac : null;
		let is_client = !is_router && !!(dev && dev.is_client);
		let is_remote = !is_router && !is_client;

		let fkey = null;
		if (want_graph && b1 != null && b2 != null && (rx_bytes > 0 || tx_bytes > 0)) {
			fkey = proto + '|' + src_canon + '|' + (src_port ?? icmp_id ?? '') + '|' + dst_canon + '|' + (dst_port ?? '');
			if (save_rate_state) {
				if (flow_count < 4096) {
					current_flows[fkey] = [rx_bytes, tx_bytes];
					flow_count++;
				} else {
					cur_truncated = true;
				}
			}
		}

		let agg = by_device[dev_key];
		if (!agg) {
			agg = {
				key: dev_key,
				ip: dev_ip,
				mac: dev_mac,
				name: dev_name,
				icon: dev_icon,
				is_router: is_router,
				is_client: is_client,
				is_remote: is_remote,
				count: 0,
				tcp: 0,
				udp: 0
			};
			by_device[dev_key] = agg;
		}
		agg.count++;
		if (proto == 'tcp') agg.tcp++;
		else if (proto == 'udp') agg.udp++;

		// Apply filters for detailed rows and graph flows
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

		let need_disp_now = length(filter_q) > 0;
		let src_disp = need_disp_now ? fast_disp(src_ip) : null;
		let dst_disp = need_disp_now ? fast_disp(dst_ip) : null;
		let remote_disp = (want_graph || need_disp_now)
			? ((remote_raw == src_ip && src_disp) ? src_disp : ((remote_raw == dst_ip && dst_disp) ? dst_disp : fast_disp(remote_raw)))
			: null;

		let svc = remote_port != null ? guess_service(proto, remote_port) : null;
		if (need_disp_now) {
			let hay = lc(
				dev_name + ' ' + src_disp + ':' + (src_port ?? '') + ' ' +
				dst_disp + ':' + (dst_port ?? '') + ' ' + remote_disp + ':' + (remote_port ?? '') + ' ' +
				proto + ' ' + (svc ?? '') + ' ' + (dev_mac ?? '') + ' ' + (hosts_map[remote_canon] ?? '') + ' ' + (WELL_KNOWN_IPS[remote_canon] ?? '')
			);
			if (index(hay, filter_q) < 0)
				continue;
		}

		matched++;

		if (want_graph) {
			let rx_bps = 0, tx_bps = 0;
			if (rate_ready && fkey) {
				let r = compute_single_flow_rate(fkey, rx_bytes, tx_bytes, prev_flows, prev_truncated, dt);
				rx_bps = r[0];
				tx_bps = r[1];
			}
			graph_acc.add({
				dev_key,
				dev_name,
				dev_ip,
				dev_mac,
				dev_icon,
				is_router,
				remote_canon,
				remote_disp,
				remote_port,
				proto,
				state_group: grp,
				raw_state,
				assured,
				unreplied,
				offload,
				direction,
				svc,
				bytes: total_bytes,
				rx_bytes,
				tx_bytes,
				rx_bps,
				tx_bps
			});
		}

		if (want_list) {
			push(entries, {
				proto,
				state: raw_state || (assured ? 'ASSURED' : 'ACTIVE'),
				state_group: grp,
				src_ip: src_disp ?? src_ip,
				src_port,
				dst_ip: dst_disp ?? dst_ip,
				dst_port,
				service: svc,
				device_name: dev_name,
				device_mac: dev_mac,
				device_icon: dev_icon,
				is_router: is_router,
				is_client: is_client,
				is_remote: is_remote,
				offload,
				timeout,
				bytes: total_bytes,
				packets: total_pkts
			});
		}
	}
	ct_file.close();
}

if (want_graph && save_rate_state && has_any_bytes && mono != null) {
	try {
		let pid = fs.readlink('/proc/self') ?? ('' + int(mono * 1000));
		let tmp_path = sprintf('%s.%s', RATE_STATE_FILE, pid);
		if (fs.writefile(tmp_path, serialize_rate_state_tsv(mono, cur_truncated, current_flows)))
			fs.rename(tmp_path, RATE_STATE_FILE);
		else
			fs.unlink(tmp_path);
	} catch (e) {}
}

let graph = want_graph ? graph_acc.finish({ has_bytes: has_any_bytes, rate_ready }) : null;

// #40: separate verified LAN clients, router self, and unmatched remote endpoints
let local_devs = [];
let remote_devs = [];
for (let d in values(by_device)) {
	if (d.is_client) {
		summary.client_count++;
		push(local_devs, d);
	} else if (d.is_router) {
		push(local_devs, d);
	} else {
		summary.remote_count++;
		push(remote_devs, d);
	}
}
sort(local_devs, (a, b) => {
	if (a.is_router != b.is_router)
		return a.is_router ? 1 : -1;
	return b.count - a.count;
});
sort(remote_devs, (a, b) => b.count - a.count);
let devices_total = length(local_devs) + length(remote_devs);
let devices_ranked = local_devs;
for (let rd in remote_devs) {
	if (length(devices_ranked) >= 24)
		break;
	push(devices_ranked, rd);
}

if (want_list) {
	sort(entries, (a, b) => {
		let sa = a.state_group == 'established' ? 2 : (a.state_group == 'closing' ? 0 : 1);
		let sb = b.state_group == 'established' ? 2 : (b.state_group == 'closing' ? 0 : 1);
		if (sb != sa) return sb - sa;
		if (b.bytes != a.bytes) return b.bytes - a.bytes;
		return b.timeout - a.timeout;
	});
	if (length(entries) > limit)
		entries = slice(entries, 0, limit);
	// #39: only format display IPs for the final <= limit rows when not already formatted
	for (let row in entries) {
		if (index(row.src_ip, ':') >= 0)
			row.src_ip = fast_disp(row.src_ip);
		if (index(row.dst_ip, ':') >= 0)
			row.dst_ip = fast_disp(row.dst_ip);
	}
}

print({
	time: time(),
	summary,
	devices: slice(devices_ranked, 0, 24),
	devices_total,
	matched,
	limit,
	entries,
	graph
}, '\n');
