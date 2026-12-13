'use strict';
import * as fs from 'fs';

function run_cmd(cmd) {
	try {
		let p = fs.popen(cmd, 'r');
		if (!p)
			return '';
		let out = p.read('all') ?? '';
		p.close();
		return out;
	} catch (e) {
		return '';
	}
}

function normalize_list(val) {
	let out = [];
	if (type(val) == 'array') {
		for (let item in val) {
			if (type(item) == 'string') {
				for (let part in split(trim(item), /[ \t\r\n,]+/)) {
					if (length(part))
						push(out, part);
				}
			}
		}
	} else if (type(val) == 'string') {
		for (let part in split(trim(val), /[ \t\r\n,]+/)) {
			if (length(part))
				push(out, part);
		}
	}
	return out;
}

function parse_wan_config(raw_val) {
	let tokens = normalize_list(raw_val);
	let names = [];
	let seen = {};
	for (let tok in tokens) {
		if (lc(tok) == 'auto')
			return { mode: 'auto', names: [] };
		if (!match(tok, /^[A-Za-z0-9_]{1,32}$/))
			continue;
		if (!seen[tok]) {
			seen[tok] = true;
			push(names, tok);
		}
	}
	if (!length(names))
		return { mode: 'auto', names: [] };
	return { mode: 'explicit', names };
}

function strip_vlan(dev) {
	if (type(dev) != 'string' || !length(dev))
		return null;
	let dot = index(dev, '.');
	return dot >= 0 ? substr(dev, 0, dot) : dev;
}

function extract_gateway(st) {
	for (let r in (st?.route ?? [])) {
		if (r?.target == '0.0.0.0' && r?.mask == 0 && type(r?.nexthop) == 'string' && length(r.nexthop))
			return r.nexthop;
	}
	let ptp = st?.['ipv4-address']?.[0]?.ptpaddress;
	if (type(ptp) == 'string' && match(ptp, /^\d+\.\d+\.\d+\.\d+$/))
		return ptp;
	return null;
}

function extract_dns(st, st6_list) {
	let out = [];
	let seen = {};
	let sources = [st?.['dns-server']];
	if (type(st6_list) == 'array') {
		for (let s6 in st6_list)
			push(sources, s6?.['dns-server']);
	} else if (type(st6_list) == 'object') {
		push(sources, st6_list['dns-server']);
	}
	for (let src in sources) {
		for (let d in (src ?? [])) {
			if (type(d) == 'string' && length(d) && !seen[d]) {
				seen[d] = true;
				push(out, d);
			}
		}
	}
	return out;
}

function is_global_ipv6(addr) {
	if (type(addr) != 'string' || !length(addr))
		return false;
	// Only accept global unicast IPv6 (2000::/3); exclude fe80:: link-local and fc00::/7 ULA
	return !!match(lc(addr), /^[23][0-9a-f]{3}:/);
}

function pick_ipv6_entry(list, with_mask) {
	if (type(list) != 'array')
		return null;
	for (let item in list) {
		let addr = item?.address;
		if (!is_global_ipv6(addr))
			continue;
		return (with_mask && item.mask != null) ? (addr + '/' + item.mask) : addr;
	}
	return null;
}

function parse_kernel_global_ipv6(raw_out) {
	if (type(raw_out) != 'string' || !length(raw_out))
		return null;
	let fallback = null;
	let lines = split(raw_out, '\n');
	for (let i = 0; i < length(lines); i++) {
		let m = match(lines[i], /inet6\s+([0-9a-fA-F:]+)\/(\d+)\s+scope\s+global([^\n]*)/);
		if (!m)
			continue;
		let addr = m[1];
		if (!is_global_ipv6(addr))
			continue;
		let flags = lc(m[3] ?? '');
		let deprecated = index(flags, 'deprecated') >= 0;
		let temporary = index(flags, 'temporary') >= 0;
		if (!deprecated && !temporary)
			return addr;
		if (!fallback && !deprecated)
			fallback = addr;
		else if (!fallback)
			fallback = addr;
	}
	return fallback;
}

function extract_ipv6(st, st6_list, kernel_v6_addr, lan_pd_fallback) {
	let list6 = type(st6_list) == 'array'
		? st6_list
		: (type(st6_list) == 'object' ? [st6_list] : []);

	// Prefer active (up) companion interfaces first so an empty default wan6 never shadows PPPoE wan_6
	let ordered6 = [];
	for (let s6 in list6) {
		if (s6?.up)
			push(ordered6, s6);
	}
	for (let s6 in list6) {
		if (!s6?.up)
			push(ordered6, s6);
	}

	let ipv6_addr = null;
	let ipv6_prefix = null;
	for (let s6 in ordered6) {
		if (!ipv6_addr)
			ipv6_addr = pick_ipv6_entry(s6?.['ipv6-address'], false);
		if (!ipv6_prefix) {
			ipv6_prefix = pick_ipv6_entry(s6?.['ipv6-prefix'], true) ??
				pick_ipv6_entry(s6?.['ipv6-prefix-assignment'], true);
		}
	}
	if (!ipv6_addr)
		ipv6_addr = pick_ipv6_entry(st?.['ipv6-address'], false);
	if (!ipv6_prefix) {
		ipv6_prefix = pick_ipv6_entry(st?.['ipv6-prefix'], true) ??
			pick_ipv6_entry(st?.['ipv6-prefix-assignment'], true);
	}
	if (!ipv6_addr && is_global_ipv6(kernel_v6_addr))
		ipv6_addr = kernel_v6_addr;
	if (!ipv6_prefix && type(lan_pd_fallback) == 'string' && length(lan_pd_fallback))
		ipv6_prefix = lan_pd_fallback;

	let ipv6 = ipv6_addr ?? ipv6_prefix;
	return { ipv6, ipv6_addr, ipv6_prefix };
}

function format_wan_label(name, total_count) {
	if (total_count <= 1)
		return 'WAN';
	return uc(name);
}

function has_default_route(st) {
	for (let r in (st?.route ?? [])) {
		if ((r?.target == '0.0.0.0' || r?.target == '::') && r?.mask == 0)
			return true;
	}
	return false;
}

function is_v6_companion(st, candidate_set, by_name) {
	if (!st || !st.interface)
		return false;
	let name = st.interface;
	let proto = lc(st.proto ?? '');
	if (proto == 'dhcpv6' || proto == '6in4' || proto == '6to4' || proto == '6rd' || proto == 'dslite' || proto == 'map')
		return true;

	let has_v4 = type(st['ipv4-address']) == 'array' && length(st['ipv4-address']) > 0;
	if (has_v4)
		return false;

	for (let suf in ['_v6', '_6', 'v6', '6']) {
		let slen = length(suf);
		if (length(name) > slen && substr(name, -slen) == suf) {
			let base = substr(name, 0, length(name) - slen);
			if (candidate_set[base])
				return true;
		}
	}

	let l3 = st.l3_device;
	let dev = st.device;
	for (let cname in keys(candidate_set)) {
		if (cname == name)
			continue;
		let other = by_name[cname];
		if (!other)
			continue;
		let other_has_v4 = type(other['ipv4-address']) == 'array' && length(other['ipv4-address']) > 0;
		let oproto = lc(other.proto ?? '');
		let other_primary = other_has_v4 || oproto == 'pppoe' || oproto == 'dhcp' || oproto == 'static' ||
			oproto == 'wwan' || oproto == 'qmi' || oproto == 'mbim' || oproto == 'ncm' || oproto == '3g' || oproto == 'lte';
		if (!other_primary)
			continue;
		if ((type(l3) == 'string' && length(l3) && other.l3_device == l3) ||
			(type(dev) == 'string' && length(dev) && other.device == dev))
			return true;
	}
	return false;
}

function has_no_device_error(st) {
	if (!st || type(st.errors) != 'array')
		return false;
	for (let err in st.errors) {
		if (err?.code == 'NO_DEVICE')
			return true;
	}
	return false;
}

function is_aux_wan_member(st, active_uplinks) {
	if (!st || !st.interface)
		return false;
	let name = lc(st.interface);
	let proto = lc(st.proto ?? '');
	// Pure L2 / unmanaged interfaces (e.g. IPTV VLAN) are never Internet uplinks
	if (proto == 'none')
		return true;

	// Hide unplugged hotplug/USB/cellular backup WANs (e.g. pre-configured usbwan with no usb0)
	// when another real uplink exists; they reappear automatically once hardware is attached.
	if (length(active_uplinks) > 0 && !st.up && (st.available === false || has_no_device_error(st))) {
		for (let u in active_uplinks) {
			if (u.interface != st.interface && (u.up || u.available !== false))
				return true;
		}
	}

	let has_def = has_default_route(st);
	let is_dial = (proto == 'pppoe' || proto == 'wwan' || proto == 'qmi' || proto == 'mbim' || proto == 'ncm' || proto == '3g' || proto == 'lte');
	if (has_def || is_dial)
		return false;

	// If another real uplink exists, filter out common modem-access / IPTV / management helper interfaces
	if (length(active_uplinks) > 0) {
		if (match(name, /^(modem|ont|iptv|itv|tr069|voip|mgmt|bridge|guest)/))
			return true;
		// Same underlying physical NIC as an active PPPoE/routed WAN (classic optical-modem admin interface on eth1)
		let my_l3 = st.l3_device;
		let my_dev = st.device;
		for (let u in active_uplinks) {
			if (u.interface == st.interface)
				continue;
			let u_dev = u.device;
			let u_phys = strip_vlan(u_dev);
			if ((type(my_l3) == 'string' && length(my_l3) && (my_l3 == u_dev || my_l3 == u_phys)) ||
				(type(my_dev) == 'string' && length(my_dev) && (my_dev == u_dev || strip_vlan(my_dev) == u_phys)))
				return true;
		}
		// Online interface in wan zone with no default route (e.g. defaultroute='0' helper) when a routed WAN exists
		if (st.up && !has_def)
			return true;
	}
	return false;
}

function compare_natural(a, b) {
	let ma = match(a, /^([^0-9]*)([0-9]+)$/);
	let mb = match(b, /^([^0-9]*)([0-9]+)$/);
	if (ma && mb && ma[1] == mb[1])
		return (+ma[2]) - (+mb[2]);
	return a < b ? -1 : (a > b ? 1 : 0);
}

function pair_ipv6_statuses(name, st, selected_set, dump_list, by_name) {
	let matched = [];
	let seen = {};
	let add_cand = (item) => {
		let iname = item?.interface;
		if (!iname || iname == name || selected_set[iname] || seen[iname])
			return;
		seen[iname] = true;
		push(matched, item);
	};

	// Collect all matching named IPv6 companions (e.g. both wan6 and PPPoE dynamic wan_6)
	for (let suffix in ['_6', '6', '_v6', 'v6']) {
		let cand = name + suffix;
		if (!selected_set[cand] && by_name[cand])
			add_cand(by_name[cand]);
	}

	let l3 = st?.l3_device;
	let dev = st?.device;
	let phys = strip_vlan(dev);
	for (let item in dump_list) {
		let iname = item?.interface;
		if (!iname || iname == name || selected_set[iname] || seen[iname])
			continue;
		let has_v4 = type(item['ipv4-address']) == 'array' && length(item['ipv4-address']) > 0;
		if (has_v4)
			continue;
		let iphys = strip_vlan(item.device);
		if ((type(l3) == 'string' && length(l3) && item.l3_device == l3) ||
			(type(dev) == 'string' && length(dev) && item.device == dev) ||
			(type(phys) == 'string' && length(phys) && iphys == phys))
			add_cand(item);
	}
	return matched;
}

function resolve_wans(cfg_wan, dump_list, fw_zones, opts) {
	let list = type(dump_list) == 'array' ? dump_list : [];
	let by_name = {};
	for (let item in list) {
		if (type(item?.interface) == 'string' && length(item.interface))
			by_name[item.interface] = item;
	}

	let lan_nets = {};
	let wan_zone_nets = [];
	let wan_zone_seen = {};
	for (let z in (fw_zones ?? [])) {
		let zname = lc(trim('' + (z?.name ?? '')));
		let nets = normalize_list(z?.network);
		if (zname == 'lan') {
			for (let n in nets)
				lan_nets[n] = true;
		} else if (match(zname, /^wan([0-9_-].*)?$/)) {
			for (let n in nets) {
				if (n != 'lan' && n != 'loopback' && !wan_zone_seen[n]) {
					wan_zone_seen[n] = true;
					push(wan_zone_nets, n);
				}
			}
		}
	}

	let raw_candidates = [];
	let seen_cand = {};
	for (let n in wan_zone_nets) {
		if (!lan_nets[n] && by_name[n] && !seen_cand[n]) {
			seen_cand[n] = true;
			push(raw_candidates, n);
		}
	}

	// Always include any active non-LAN interface that owns a default route
	// (e.g. USB tethering / cellular interfaces added outside the firewall 'wan' zone, #37).
	for (let item in list) {
		let name = item?.interface;
		if (type(name) != 'string' || !length(name) || seen_cand[name])
			continue;
		if (name == 'loopback' || name == 'lan' || lan_nets[name])
			continue;
		let dev = lc(item.l3_device ?? item.device ?? '');
		if (dev == 'lo' || match(dev, /^(br-|docker)/))
			continue;
		if (item.up == true && has_default_route(item)) {
			seen_cand[name] = true;
			push(raw_candidates, name);
		}
	}

	if (!length(raw_candidates)) {
		for (let item in list) {
			let name = item?.interface;
			if (type(name) != 'string' || !length(name))
				continue;
			if (name == 'loopback' || name == 'lan' || lan_nets[name] || seen_cand[name])
				continue;
			let dev = lc(item.l3_device ?? item.device ?? '');
			if (dev == 'lo' || match(dev, /^(br-|docker)/))
				continue;
			let proto = lc(item.proto ?? '');
			let is_uplink_proto = (proto == 'pppoe' || proto == 'dhcp' || proto == 'dhcpv6' ||
				proto == 'wwan' || proto == 'qmi' || proto == 'mbim' || proto == 'ncm' || proto == '3g' || proto == 'lte');
			if (has_default_route(item) || is_uplink_proto || match(name, /^wan/i)) {
				seen_cand[name] = true;
				push(raw_candidates, name);
			}
		}
	}

	let cand_set = {};
	for (let n in raw_candidates)
		cand_set[n] = true;

	let non_v6_names = [];
	for (let n in raw_candidates) {
		if (!is_v6_companion(by_name[n], cand_set, by_name))
			push(non_v6_names, n);
	}
	if (!length(non_v6_names) && length(raw_candidates))
		non_v6_names = raw_candidates;

	let active_uplinks = [];
	for (let n in non_v6_names) {
		let st = by_name[n];
		let proto = lc(st?.proto ?? '');
		if (st && (has_default_route(st) || proto == 'pppoe' || proto == 'wwan' || proto == 'qmi' || proto == 'mbim' || proto == 'lte'))
			push(active_uplinks, st);
	}

	let auto_names = [];
	for (let n in non_v6_names) {
		if (!is_aux_wan_member(by_name[n], active_uplinks))
			push(auto_names, n);
	}
	if (!length(auto_names) && length(non_v6_names))
		auto_names = non_v6_names;

	let parsed = parse_wan_config(cfg_wan);
	let explicit_lan = (parsed.mode == 'explicit' && length(parsed.names) == 1 && parsed.names[0] == 'lan');
	let allow_bypass_fallback = (parsed.mode == 'auto') ||
		(parsed.mode == 'explicit' && length(parsed.names) == 1 && parsed.names[0] == 'wan');

	let selected_names = [];
	if (parsed.mode == 'auto') {
		selected_names = auto_names;
	} else if (length(parsed.names) == 1 && parsed.names[0] == 'wan') {
		// Seamless upgrade for legacy default option wan 'wan'
		if (!by_name['wan']) {
			selected_names = auto_names;
		} else if (!by_name['wan'].up && length(auto_names) > 0) {
			selected_names = auto_names;
		} else if (length(auto_names) > 1 && ('wan' in auto_names)) {
			selected_names = auto_names;
		} else {
			selected_names = ['wan'];
		}
	} else {
		let seen_sel = {};
		for (let n in parsed.names) {
			if (by_name[n] && !seen_sel[n]) {
				seen_sel[n] = true;
				push(selected_names, n);
			}
		}
		if (!length(selected_names))
			selected_names = length(auto_names) ? auto_names : parsed.names;
	}

	// Bypass router (旁路由) auto-detection: when no WAN is up and LAN carries a default gateway
	let role = explicit_lan ? 'lan' : 'wan';
	let lan_st = by_name['lan'] ?? null;
	if (!explicit_lan && allow_bypass_fallback) {
		let any_wan_up = false;
		for (let n in selected_names) {
			if (by_name[n]?.up) {
				any_wan_up = true;
				break;
			}
		}
		if (!any_wan_up && lan_st?.up && length(lan_st['ipv4-address'] ?? []) > 0 && extract_gateway(lan_st) != null) {
			selected_names = ['lan'];
			role = 'lan';
		}
	}

	let selected_set = {};
	for (let n in selected_names)
		selected_set[n] = true;

	sort(selected_names, (a, b) => {
		let ma = type(by_name[a]?.metric) == 'int' ? by_name[a].metric : 999999;
		let mb = type(by_name[b]?.metric) == 'int' ? by_name[b].metric : 999999;
		if (ma != mb)
			return ma - mb;
		return compare_natural(a, b);
	});

	let total_count = length(selected_names);
	let kernel_v6_map = opts?.kernel_v6 ?? {};
	let sys_gw = opts?.system_gateway ?? null;
	// Global public PD assigned to LAN (only used as fallback when single WAN or bypass is up)
	let lan_public_pd = pick_ipv6_entry(lan_st?.['ipv6-prefix-assignment'], true);

	let wans = [];
	let online_count = 0;
	let primary = null;
	let up_dev_seen = {};
	let up_devices = [];

	for (let name in selected_names) {
		let st = by_name[name] ?? {};
		let st6_list = pair_ipv6_statuses(name, st, selected_set, list, by_name);
		let is_up = !!st.up;
		if (is_up)
			online_count++;
		let dev = type(st.l3_device) == 'string' && length(st.l3_device) ? st.l3_device : null;
		if (is_up && dev && match(dev, /^[A-Za-z0-9_.:-]{1,32}$/) && !up_dev_seen[dev]) {
			up_dev_seen[dev] = true;
			push(up_devices, dev);
		}
		let entry_role = (role == 'lan' || name == 'lan') ? 'lan' : 'wan';
		let gw = extract_gateway(st);
		if (!gw && entry_role == 'lan' && type(sys_gw) == 'string' && length(sys_gw))
			gw = sys_gw;
		let entry_bypass = (entry_role == 'lan' && gw != null);
		let k_v6 = (is_up && dev && kernel_v6_map[dev]) ? kernel_v6_map[dev] : null;
		let pd_fb = (is_up && total_count <= 1) ? lan_public_pd : null;
		let v6 = extract_ipv6(st, st6_list, k_v6, pd_fb);
		let entry = {
			name: name,
			label: entry_role == 'lan' ? 'LAN' : format_wan_label(name, total_count),
			role: entry_role,
			bypass: entry_bypass,
			up: st.up != null ? is_up : null,
			uptime: type(st.uptime) == 'int' ? st.uptime : null,
			device: dev,
			phys_device: strip_vlan(st.device),
			proto: st.proto ?? null,
			metric: type(st.metric) == 'int' ? st.metric : null,
			ip: st['ipv4-address']?.[0]?.address ?? null,
			gateway: gw,
			dns: extract_dns(st, st6_list),
			ipv6: v6.ipv6,
			ipv6_addr: v6.ipv6_addr,
			ipv6_prefix: v6.ipv6_prefix,
			status: st,
			status6: st6_list[0] ?? {}
		};
		push(wans, entry);
		if (!primary && is_up)
			primary = entry;
	}

	if (!primary && length(wans))
		primary = wans[0];

	let overall_role = primary?.role ?? role;
	let overall_bypass = !!(primary?.bypass);

	sort(up_devices);

	return {
		wans: wans,
		primary: primary,
		role: overall_role,
		bypass: overall_bypass,
		online_count: online_count,
		total_count: total_count,
		any_up: online_count > 0,
		signature: join(',', selected_names),
		up_devices: up_devices,
		dump_list: list,
		by_name: by_name
	};
}

function discover_wans(cfg, ubus_call_fn) {
	let cfg_wan = cfg.get('maofan', 'main', 'wan') ?? 'auto';
	let fw_zones = [];
	cfg.foreach('firewall', 'zone', (s) => {
		push(fw_zones, { name: s.name, network: s.network });
	});
	let dump = ubus_call_fn('network.interface', 'dump', {}) ?? {};
	let dump_list = type(dump.interface) == 'array' ? dump.interface : [];

	let res = resolve_wans(cfg_wan, dump_list, fw_zones);
	let need_sys_gw = (res.role == 'lan' && !res.primary?.gateway);
	let missing_v6_devs = [];
	for (let w in res.wans) {
		if (w.up && !w.ipv6_addr && type(w.device) == 'string' && match(w.device, /^[A-Za-z0-9_.:-]{1,32}$/))
			push(missing_v6_devs, w.device);
	}
	if (!need_sys_gw && !length(missing_v6_devs))
		return res;

	let opts = { kernel_v6: {} };
	if (need_sys_gw) {
		let route_out = run_cmd('ip -4 route show default 2>/dev/null');
		let rm = match(route_out, /default via (\d+\.\d+\.\d+\.\d+)/);
		if (rm)
			opts.system_gateway = rm[1];
	}
	let probed = {};
	for (let dev in missing_v6_devs) {
		if (probed[dev])
			continue;
		probed[dev] = true;
		let out = run_cmd('ip -6 addr show dev ' + dev + ' scope global 2>/dev/null');
		let addr = parse_kernel_global_ipv6(out);
		if (addr)
			opts.kernel_v6[dev] = addr;
	}
	return resolve_wans(cfg_wan, dump_list, fw_zones, opts);
}

function collect_router_ips(dump_list) {
	let ips = {};
	for (let st in (dump_list ?? [])) {
		for (let a in (st['ipv4-address'] ?? [])) {
			if (type(a?.address) == 'string' && length(a.address))
				ips[a.address] = true;
		}
		for (let a in (st['ipv6-address'] ?? [])) {
			if (type(a?.address) == 'string' && length(a.address))
				ips[a.address] = true;
		}
		for (let p in (st['ipv6-prefix-assignment'] ?? [])) {
			let laddr = p?.['local-address']?.address;
			if (type(laddr) == 'string' && length(laddr))
				ips[laddr] = true;
		}
	}
	return ips;
}

function sample_wan_counters(prev_map, cur_devs, mono, interval) {
	let max_dt = interval * 5 > 30 ? interval * 5 : 30;
	let next_prev = {};
	let per_dev = {};
	let has_sample = false;
	let total_rx_rate = 0;
	let total_tx_rate = 0;
	let total_drx = 0;
	let total_dtx = 0;
	let seen_dev = {};

	for (let item in (cur_devs ?? [])) {
		let dev = item?.dev;
		let rx = item?.rx;
		let tx = item?.tx;
		if (!dev || seen_dev[dev] || rx == null || tx == null || mono == null)
			continue;
		seen_dev[dev] = true;
		next_prev[dev] = { rx: rx, tx: tx, mono: mono };

		let prev = prev_map?.[dev];
		if (!prev)
			continue;
		let dt = mono - prev.mono;
		if (dt > 0 && dt <= max_dt && rx >= prev.rx && tx >= prev.tx) {
			let drx = rx - prev.rx;
			let dtx = tx - prev.tx;
			let rx_rate = int(drx / dt + 0.5);
			let tx_rate = int(dtx / dt + 0.5);
			per_dev[dev] = { rx: rx_rate, tx: tx_rate, drx: drx, dtx: dtx };
			total_rx_rate += rx_rate;
			total_tx_rate += tx_rate;
			total_drx += drx;
			total_dtx += dtx;
			has_sample = true;
		}
	}

	return {
		has_sample: has_sample,
		total_rx_rate: total_rx_rate,
		total_tx_rate: total_tx_rate,
		total_drx: total_drx,
		total_dtx: total_dtx,
		per_dev: per_dev,
		next_prev: next_prev
	};
}

export {
	parse_wan_config,
	strip_vlan,
	extract_gateway,
	extract_dns,
	is_global_ipv6,
	pick_ipv6_entry,
	parse_kernel_global_ipv6,
	extract_ipv6,
	format_wan_label,
	resolve_wans,
	discover_wans,
	collect_router_ips,
	sample_wan_counters
};
