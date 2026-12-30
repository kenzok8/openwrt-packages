'use strict';
import * as fs from 'fs';
import { connect } from 'ubus';
import { cursor } from 'uci';
import { discover_wans, strip_vlan, read_wan_device_counters } from './wan.uc';
import { collect_pon_status } from './pon.uc';
import { query_wireless } from './wifi.uc';
import { canon_ip } from './iputil.uc';

const HISTORY_PATH = '/tmp/maofan-history.json';
const bus = connect();
const cfg = cursor();

function call(obj, method, args) {
	try {
		return bus.call(obj, method, args ?? {}) ?? {};
	} catch (e) {
		return {};
	}
}

function num(path) {
	let v = fs.readfile(path);
	return v == null ? null : +trim(v);
}

function parse(s) {
	try {
		return json(s);
	} catch (e) {
		return null;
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

// Optional JSON params passed by rpcd via stdin, e.g. {"history": true}
let req = null;
try {
	if (fs.stdin && !fs.stdin.isatty()) {
		let raw = fs.stdin.read(4096);
		if (raw && length(trim(raw)))
			req = parse(raw);
	}
} catch (e) {}
let include_history = !!(req && req.history);

let now = time();
let board = call('system', 'board');
let info = call('system', 'info');

// Some QWRT builds omit the "root" object from ubus system info even though
// df(1) still sees the overlay filesystem (from PR #96). Supports both single-line
// and wrapped long-device-name df output.
if (!info.root || info.root.total == null || info.root.avail == null) {
	let df_text = trim(command('df -Pk /overlay 2>/dev/null || df -k /overlay 2>/dev/null || df -Pk / 2>/dev/null || df -k / 2>/dev/null'));
	let df_lines = split(df_text, '\n');
	for (let i = 1; i < length(df_lines); i++) {
		let cols = split(trim(df_lines[i]), /\s+/);
		let pidx = -1;
		for (let j = length(cols) - 1; j >= 3; j--) {
			if (match(cols[j], /^\d+%$/)) {
				pidx = j;
				break;
			}
		}
		if (pidx >= 3) {
			let total_k = +cols[pidx - 3];
			let avail_k = +cols[pidx - 1];
			if (total_k > 0 && avail_k >= 0) {
				info.root = { total: total_k, avail: avail_k };
				break;
			}
		}
	}
}

let wan_info = discover_wans(cfg, call);
let primary = wan_info.primary;
let iface = primary?.name ?? 'wan';
let dev = primary?.device ?? null;
let lan = wan_info.by_name['lan'] ?? call('network.interface.lan', 'status');

let counters = null;
let wan_counters = {};
let ctr_res = read_wan_device_counters(wan_info, cfg.get('maofan', 'main', 'rate_device'));
let sum_rx = 0, sum_tx = 0, have_counters = false;
for (let item in ctr_res.list) {
	if (item.per_wan_only)
		continue;
	sum_rx += item.rx;
	sum_tx += item.tx;
	have_counters = true;
}
for (let wname, cinfo in ctr_res.by_wan)
	wan_counters[wname] = { rx: cinfo.rx, tx: cinfo.tx };
if (have_counters)
	counters = { rx: sum_rx, tx: sum_tx };

let proc_stat = split(trim(fs.readfile('/proc/stat') ?? ''), '\n');
let cpu_line = proc_stat[0] ?? '';
let ticks = map(split(trim(cpu_line), /\s+/), v => +v);
shift(ticks);
let cpu_cores = 0;
for (let line in proc_stat) {
	if (match(line, /^cpu[0-9]+\s/))
		cpu_cores++;
}

let cpu_freq_khz = num('/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq')
	?? num('/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq');
let cpu_freq_mhz = (cpu_freq_khz != null && cpu_freq_khz > 0) ? int(cpu_freq_khz / 1000.0 + 0.5) : null;

let load_parts = split(trim(fs.readfile('/proc/loadavg') ?? ''), /\s+/);
let load_avg = length(load_parts) >= 3 ? [load_parts[0], load_parts[1], load_parts[2]] : null;

let cpu_temps = [];
let other_temps = [];
let acpi_temps = [];
for (let z in fs.glob('/sys/class/thermal/thermal_zone*') ?? []) {
	let t = num(z + '/temp');
	if (t != null && t > 0 && t < 200000) {
		let val = t / 1000.0;
		let ztype = lc(trim(fs.readfile(z + '/type') ?? ''));
		if (index(ztype, 'cpu') >= 0 || index(ztype, 'soc') >= 0 ||
			ztype == 'x86_pkg_temp' || index(ztype, 'coretemp') >= 0 || index(ztype, 'k10temp') >= 0) {
			push(cpu_temps, val);
		} else if (ztype == 'acpitz') {
			// Some x86 boards report a static bogus ACPI thermal_zone value (e.g. 56C); keep lowest priority.
			push(acpi_temps, val);
		} else {
			push(other_temps, val);
		}
	}
}
// x86 CPUs often expose real package temperature via hwmon (AMD k10temp/zenpower, Intel coretemp)
// rather than thermal_zone (or alongside a static acpitz zone).
if (!length(cpu_temps)) {
	for (let h in fs.glob('/sys/class/hwmon/hwmon*') ?? []) {
		let hname = lc(trim(fs.readfile(h + '/name') ?? ''));
		if (hname == 'k10temp' || hname == 'zenpower') {
			let t = num(h + '/temp1_input');
			if (t != null && t > 0 && t < 200000)
				push(cpu_temps, t / 1000.0);
		} else if (hname == 'coretemp') {
			let pkg_temps = [];
			let core_temps = [];
			for (let tf in fs.glob(h + '/temp*_input') ?? []) {
				let t = num(tf);
				if (t == null || t <= 0 || t >= 200000)
					continue;
				let lbl_path = replace(tf, /_input$/, '_label');
				let lbl = lc(trim(fs.readfile(lbl_path) ?? ''));
				if (index(lbl, 'package') >= 0)
					push(pkg_temps, t / 1000.0);
				else
					push(core_temps, t / 1000.0);
			}
			for (let v in (length(pkg_temps) ? pkg_temps : core_temps))
				push(cpu_temps, v);
		}
	}
}
let cpu_temp = length(cpu_temps)
	? max(...cpu_temps)
	: (length(other_temps) ? max(...other_temps) : (length(acpi_temps) ? max(...acpi_temps) : null));

let hints = call('luci-rpc', 'getHostHints');
let names = {};
for (let mac, v in hints)
	names[lc(mac)] = v;

const STATE_RANK = {
	REACHABLE: 5,
	DELAY: 4,
	PROBE: 3,
	STALE: 2,
	PERMANENT: 1
};

function is_ipv4(addr) {
	return match(addr, /^\d+\.\d+\.\d+\.\d+$/) != null;
}

function is_link_local6(addr) {
	return match(lc(addr), /^fe80:/) != null;
}

// Neighbor cache indicates observed devices, not a reachability guarantee.
// Track IPv4 / IPv6 neighbor states separately so lingering IPv6 fe80:: STALE entries
// never keep offline devices falsely marked as online.
let daily_raw = parse(fs.readfile('/tmp/maofan-daily.json')) ?? parse(fs.readfile('/etc/maofan/daily-stats.json'));
let known_map = (type(daily_raw?.known_clients) == 'object') ? daily_raw.known_clients : {};

let neigh_clients = {};
for (let line in split(command('ip neigh show 2>/dev/null'), '\n')) {
	let m = match(line, /^([0-9a-fA-F:.]+) dev ([A-Za-z0-9_.:-]+).*lladdr ([0-9a-fA-F:]{17}).* (REACHABLE|STALE|DELAY|PROBE|PERMANENT)/);
	if (!m || m[2] != lan.l3_device)
		continue;
	let addr = m[1];
	let mac = lc(m[3]);
	let state = m[4];
	let rank = STATE_RANK[state] ?? 0;
	let is_active = (state == 'REACHABLE' || state == 'DELAY' || state == 'PROBE' || state == 'PERMANENT');
	let is_router = index(line, ' router ') >= 0;

	let entry = neigh_clients[mac];
	if (!entry) {
		entry = {
			mac,
			name: names[mac]?.name ?? mac,
			ip: null,
			ipv6: null,
			device: m[2],
			state: state,
			_rank: rank,
			_v4rank: -1,
			_v6rank: -1,
			_v4_active: false,
			_v4_stale: false,
			_v6_active: false
		};
		neigh_clients[mac] = entry;
	}

	if (rank > entry._rank) {
		entry.state = state;
		entry._rank = rank;
	}

	if (is_ipv4(addr)) {
		if (rank > entry._v4rank || entry.ip == null) {
			entry.ip = addr;
			entry._v4rank = rank;
		}
		if (is_active)
			entry._v4_active = true;
		else if (state == 'STALE')
			entry._v4_stale = true;
	} else {
		let v6rank = (is_link_local6(addr) ? 0 : 10) + rank;
		if (v6rank > entry._v6rank || entry.ipv6 == null) {
			entry.ipv6 = addr;
			entry._v6rank = v6rank;
		}
		if (is_active && !is_router)
			entry._v6_active = true;
	}
}

// Load custom device names, icons & access overrides from /etc/config/maofan
let custom_devices = {};
function format_custom_access(val) {
	if (val == 'wired') return '有线';
	if (val == 'wifi') return 'Wi-Fi';
	if (val == '2.4g') return 'Wi-Fi · 2.4 GHz';
	if (val == '5g') return 'Wi-Fi · 5 GHz';
	return null;
}
cfg.foreach('maofan', 'device', (s) => {
	if (type(s.mac) == 'string') {
		let acc = (type(s.access) == 'string' && length(trim(s.access))) ? lc(trim(s.access)) : null;
		custom_devices[lc(s.mac)] = {
			name: (type(s.name) == 'string' && length(trim(s.name))) ? trim(s.name) : null,
			icon: (type(s.icon) == 'string' && length(trim(s.icon))) ? trim(s.icon) : null,
			access: format_custom_access(acc) ? acc : null
		};
	}
});

// Load DHCP leases & static host bindings
let dhcp_leases_map = {};
for (let lease in (call('luci-rpc', 'getDHCPLeases').dhcp_leases ?? [])) {
	if (lease?.macaddr)
		dhcp_leases_map[lc(lease.macaddr)] = lease;
}

let static_hosts = {};
cfg.foreach('dhcp', 'host', (s) => {
	let macs = type(s.mac) == 'array' ? s.mac : (type(s.mac) == 'string' ? split(trim(s.mac), /\s+/) : []);
	for (let m in macs)
		static_hosts[lc(m)] = {
			ip: (type(s.ip) == 'string' && length(trim(s.ip))) ? trim(s.ip) : null,
			name: (type(s.name) == 'string' && length(trim(s.name))) ? trim(s.name) : null
		};
});

function detect_wifi_gen(sta) {
	let rx = sta?.rx ?? {}, tx = sta?.tx ?? {};
	if (rx.eht || tx.eht) return 'Wi-Fi 7';
	if (rx.he || tx.he) return 'Wi-Fi 6';
	if (rx.vht || tx.vht) return 'Wi-Fi 5';
	if (rx.ht || tx.ht) return 'Wi-Fi 4';
	return null;
}

function format_wifi_encryption(enc) {
	if (type(enc) != 'object')
		return null;
	if (!enc.enabled)
		return '无加密';
	let wpa = type(enc.wpa) == 'array' ? enc.wpa : [];
	let auth = type(enc.authentication) == 'array' ? enc.authentication : [];
	let has1 = false, has2 = false, has3 = false;
	for (let v in wpa) {
		if (+v == 1) has1 = true;
		if (+v == 2) has2 = true;
		if (+v == 3) has3 = true;
	}
	let has_sae = false, has_owe = false;
	for (let a in auth) {
		let la = lc('' + a);
		if (index(la, 'sae') >= 0) has_sae = true;
		if (la == 'owe') has_owe = true;
	}
	if (has2 && (has3 || has_sae))
		return 'WPA2/WPA3';
	if (has3 || has_sae)
		return 'WPA3';
	if (has1 && has2)
		return 'WPA/WPA2';
	if (has2)
		return 'WPA2';
	if (has1)
		return 'WPA';
	if (has_owe)
		return 'OWE';
	if (enc.wep)
		return 'WEP';
	if (type(enc.description) == 'string' && length(trim(enc.description))) {
		let d = lc(enc.description);
		if (index(d, 'wpa2') >= 0 && (index(d, 'wpa3') >= 0 || index(d, 'sae') >= 0))
			return 'WPA2/WPA3';
		if (index(d, 'wpa3') >= 0 || index(d, 'sae') >= 0)
			return 'WPA3';
		if (index(d, 'wpa2') >= 0)
			return 'WPA2';
		if (index(d, 'wpa') >= 0)
			return 'WPA';
		if (index(d, 'owe') >= 0)
			return 'OWE';
		if (index(d, 'wep') >= 0)
			return 'WEP';
	}
	return '已加密';
}

function radio_sort_tier(r) {
	let s = lc(r.ssid ?? '');
	let d = lc(r.device ?? '');
	if (r.is_backhaul)
		return 3;
	if (index(s, 'guest') >= 0 || index(s, '访客') >= 0 || index(d, 'guest') >= 0)
		return 2;
	if (index(s, 'iot') >= 0 || index(d, 'iot') >= 0)
		return 1;
	return 0;
}

function iface_is_up(devname) {
	if (type(devname) != 'string' || !match(devname, /^[A-Za-z0-9_.-]{1,32}$/))
		return true;
	let raw = fs.readfile('/sys/class/net/' + devname + '/flags');
	if (raw == null)
		return true;
	let t = lc(trim(raw));
	if (substr(t, 0, 2) == '0x')
		t = substr(t, 2);
	if (!length(t) || !match(t, /^[0-9a-f]+$/))
		return true;
	let last = ord(t, length(t) - 1);
	let nib = last >= 97 ? (last - 87) : (last - 48);
	return (nib & 1) != 0;
}

let wifi_dev_disabled = {};
let wifi_dev_htmode = {};
let wifi_iface_disabled = {};
let wifi_iface_dev = {};
cfg.foreach('wireless', 'wifi-device', (s) => {
	let name = s['.name'];
	if (!name)
		return;
	if (s.disabled == '1')
		wifi_dev_disabled[name] = true;
	if (type(s.htmode) == 'string' && length(trim(s.htmode)))
		wifi_dev_htmode[name] = trim(s.htmode);
});
cfg.foreach('wireless', 'wifi-iface', (s) => {
	let ifn = type(s.ifname) == 'string' ? trim(s.ifname) : '';
	if (!length(ifn))
		return;
	if (type(s.device) == 'string' && length(s.device))
		wifi_iface_dev[ifn] = s.device;
	if (s.disabled == '1' || (s.device && wifi_dev_disabled[s.device]))
		wifi_iface_disabled[ifn] = true;
});

let wan_dev_set = {};
if (wan_info?.role != 'lan') {
	for (let w in (wan_info?.wans ?? [])) {
		if (type(w?.device) == 'string' && length(w.device))
			wan_dev_set[w.device] = true;
		if (type(w?.phys_device) == 'string' && length(w.phys_device))
			wan_dev_set[w.phys_device] = true;
	}
}
let has_relay_proto = false;
cfg.foreach('network', 'interface', (s) => {
	if (lc(trim('' + (s.proto ?? ''))) == 'relay')
		has_relay_proto = true;
});
let lan_br_dev = lan?.l3_device ?? lan?.device ?? 'br-lan';

let wifi_query_mode = lc(trim('' + (cfg.get('maofan', 'main', 'wifi_query') ?? 'auto')));
let wifi_res = query_wireless(call, wifi_query_mode);
let wireless = {};
let radios = [];
for (let entry in (wifi_res.list ?? [])) {
	let radio = entry.device;
	let rinfo = entry.info ?? {};
	let assoc = entry.assoc ?? [];
	// Skip pre-created VAP interfaces that are disabled in UCI or administratively DOWN (e.g. MTK mt_wifi)
	if (!length(assoc) && (wifi_iface_disabled[radio] || !iface_is_up(radio)))
		continue;
	let freq = rinfo.frequency ?? 0;
	let band = freq >= 5900 ? '6 GHz' : (freq >= 5000 ? '5 GHz' : '2.4 GHz');
	let ssid_l = lc(rinfo.ssid ?? '');
	let dev_l = lc(radio ?? '');
	let is_bh = match(ssid_l, /^(bh[-_]|backhaul)/) != null || match(dev_l, /(^|[-_])(bh|backhaul|mesh)/) != null;
	let htmode = rinfo.htmode ?? null;
	let uci_dev = wifi_iface_dev[radio];
	let uci_ht = uci_dev ? wifi_dev_htmode[uci_dev] : null;
	// MTK closed-source mt_wifi (ra*/rai*/rax*) reports EHT radios as HE<width> in iwinfo;
	// preserve the runtime operating width (e.g. HE80 -> EHT80) so DFS downgrades remain visible.
	if (uci_ht && substr(uc(uci_ht), 0, 3) == 'EHT' && match(dev_l, /^(ra|rai|rax)\d+$/)) {
		let cur_ht = htmode ? uc('' + htmode) : '';
		let hm = match(cur_ht, /^HE(\d+)$/);
		if (hm)
			htmode = 'EHT' + hm[1];
		else if (!length(cur_ht))
			htmode = uc(uci_ht);
	}
	if (rinfo.mode == 'Master' && type(rinfo.ssid) == 'string' && length(rinfo.ssid)) {
		push(radios, {
			device: radio,
			ssid: rinfo.ssid,
			band: band,
			channel: rinfo.channel ?? null,
			frequency: rinfo.frequency ?? null,
			htmode: htmode,
			encryption: format_wifi_encryption(rinfo.encryption),
			clients: length(assoc),
			is_backhaul: is_bh
		});
	}
	let is_master = (rinfo.mode == 'Master') && !match(dev_l, /^(apcli|sta|wds)/);
	let in_lan_bridge = type(radio) == 'string' && length(radio) &&
		(fs.access('/sys/class/net/' + lan_br_dev + '/brif/' + radio) ||
		 fs.access('/sys/class/net/' + radio + '/upper_' + lan_br_dev));
	// Allow bridged/WDS/RelayD wireless repeater stations (#106); skip only routed WAN STA uplinks.
	let is_routed_wan_sta = !is_master && !!wan_dev_set[radio] && !in_lan_bridge && !has_relay_proto;
	if (!is_routed_wan_sta) {
		for (let station in assoc) {
			if (station.mac) {
				let rx_rate = station.rx?.rate ? int(station.rx.rate / 100.0 + 0.5) / 10.0 : null;
				let tx_rate = station.tx?.rate ? int(station.tx.rate / 100.0 + 0.5) / 10.0 : null;
				wireless[lc(station.mac)] = {
					device: radio,
					ssid: rinfo.ssid ?? null,
					band: band,
					signal: station.signal,
					noise: station.noise,
					connected_time: station.connected_time,
					wifi_gen: detect_wifi_gen(station),
					mhz: station.rx?.mhz ?? station.tx?.mhz ?? null,
					nss: station.rx?.nss ?? station.tx?.nss ?? null,
					rx_rate: rx_rate,
					tx_rate: tx_rate
				};
			}
		}
	}
}
sort(radios, (a, b) => {
	let ta = radio_sort_tier(a), tb = radio_sort_tier(b);
	if (ta != tb)
		return ta - tb;
	let fa = a.frequency ?? 0, fb = b.frequency ?? 0;
	if (fa != fb)
		return fa - fb;
	return (a.ssid ?? '') < (b.ssid ?? '') ? -1 : ((a.ssid ?? '') > (b.ssid ?? '') ? 1 : 0);
});

let self_pid = fs.readlink('/proc/self') ?? ('' + now);

// Wi-Fi temperature (open-source mac80211/hwmon + MTK closed-source mwctl/iwpriv fallback)
// Skip hwmon Wi-Fi scan on pure-wired routers with neither wireless interfaces nor ieee80211 PHYs (#105)
let wifi_temps = [];
let has_wifi_hw = length(radios) > 0 || length(fs.glob('/sys/class/ieee80211/phy*') ?? []) > 0;
if (has_wifi_hw) {
	for (let h in (fs.glob('/sys/class/ieee80211/phy*/device/hwmon/hwmon*/temp1_input') ?? [])) {
		let t = num(h);
		if (t != null && t > 0 && t < 200000)
			push(wifi_temps, { band: 'Wi-Fi', temp: t / 1000.0 });
	}
	if (!length(wifi_temps)) {
		for (let h in (fs.glob('/sys/class/hwmon/hwmon*') ?? [])) {
			let hname = lc(trim(fs.readfile(h + '/name') ?? ''));
			if (!match(hname, /mt7[69]|iwl|ath\d|wifi|wlan|phy/))
				continue;
			let t = num(h + '/temp1_input');
			if (t != null && t > 0 && t < 200000)
				push(wifi_temps, { band: hname, temp: t / 1000.0 });
		}
	}
}
if (!length(wifi_temps) && length(radios)) {
	let mwctl = fs.access('/usr/sbin/mwctl') ? '/usr/sbin/mwctl' : (fs.access('/sbin/mwctl') ? '/sbin/mwctl' : null);
	let iwpriv = fs.access('/usr/sbin/iwpriv') ? '/usr/sbin/iwpriv' : (fs.access('/sbin/iwpriv') ? '/sbin/iwpriv' : null);
	if (mwctl || iwpriv) {
		const WIFI_TEMP_CACHE = '/tmp/maofan-wifi-temp.json';
		let wt_stat = fs.stat(WIFI_TEMP_CACHE);
		let wt_cached = (wt_stat && (now - (wt_stat.mtime ?? 0)) <= 15) ? parse(fs.readfile(WIFI_TEMP_CACHE) ?? '') : null;
		if (type(wt_cached?.temps) == 'array') {
			wifi_temps = wt_cached.temps;
		} else {
			let tools = [];
			if (mwctl) push(tools, mwctl);
			if (iwpriv) push(tools, iwpriv);
			let seen_bands = {};
			for (let r in radios) {
				if (!match(r.device, /^[A-Za-z0-9_.-]{1,24}$/) || seen_bands[r.band])
					continue;
				for (let tool in tools) {
					let out = command(tool + ' ' + r.device + ' stat 2>/dev/null');
					let m = match(out, /CurrentTemperature\s*=\s*(-?\d+)/);
					if (m) {
						let tv = +m[1];
						if (tv > 0 && tv < 150) {
							push(wifi_temps, { band: r.band, temp: tv });
							seen_bands[r.band] = true;
							break;
						}
					}
				}
			}
			let wt_tmp = WIFI_TEMP_CACHE + '.' + self_pid;
			if (fs.writefile(wt_tmp, sprintf('%J', { temps: wifi_temps })))
				fs.rename(wt_tmp, WIFI_TEMP_CACHE);
			else
				try { fs.unlink(wt_tmp); } catch (e) {}
		}
	}
}
let wifi_temp = length(wifi_temps) ? max(...map(wifi_temps, x => x.temp)) : null;

// Network acceleration, TCP congestion control, and FullCone NAT status
function collect_features() {
	let fw_sw = false, fw_hw = false, fw_fc = false;
	cfg.foreach('firewall', 'defaults', (s) => {
		if (s.flow_offloading == '1') fw_sw = true;
		if (s.flow_offloading_hw == '1') fw_hw = true;
		if (s.fullcone == '1' || s.fullcone == '2') fw_fc = true;
	});
	let ta_has_fp = false, ta_fp = '', ta_fo_hw = false, ta_mh_eth = true;
	let ta_has_fc = false, ta_fc = false;
	cfg.foreach('turboacc', 'turboacc', (s) => {
		if (s.fastpath != null && length(trim('' + s.fastpath))) {
			ta_has_fp = true;
			ta_fp = lc(trim('' + s.fastpath));
		}
		if (s.fastpath_fo_hw == '1')
			ta_fo_hw = true;
		if (s.fastpath_mh_eth_hnat == '0')
			ta_mh_eth = false;
		if (s.fullcone != null && length(trim('' + s.fullcone))) {
			ta_has_fc = true;
			let fc_val = trim('' + s.fullcone);
			ta_fc = (fc_val == '1' || fc_val == '2');
		}
	});
	let hnat_hook = lc(trim(fs.readfile('/sys/kernel/debug/hnat/hook_toggle') ?? ''));
	let mtkhnat_cfg = lc(trim('' + (cfg.get('mtkhnat', 'global', 'enable') ?? cfg.get('mtkhnat', 'global', 'enabled') ?? '')));
	let mtkhnat_present = !!(fs.access('/sys/module/mtkhnat') || fs.access('/sys/kernel/debug/hnat'));
	let mtkhnat_uci_on = (mtkhnat_cfg == '1' && mtkhnat_present && hnat_hook != 'disabled');
	let mtk_hnat_on = (hnat_hook == 'enabled') || mtkhnat_uci_on || (ta_fp == 'mediatek_hnat' && ta_mh_eth && hnat_hook != 'disabled');
	let ta_other_hnat = (ta_fp != 'mediatek_hnat' && index(ta_fp, 'hnat') >= 0);
	// Qualcomm IPQ NSS/PPE/ECM hardware acceleration (#54)
	let ecm_loaded = !!fs.access('/sys/module/ecm');
	let nss_uci = lc(trim('' + (cfg.get('nss', 'general', 'enabled') ?? '')));
	let ecm_v4_stop = trim(fs.readfile('/sys/kernel/debug/ecm/front_end_ipv4_stop') ?? '');
	let ecm_v6_stop = trim(fs.readfile('/sys/kernel/debug/ecm/front_end_ipv6_stop') ?? '');
	let ecm_stopped = (ecm_v4_stop == '1' && ecm_v6_stop != '0') || (nss_uci == '0');
	let nss_hw_present = !!(fs.access('/sys/module/qca_nss_drv') || fs.access('/sys/module/qca_nss_ppe') ||
		fs.access('/sys/kernel/debug/ecm/ecm_nss_ipv4') || fs.access('/sys/kernel/debug/ecm/ecm_ppe_ipv4') || nss_uci == '1');
	let nss_on = ecm_loaded && !ecm_stopped && nss_hw_present;
	let ecm_sfe_on = ecm_loaded && !ecm_stopped && !nss_hw_present;

	let offload;
	if (hnat_hook == 'enabled' || mtkhnat_uci_on)
		offload = { enabled: true, mode: 'hw', label: '硬件加速' };
	else if (nss_on)
		offload = { enabled: true, mode: 'hw', label: 'NSS 硬件加速' };
	else if (ta_has_fp && (ta_fp == 'none' || ta_fp == '0' || ta_fp == 'off' || ta_fp == 'disabled'))
		offload = { enabled: false, mode: 'off', label: '未开启加速' };
	else if (fw_hw || mtk_hnat_on || ta_fp == 'hw' || ta_other_hnat || ta_fp == 'flow_offloading_hw' || (ta_fp == 'flow_offloading' && ta_fo_hw))
		offload = { enabled: true, mode: 'hw', label: '硬件加速' };
	else if (ecm_sfe_on || index(ta_fp, 'shortcut_fe') >= 0 || ta_fp == 'sfe' || ta_fp == 'fast_classifier')
		offload = { enabled: true, mode: 'sfe', label: ecm_sfe_on ? 'ECM 加速' : 'SFE 加速' };
	else if (fw_sw || ta_fp == 'flow_offloading' || ta_fp == 'sw')
		offload = { enabled: true, mode: 'sw', label: '软件流量卸载' };
	else
		offload = { enabled: false, mode: 'off', label: '未开启加速' };

	let cca = lc(trim(fs.readfile('/proc/sys/net/ipv4/tcp_congestion_control') ?? ''));
	let congestion = {
		enabled: cca == 'bbr' || cca == 'bbr2' || cca == 'bbr3',
		algo: cca || null,
		label: cca ? (uc(cca) + (index(cca, 'bbr') == 0 ? ' 拥塞控制' : ' 算法')) : null
	};

	// Detect QiuSimons/FlowCone eBPF FullCone NAT (#57)
	let flowcone_cfg_on = false;
	cfg.foreach('flowcone', 'flowcone', (s) => {
		if (s.enable_v4 == '1' || s.enable_v6 == '1' || s.enabled == '1')
			flowcone_cfg_on = true;
	});
	let flowcone_on = flowcone_cfg_on && (fs.access('/var/run/flowcone.dev') || fs.access('/tmp/run/flowcone.dev'));

	// Detect muink/openwrt-einat-ebpf eBPF FullCone NAT (PR #121)
	let einat_on = !!(cfg.get('einat', 'config', 'enabled') == '1' &&
		call('service', 'list', { name: 'einat' })?.einat?.instances?.einat?.running);

	// Detect standalone fullconenat package (e.g. GL.iNet /etc/config/fullconenat)
	let gl_fc = false;
	cfg.foreach('fullconenat', null, (s) => {
		if (s.enable == '1' || s.enabled == '1')
			gl_fc = true;
	});

	// When TurboACC explicitly configures fullcone, follow it instead of stale firewall.@defaults[0].fullcone
	let fullcone = {
		enabled: flowcone_on || einat_on || gl_fc || (ta_has_fc ? ta_fc : fw_fc),
		label: flowcone_on ? 'FlowCone' :
		       einat_on ? 'Einat' : 'FullCone NAT',
		provider: flowcone_on ? 'flowcone' :
		          einat_on ? 'einat' : null
	};

	return { offload, congestion, fullcone };
}
let features = collect_features();

// Fast per-IP active connection counter with 9s atomic cache (#52)
// + HW_OFFLOAD detection. Avoids per-line regex/IPv6 canonicalization on low-spec routers.
const CT_SCAN_CACHE = '/tmp/maofan-ct-scan.json';
let conn_by_ip = {};
let has_hw_offload_flows = false;
let ct_cache_stat = fs.stat(CT_SCAN_CACHE);
let ct_cache = null;
if (ct_cache_stat && (now - (ct_cache_stat.mtime ?? 0)) <= 9)
	ct_cache = parse(fs.readfile(CT_SCAN_CACHE) ?? '');
if (type(ct_cache?.conn_by_ip) == 'object') {
	conn_by_ip = ct_cache.conn_by_ip;
	has_hw_offload_flows = !!ct_cache.hw_flows;
} else {
	let ct_file = fs.open('/proc/net/nf_conntrack', 'r');
	if (ct_file) {
		let line;
		while ((line = ct_file.read('line')) != null && length(line)) {
			if (!has_hw_offload_flows && index(line, '[HW_OFFLOAD]') >= 0)
				has_hw_offload_flows = true;
			let si = index(line, 'src=');
			if (si < 0)
				continue;
			let tail = substr(line, si + 4);
			let sp1 = index(tail, ' ');
			if (sp1 <= 0)
				continue;
			let k1 = substr(tail, 0, sp1);
			let di = index(tail, 'dst=');
			if (di > sp1) {
				let dtail = substr(tail, di + 4);
				let sp2 = index(dtail, ' ');
				let k2 = sp2 > 0 ? substr(dtail, 0, sp2) : trim(dtail);
				if (length(k1))
					conn_by_ip[k1] = (conn_by_ip[k1] ?? 0) + 1;
				if (length(k2) && k2 != k1)
					conn_by_ip[k2] = (conn_by_ip[k2] ?? 0) + 1;
			}
		}
		ct_file.close();
	}
	let ct_tmp = CT_SCAN_CACHE + '.' + self_pid;
	if (fs.writefile(ct_tmp, sprintf('%J', { conn_by_ip: conn_by_ip, hw_flows: has_hw_offload_flows })))
		fs.rename(ct_tmp, CT_SCAN_CACHE);
	else
		try { fs.unlink(ct_tmp); } catch (e) {}
}
if (features?.offload)
	features.offload.hw_flows = has_hw_offload_flows;

// Build verified online clients list:
// 1) All currently associated Wi-Fi stations (iwinfo assoclist) are guaranteed online
// 2) Active IPv4 neighbors (REACHABLE/DELAY/PROBE/PERMANENT) or active non-router IPv6
// 3) Idle IPv4 STALE neighbors only if not previously known as Wi-Fi (or actively passing traffic)
// Pure IPv6 STALE entries (lingering fe80::) are excluded so disconnected devices move to offline immediately.
let online_map = {};
for (let mac in keys(wireless)) {
	let n = neigh_clients[mac];
	online_map[mac] = n ?? {
		mac,
		name: names[mac]?.name ?? mac,
		ip: null,
		ipv6: null,
		device: lan?.l3_device ?? 'br-lan',
		state: 'REACHABLE'
	};
	if (online_map[mac].state == 'STALE')
		online_map[mac].state = 'REACHABLE';
}
for (let mac, n in neigh_clients) {
	if (online_map[mac])
		continue;
	let known_acc = known_map[mac]?.access ?? '';
	let was_wifi = index(known_acc, 'Wi-Fi') >= 0;
	let active_conns = (n.ip ? (conn_by_ip[n.ip] ?? 0) : 0);
	if (n._v4_active || n._v6_active || (n._v4_stale && (!was_wifi || active_conns > 0))) {
		online_map[mac] = n;
	}
}

let client_list = [];
for (let mac, client in online_map) {
	// Fall back to luci-rpc host hints / DHCP leases for IPv4 if neighbor table only had IPv6
	let ip = client.ip;
	if (!ip && type(names[mac]?.ipaddrs) == 'array' && length(names[mac].ipaddrs))
		ip = names[mac].ipaddrs[0];
	if (!ip && dhcp_leases_map[mac]?.ipaddr)
		ip = dhcp_leases_map[mac].ipaddr;
	if (!ip && static_hosts[mac]?.ip)
		ip = static_hosts[mac].ip;
	if (!ip && client.ipv6)
		ip = client.ipv6;

	let cust = custom_devices[mac];
	let orig_name = names[mac]?.name ?? dhcp_leases_map[mac]?.hostname ?? static_hosts[mac]?.name ?? mac;
	let display_name = cust?.name ?? orig_name;
	let w = wireless[mac] ?? null;
	let lease = dhcp_leases_map[mac] ?? null;
	let ccount = 0;
	let seen_cip = {};
	let cand_ips = [];
	if (ip) push(cand_ips, ip);
	if (client.ipv6) push(cand_ips, client.ipv6);
	for (let hi in (names[mac]?.ipaddrs ?? [])) push(cand_ips, hi);
	for (let hi6 in (names[mac]?.ip6addrs ?? [])) push(cand_ips, hi6);
	for (let ci in cand_ips) {
		if (!length(ci))
			continue;
		let keys = [ci];
		if (index(ci, ':') >= 0) {
			let ck = canon_ip(ci);
			if (length(ck) && ck != ci)
				push(keys, ck);
		}
		for (let ck in keys) {
			if (!seen_cip[ck]) {
				seen_cip[ck] = true;
				ccount += (conn_by_ip[ck] ?? 0);
			}
		}
	}

	push(client_list, {
		mac: client.mac,
		name: display_name,
		hostname: orig_name,
		custom_name: cust?.name ?? null,
		custom_access: cust?.access ?? null,
		icon: cust?.icon ?? null,
		ip: ip,
		ipv6: client.ipv6,
		device: client.device,
		state: client.state,
		online: true,
		last_seen: now,
		access: format_custom_access(cust?.access) ?? (w ? ('Wi-Fi · ' + w.band) : '有线／待识别'),
		signal: w?.signal ?? null,
		wireless: w,
		dhcp_expires: lease?.expires ?? null,
		dhcp_static: !!static_hosts[mac],
		conns: ccount
	});
}

// Guard against nlbwmon 32-bit counter wraparound on PPE/NSS hardware offload (#52)
const U32_WRAP = 4294967296;
function clean_u32(bytes, pkts) {
	let b = +bytes || 0;
	let p = +pkts || 0;
	if (p >= U32_WRAP && b >= U32_WRAP && b < p * 40) {
		let w = int(p / U32_WRAP);
		b -= w * U32_WRAP;
		if (b < 0)
			b = b % U32_WRAP;
	}
	return b > 0 ? b : 0;
}

const ACCT_CACHE = '/tmp/maofan-acct-cache.json';
let usage = null;
let acct_stat = fs.stat(ACCT_CACHE);
if (acct_stat && (now - (acct_stat.mtime ?? 0)) <= 15)
	usage = parse(fs.readfile(ACCT_CACHE) ?? '');
if (usage == null) {
	usage = parse(command('/usr/libexec/maofan-run accounting 2>/dev/null'));
	if (usage != null) {
		let acct_tmp = ACCT_CACHE + '.' + self_pid;
		if (fs.writefile(acct_tmp, sprintf('%J', usage)))
			fs.rename(acct_tmp, ACCT_CACHE);
		else
			try { fs.unlink(acct_tmp); } catch (e) {}
	}
}
let totals = {};
if (type(usage?.columns) == 'array') {
	let cols = {};
	for (let i, k in usage.columns)
		cols[k] = +i;
	for (let row in usage.data ?? []) {
		let mac = lc(row[cols.mac] ?? '');
		if (!mac || mac == '00:00:00:00:00:00')
			continue;
		if (!totals[mac])
			totals[mac] = { rx: 0, tx: 0 };
		totals[mac].rx += clean_u32(+row[cols.rx_bytes] || 0, +row[cols.rx_pkts] || 0);
		totals[mac].tx += clean_u32(+row[cols.tx_bytes] || 0, +row[cols.tx_pkts] || 0);
	}
}

function read_str(path) {
	let v = fs.readfile(path);
	return v == null ? null : trim(v);
}

function parse_hex(s) {
	if (type(s) != 'string')
		return 0;
	let m = match(lc(trim(s)), /^0x([0-9a-f]+)$/);
	if (!m)
		return +s || 0;
	let val = 0;
	for (let i = 0; i < length(m[1]); i++) {
		let ch = ord(m[1], i);
		let digit = ch >= 97 ? (ch - 87) : (ch - 48);
		val = val * 16 + digit;
	}
	return val;
}

function read_netdev_port(dev, label, role, media) {
	let carrier = num('/sys/class/net/' + dev + '/carrier');
	let up = carrier == 1;
	let speed = up ? num('/sys/class/net/' + dev + '/speed') : null;
	if (speed != null && speed <= 0)
		speed = null;
	let duplex = up ? read_str('/sys/class/net/' + dev + '/duplex') : null;
	return {
		name: dev,
		label: label,
		role: role,
		media: media || 'rj45',
		up: up,
		speed: speed,
		duplex: duplex
	};
}

function read_switch_links(swname) {
	let links = {};
	if (!match(swname, /^[A-Za-z0-9_.-]{1,32}$/))
		return links;
	let out = command('/sbin/swconfig dev ' + swname + ' show 2>/dev/null');
	if (!out)
		return links;
	let cur = null;
	for (let line in split(out, '\n')) {
		let pm = match(line, /^Port\s+(\d+):/);
		if (pm) {
			cur = +pm[1];
			continue;
		}
		if (cur == null)
			continue;
		let lm = match(line, /link:.*link:(up|down)/);
		if (lm) {
			let up = lm[1] == 'up';
			let sm = match(line, /speed:(\d+)base/);
			let speed = (up && sm) ? +sm[1] : null;
			let duplex = up ? (match(line, /full-duplex/) ? 'full' : (match(line, /half-duplex/) ? 'half' : null)) : null;
			links[cur] = { up, speed, duplex };
		}
	}
	return links;
}

function is_physical_wired_dev(name, switch_cpu_devs) {
	if (type(name) != 'string' || !length(name) || switch_cpu_devs[name])
		return false;
	if (index(name, '.') >= 0 || index(name, ':') >= 0 || !match(name, /^[A-Za-z0-9_-]{1,32}$/))
		return false;
	if (match(lc(name), /^(lo|br-|veth|docker|tun|tap|wg|tailscale|utun|sit|gre|ip6tnl|pppoe|ifb|dummy|mihomo|clash|sing)/))
		return false;
	if (match(lc(name), /^(wlan|phy[0-9]|ra[0-9]|rai[0-9]|rax[0-9]|apcli|wds|wl[0-9]|ath[0-9]|wifi|mesh)/))
		return false;
	let base = '/sys/class/net/' + name;
	let link = fs.readlink(base);
	// Reject virtual netdevs (e.g. veth pair named dheth0 in /sys/devices/virtual/net/, #101)
	if (type(link) == 'string' && index(link, '/devices/virtual/') >= 0)
		return false;
	if (!fs.access(base + '/carrier'))
		return false;
	if (fs.access(base + '/wireless') || fs.access(base + '/phy80211') || fs.access(base + '/dsa'))
		return false;
	let ntype = num(base + '/type');
	if (ntype != null && ntype != 1)
		return false;
	return true;
}

function collect_ports(wans, lan_status, uplink_role, pon_status) {
	let ports = [];
	let seen = {};
	let wan_phys_devs = {};
	let board_cfg = parse(fs.readfile('/etc/board.json'));

	let make_wan_port = (wan_dev, label) => {
		let is_pon = !!match(lc(wan_dev), /^pon[0-9]*$/);
		let p = read_netdev_port(wan_dev, is_pon && label == 'WAN' ? 'PON' : label, 'wan', is_pon ? 'sfp' : 'rj45');
		if (is_pon && pon_status && pon_status.device == wan_dev) {
			if (pon_status.mode_label)
				p.speed_text = pon_status.mode_label;
			if (pon_status.rx_power != null)
				p.pon_rx = pon_status.rx_power;
		}
		return p;
	};

	// Identify switch CPU devices (e.g. eth2) and SFP port masks from board.json
	let switch_cpu_devs = {};
	let sfp_masks = {};
	if (type(board_cfg?.switch) == 'object') {
		for (let sw, swcfg in board_cfg.switch) {
			for (let p in (swcfg?.ports ?? [])) {
				if (type(p?.device) == 'string')
					switch_cpu_devs[p.device] = sw;
			}
		}
	}
	if (type(board_cfg?.led) == 'object') {
		for (let key, led in board_cfg.led) {
			if (led?.type == 'switch' && led?.trigger && led?.port_mask) {
				let lname = lc((key ?? '') + ' ' + (led.name ?? ''));
				if (match(lname, /sfp|fiber|optical/)) {
					sfp_masks[led.trigger] = (sfp_masks[led.trigger] ?? 0) | parse_hex(led.port_mask);
				}
			}
		}
	}

	const CELLULAR_PROTOS = {
		wwan: true,
		qmi: true,
		mbim: true,
		ncm: true,
		modemmanager: true,
		'3g': true,
		gobinet: true
	};

	let is_cellular_wan = (w) => {
		if (w?.cellular)
			return true;
		let pr = lc(trim('' + (w?.proto ?? w?.status?.proto ?? '')));
		if (CELLULAR_PROTOS[pr])
			return true;
		let d = strip_vlan(w?.phys_device ?? w?.status?.device);
		return type(d) == 'string' && !!match(d, /^(wwan|rmnet|qmi|cdc|usb|ccmni)/);
	};

	let resolve_wan_phys = (w) => {
		if (is_cellular_wan(w))
			return null;
		let d = strip_vlan(w?.phys_device ?? w?.status?.device);
		if (!d && w?.name) {
			let uci_dev = cfg.get('network', w.name, 'device') ?? cfg.get('network', w.name, 'ifname');
			if (type(uci_dev) == 'string')
				d = strip_vlan(uci_dev);
		}
		if (type(d) == 'string' && match(d, /^(wwan|rmnet|qmi|cdc|usb|ccmni)/))
			return null;
		return d;
	};

	let cellular_phys_devs = {};
	let mark_cellular_dev = (raw) => {
		let d = strip_vlan(raw);
		if (type(d) == 'string' && length(d))
			cellular_phys_devs[d] = true;
	};
	for (let w in (wans ?? [])) {
		if (is_cellular_wan(w)) {
			mark_cellular_dev(w?.phys_device);
			mark_cellular_dev(w?.status?.device);
			mark_cellular_dev(w?.device);
		}
	}
	cfg.foreach('network', 'interface', (s) => {
		if (CELLULAR_PROTOS[lc(trim('' + (s.proto ?? '')))]) {
			mark_cellular_dev(type(s.device) == 'string' ? s.device : null);
			mark_cellular_dev(type(s.ifname) == 'string' ? s.ifname : null);
		}
	});

	let wan_zone_ifaces = {};
	cfg.foreach('firewall', 'zone', (s) => {
		let zname = lc(trim('' + (s.name ?? '')));
		if (zname == 'wan' || s.masq == '1') {
			let nets = type(s.network) == 'array' ? s.network : (type(s.network) == 'string' ? split(trim(s.network), /\s+/) : []);
			for (let n in nets)
				if (length(n)) wan_zone_ifaces[n] = true;
		}
	});

	// 1. WAN ports (skipped on a bypass router where LAN is the only uplink)
	if (uplink_role != 'lan') {
		for (let w in (wans ?? [])) {
			let wd = resolve_wan_phys(w);
			if (type(wd) == 'string' && length(wd))
				wan_phys_devs[wd] = true;
		}
		cfg.foreach('network', 'interface', (s) => {
			let iname = s['.name'];
			if (!iname || iname == 'loopback' || iname == 'lan')
				return;
			if (!wan_zone_ifaces[iname] && !match(lc(iname), /^wan/))
				return;
			if (CELLULAR_PROTOS[lc(trim('' + (s.proto ?? '')))])
				return;
			let d = strip_vlan(type(s.device) == 'string' ? s.device : (type(s.ifname) == 'string' ? s.ifname : null));
			if (type(d) == 'string' && !match(d, /^(wwan|rmnet|qmi|cdc|usb|ccmni)/) && is_physical_wired_dev(d, switch_cpu_devs))
				wan_phys_devs[d] = true;
		});

		let wired_wans = [];
		for (let w in (wans ?? [])) {
			let wan_dev = resolve_wan_phys(w);
			if (type(wan_dev) == 'string' && !seen[wan_dev] && fs.access('/sys/class/net/' + wan_dev + '/carrier') && !switch_cpu_devs[wan_dev])
				push(wired_wans, { w, dev: wan_dev });
		}
		let wan_count = length(wired_wans);
		for (let item in wired_wans) {
			if (seen[item.dev])
				continue;
			let label = wan_count > 1 ? item.w.label : 'WAN';
			push(ports, make_wan_port(item.dev, label));
			seen[item.dev] = true;
		}
		if (!length(ports)) {
			let fallback_wan = strip_vlan(board_cfg?.network?.wan?.device);
			if (type(fallback_wan) == 'string' && fs.access('/sys/class/net/' + fallback_wan + '/carrier') && !switch_cpu_devs[fallback_wan]) {
				push(ports, make_wan_port(fallback_wan, 'WAN'));
				seen[fallback_wan] = true;
			}
		}
	}
	// Ensure physical PON optical port is shown first even in pure bridge mode
	if (pon_status?.device && !seen[pon_status.device] && fs.access('/sys/class/net/' + pon_status.device + '/carrier')) {
		unshift(ports, make_wan_port(pon_status.device, 'PON'));
		seen[pon_status.device] = true;
		wan_phys_devs[pon_status.device] = true;
	}

	// 2. DSA / bridge / standalone LAN ports (active br-lan/brif + UCI br-lan + sysfs lan*, board.json fallback)
	let dsa_lans = [];
	let add_lan_port = (name) => {
		if (type(name) != 'string' || seen[name] || wan_phys_devs[name] || cellular_phys_devs[name])
			return;
		if (!is_physical_wired_dev(name, switch_cpu_devs))
			return;
		push(dsa_lans, name);
		seen[name] = true;
	};

	let lan_dev = lan_status?.l3_device ?? lan_status?.device ?? 'br-lan';
	if (type(lan_dev) == 'string' && match(lan_dev, /^[A-Za-z0-9_-]{1,32}$/)) {
		if (fs.access('/sys/class/net/' + lan_dev + '/brif')) {
			for (let p in (fs.glob('/sys/class/net/' + lan_dev + '/brif/*') ?? []))
				add_lan_port(split(p, '/')[6]);
		} else {
			add_lan_port(lan_dev);
		}
		cfg.foreach('network', 'device', (s) => {
			if (s.name != lan_dev)
				return;
			let plist = type(s.ports) == 'array' ? s.ports : (type(s.ports) == 'string' ? split(trim(s.ports), /\s+/) : []);
			for (let p in plist)
				add_lan_port(p);
		});
	}

	// Include physical wired ports on standalone / secondary non-br-lan interfaces or bridges (#124)
	cfg.foreach('network', 'interface', (s) => {
		let iname = s['.name'];
		if (!iname || iname == 'loopback' || iname == 'lan')
			return;
		if (wan_zone_ifaces[iname] || match(lc(iname), /^wan/))
			return;
		if (CELLULAR_PROTOS[lc(trim('' + (s.proto ?? '')))])
			return;
		let d = type(s.device) == 'string' ? trim(s.device) : (type(s.ifname) == 'string' ? trim(s.ifname) : '');
		if (!length(d))
			return;
		if (match(d, /^[A-Za-z0-9_-]{1,32}$/) && fs.access('/sys/class/net/' + d + '/brif')) {
			for (let p in (fs.glob('/sys/class/net/' + d + '/brif/*') ?? []))
				add_lan_port(strip_vlan(split(p, '/')[6]));
		} else {
			add_lan_port(strip_vlan(d));
		}
	});

	let has_ext_swconfig = type(board_cfg?.switch) == 'object' && fs.access('/sbin/swconfig');
	for (let path in fs.glob('/sys/class/net/*/carrier') ?? []) {
		let name = split(path, '/')[4];
		if (match(name, /^lan[0-9]+$/))
			add_lan_port(name);
		else if (!has_ext_swconfig && match(name, /^(eth[0-9]+|en[a-z0-9]+)$/))
			add_lan_port(name);
	}

	if (!length(dsa_lans)) {
		for (let p in (board_cfg?.network?.lan?.ports ?? []))
			add_lan_port(p);
	}

	sort(dsa_lans, (a, b) => {
		let na = match(a, /^lan(\d+)$/), nb = match(b, /^lan(\d+)$/);
		if (na && nb)
			return +na[1] - +nb[1];
		if (na && !nb)
			return -1;
		if (!na && nb)
			return 1;
		let ea = match(a, /^eth(\d+)$/), eb = match(b, /^eth(\d+)$/);
		if (ea && eb)
			return +ea[1] - +eb[1];
		return a < b ? -1 : (a > b ? 1 : 0);
	});

	let max_lan_num = 0;
	let used_port_labels = {};
	for (let devname in dsa_lans) {
		let m = match(devname, /^lan(\d+)$/);
		let label = m ? ('LAN' + m[1]) : ('LAN (' + devname + ')');
		if (m && +m[1] > max_lan_num)
			max_lan_num = +m[1];
		used_port_labels[uc(label)] = true;
		push(ports, read_netdev_port(devname, label, 'lan', 'rj45'));
	}

	// 3. External swconfig switch ports (e.g. switch0 ports 1..5)
	if (type(board_cfg?.switch) == 'object' && fs.access('/sbin/swconfig')) {
		let gsw_silk_map = {};
		let gsw_order_idx = 0;
		if (fs.access('/etc/config/eth_ports_config_map')) {
			cfg.foreach('eth_ports_config_map', 'port', (s) => {
				if (lc(trim('' + (s.type ?? ''))) != 'gsw')
					return;
				let sw_name = trim('' + (s.switch ?? ''));
				let pstr = trim('' + (s.port ?? ''));
				let silk = trim('' + (s.silk ?? ''));
				if (!length(sw_name) || !match(pstr, /^\d+$/) || !length(silk))
					return;
				gsw_silk_map[sw_name + ':' + (+pstr)] = {
					silk: silk,
					mode: lc(trim('' + (s.mode ?? ''))),
					order: gsw_order_idx++
				};
				used_port_labels[uc(silk)] = true;
			});
		}
		for (let sw, swcfg in board_cfg.switch) {
			let links = read_switch_links(sw);
			let mask = sfp_masks[sw] ?? 0;
			let sw_ports = [];
			for (let p in (swcfg?.ports ?? [])) {
				if (type(p?.device) == 'string' || p?.num == null)
					continue;
				push(sw_ports, p);
			}
			sort(sw_ports, (a, b) => {
				let sa = gsw_silk_map[sw + ':' + (+a.num)];
				let sb = gsw_silk_map[sw + ':' + (+b.num)];
				if (sa && sb)
					return sa.order - sb.order;
				if (sa && !sb)
					return -1;
				if (!sa && sb)
					return 1;
				return (+a.num) - (+b.num);
			});
			for (let p in sw_ports) {
				let pnum = +p.num;
				let is_sfp = (mask & (1 << pnum)) != 0;
				let sm = gsw_silk_map[sw + ':' + pnum];
				let role = (sm && (sm.mode == 'wan' || sm.mode == 'lan')) ? sm.mode : (p.role == 'wan' ? 'wan' : 'lan');
				let label;
				if (is_sfp) {
					label = 'SFP+';
				} else if (sm) {
					label = sm.silk;
				} else if (role == 'wan') {
					label = 'WAN';
				} else {
					max_lan_num++;
					while (used_port_labels['LAN' + max_lan_num])
						max_lan_num++;
					label = 'LAN' + max_lan_num;
					used_port_labels[label] = true;
				}
				let st = links[pnum] ?? { up: false, speed: null, duplex: null };
				push(ports, {
					name: sw + ':p' + pnum,
					label: label,
					role: role,
					media: is_sfp ? 'sfp' : 'rj45',
					up: !!st.up,
					speed: st.speed,
					duplex: st.duplex
				});
			}
		}
	}

	return ports;
}

let pon_status = collect_pon_status(now, self_pid);
let ports = collect_ports(wan_info.wans, lan, wan_info.role, pon_status);

function collect_usb_ports() {
	let has_cellular_wan = false;
	cfg.foreach('network', 'interface', (s) => {
		let iname = lc(trim('' + (s['.name'] ?? '')));
		let pr = lc(trim('' + (s.proto ?? '')));
		let dev = lc(trim('' + (s.device ?? s.ifname ?? '')));
		if (pr == 'wwan' || pr == 'qmi' || pr == 'mbim' || pr == 'ncm' || pr == 'modemmanager' || pr == '3g' || pr == 'gobinet' ||
		    match(iname, /^(wwan|4g|5g|lte|modem)/) || match(dev, /^(usb4g|wwan|rmnet|qmi|ccmni)/))
			has_cellular_wan = true;
	});
	if (!has_cellular_wan) {
		let bcfg = parse(fs.readfile('/etc/board.json'));
		if (type(bcfg?.network?.wwan) == 'object')
			has_cellular_wan = true;
	}

	let usb_ctrl_key = (hub_path, hub_name) => {
		let link = fs.readlink(hub_path);
		if (type(link) == 'string' && length(link)) {
			let parts = split(link, '/');
			if (length(parts) >= 2) {
				pop(parts);
				return join('/', parts);
			}
		}
		return hub_name;
	};

	let usb_is_cellular_modem = (dev_path, dev_name) => {
		for (let ipath in (fs.glob(dev_path + '/' + dev_name + ':*') ?? [])) {
			let drv = fs.readlink(ipath + '/driver');
			if (type(drv) == 'string' && length(drv)) {
				let dparts = split(drv, '/');
				let dname = lc(dparts[length(dparts) - 1] ?? '');
				if (dname == 'option' || dname == 'qmi_wwan' || dname == 'cdc_mbim' || dname == 'cdc_ncm' ||
				    dname == 'huawei_cdc_ncm' || dname == 'qcserial' || dname == 'gobinet' || dname == 'sierra')
					return true;
			}
			for (let np in (fs.glob(ipath + '/net/*') ?? [])) {
				let nparts = split(np, '/');
				let nname = nparts[length(nparts) - 1] ?? '';
				if (match(nname, /^(wwan|rmnet|qmi|ccmni|usb4g)/))
					return true;
			}
		}
		return false;
	};

	let hubs = [];
	let bus_to_ctrl = {};
	let virtual_buses = {};
	let has_any_ehci = false;
	let raw_attached = [];
	let fixed_on_bus = {};
	let fixed_on_bus_port = {};

	let entries = fs.glob('/sys/bus/usb/devices/*') ?? [];
	// Pass 1: discover real root hubs first so virtual buses (vhci_hcd / dummy_hcd) are excluded
	for (let p in entries) {
		let name = split(p, '/')[5];
		if (!name || index(name, ':') >= 0 || !match(name, /^usb\d+$/))
			continue;
		let cls = read_str(p + '/bDeviceClass');
		if (!cls)
			continue;
		let bus = +substr(name, 3);
		let link = lc(fs.readlink(p) ?? '');
		let prod = lc(read_str(p + '/product') ?? '');
		let mfg = lc(read_str(p + '/manufacturer') ?? '');
		if (index(link, 'vhci_hcd') >= 0 || index(link, 'dummy_hcd') >= 0 ||
		    index(mfg, 'vhci_hcd') >= 0 || index(mfg, 'dummy_hcd') >= 0 ||
		    index(prod, 'virtual host controller') >= 0) {
			virtual_buses[bus] = true;
			continue;
		}
		let spd = num(p + '/speed') ?? 480;
		let mc = num(p + '/maxchild') ?? 1;
		let ckey = usb_ctrl_key(p, name);
		let is_ehci = index(mfg, 'ehci') >= 0 || index(prod, 'ehci') >= 0 || index(link, 'ehci') >= 0;
		let is_ohci_uhci = (spd <= 12) && (index(mfg, 'ohci') >= 0 || index(mfg, 'uhci') >= 0 ||
			index(prod, 'ohci') >= 0 || index(prod, 'uhci') >= 0 ||
			index(link, 'ohci') >= 0 || index(link, 'uhci') >= 0);
		if (is_ehci)
			has_any_ehci = true;
		bus_to_ctrl[bus] = ckey;
		push(hubs, { name, bus, ctrl_key: ckey, speed: spd, maxchild: mc > 0 ? mc : 1, is_ohci_uhci: is_ohci_uhci });
	}
	if (!length(hubs))
		return [];

	// Pass 2: discover attached external peripherals
	for (let p in entries) {
		let name = split(p, '/')[5];
		if (!name || index(name, ':') >= 0 || !match(name, /^\d+-\d+(\.\d+)*$/))
			continue;
		let cls = read_str(p + '/bDeviceClass');
		if (!cls || cls == '09')
			continue;
		let parts = split(name, '-');
		let bus = +parts[0];
		if (virtual_buses[bus])
			continue;
		let port_num = +(split(parts[1], '.')[0]);
		let spd = num(p + '/speed');
		let rem = lc(trim(read_str(p + '/removable') ?? ''));
		let is_cell = usb_is_cellular_modem(p, name);
		// Skip onboard soldered/internal cellular modems (#80, #91) without hiding external USB
		// peripherals on xHCI root hubs that report removable=fixed (#104).
		if (is_cell && (rem == 'fixed' || (rem != 'removable' && has_cellular_wan))) {
			fixed_on_bus[bus] = true;
			fixed_on_bus_port[bus + ':' + port_num] = true;
			continue;
		}
		let prod = read_str(p + '/product');
		let mfg = read_str(p + '/manufacturer');
		let label = prod ? (mfg && index(lc(prod), lc(mfg)) < 0 ? (mfg + ' ' + prod) : prod) : (mfg ?? ('USB 设备 ' + name));
		push(raw_attached, {
			name,
			bus,
			port_num,
			speed: spd ?? 480,
			product: label
		});
	}

	// Group companion USB 2.0 + USB 3.x root hubs ONLY when they share the same physical controller
	let ctrl_order = [];
	let ctrl_map = {};
	for (let h in hubs) {
		let g = ctrl_map[h.ctrl_key];
		if (!g) {
			g = { ctrl_key: h.ctrl_key, max_usb3: 0, max_usb2: 0, has_usb3: false, buses: [], has_fixed: false, is_ohci_uhci: h.is_ohci_uhci };
			ctrl_map[h.ctrl_key] = g;
			push(ctrl_order, g);
		}
		push(g.buses, h.bus);
		if (!h.is_ohci_uhci)
			g.is_ohci_uhci = false;
		if (fixed_on_bus[h.bus])
			g.has_fixed = true;
		if (h.speed >= 5000) {
			g.has_usb3 = true;
			if (h.maxchild > g.max_usb3) g.max_usb3 = h.maxchild;
		} else {
			if (h.maxchild > g.max_usb2) g.max_usb2 = h.maxchild;
		}
	}

	let attached = [];
	let ctrl_has_attached = {};
	for (let a in raw_attached) {
		a.ctrl_key = bus_to_ctrl[a.bus] ?? ('bus' + a.bus);
		ctrl_has_attached[a.ctrl_key] = true;
		push(attached, a);
	}

	// Exclude:
	// 1. Empty 12Mbps OHCI/UHCI companion controllers when EHCI controllers are present (#91)
	// 2. Internal-only USB2 single-port controllers dedicated to an onboard cellular module (#80, #91)
	let active_ctrls = [];
	for (let g in ctrl_order) {
		if (has_any_ehci && g.is_ohci_uhci && !ctrl_has_attached[g.ctrl_key])
			continue;
		if (!g.has_usb3 && g.max_usb2 == 1 && g.has_fixed && !ctrl_has_attached[g.ctrl_key] && length(ctrl_order) > 1)
			continue;
		push(active_ctrls, g);
	}
	if (!length(active_ctrls))
		active_ctrls = ctrl_order;

	let raw_slots = [];
	for (let g in active_ctrls) {
		// When a single xHCI controller exposes fewer SS ports than HS ports (e.g. max_usb3=1,
		// max_usb2=2 on single-jack boards #92), size idle slots by max_usb3 and still expand
		// automatically below if any real peripheral is attached at a higher port_num.
		let sc = g.max_usb3 > 0 ? g.max_usb3 : g.max_usb2;
		for (let a in attached) {
			if (a.ctrl_key == g.ctrl_key && a.port_num > sc)
				sc = a.port_num;
		}
		for (let i = 1; i <= sc; i++) {
			let slot_usb3 = (i <= g.max_usb3);
			let dev_found = null;
			for (let a in attached) {
				if (a.ctrl_key == g.ctrl_key && a.port_num == i) {
					dev_found = a;
					break;
				}
			}
			// Skip extra USB2-only port occupied solely by a fixed onboard module when other slots exist
			if (!dev_found && !slot_usb3 && sc > 1) {
				let is_fixed_slot = false;
				for (let b in g.buses) {
					if (fixed_on_bus_port[b + ':' + i]) {
						is_fixed_slot = true;
						break;
					}
				}
				if (is_fixed_slot)
					continue;
			}
			push(raw_slots, {
				has_usb3: slot_usb3,
				dev: dev_found
			});
		}
	}

	if (length(raw_slots) > 4) {
		let picked = [];
		for (let s in raw_slots) {
			if (s.dev != null && length(picked) < 4)
				push(picked, s);
		}
		for (let s in raw_slots) {
			if (s.dev == null && s.has_usb3 && length(picked) < 4)
				push(picked, s);
		}
		for (let s in raw_slots) {
			if (s.dev == null && !s.has_usb3 && length(picked) < 4)
				push(picked, s);
		}
		raw_slots = picked;
	}

	let total_slots = length(raw_slots);
	let result = [];
	for (let idx = 0; idx < total_slots; idx++) {
		let s = raw_slots[idx];
		let dev_found = s.dev;
		let gen_label = s.has_usb3 ? 'USB 3.0' : 'USB 2.0';
		push(result, {
			name: 'usb' + (idx + 1),
			label: total_slots == 1 ? gen_label : ('USB ' + (idx + 1)),
			role: 'usb',
			media: 'usb',
			up: dev_found != null,
			speed: dev_found ? dev_found.speed : null,
			usb_gen: dev_found ? (dev_found.speed >= 5000 ? 'USB 3.0' : 'USB 2.0') : gen_label,
			product: dev_found ? dev_found.product : null
		});
	}
	return result;
}

let usb_ports = collect_usb_ports();

// Detect nlbwmon accounting cycle label & raw interval for period-safe fallback
let nlbw_period = '本期';
let nlbw_interval_raw = '';
cfg.foreach('nlbwmon', 'nlbwmon', (s) => {
	let iv = trim('' + (s.database_interval ?? ''));
	if (length(iv))
		nlbw_interval_raw = iv;
	if (iv == '1' || match(iv, /^(\d+-\d+-\d+\/1m|\d+)$/))
		nlbw_period = '本月';
	else if (iv == '1d')
		nlbw_period = '今日';
});

// Read 7-day daily ledger from RAM (fallback to flash)
function date_key(ts) {
	let lt = localtime(ts);
	return sprintf('%04d-%02d-%02d', lt.year, lt.mon, lt.mday);
}
let daily_dates = [];
for (let i = 6; i >= 0; i--)
	push(daily_dates, date_key(now - i * 86400));

let daily_days = (type(daily_raw?.days) == 'object') ? daily_raw.days : {};
let today_key = daily_dates[6];
let today_totals = {};
if (type(daily_days[today_key]) == 'object') {
	for (let mac, pair in daily_days[today_key]) {
		if (type(pair) == 'array' && length(pair) >= 2)
			today_totals[mac] = { rx: +pair[0] || 0, tx: +pair[1] || 0 };
	}
}

let daily_by_mac = {};
for (let i = 0; i < length(daily_dates); i++) {
	let dk = daily_dates[i];
	let bucket = daily_days[dk];
	if (type(bucket) != 'object')
		continue;
	for (let mac, pair in bucket) {
		if (type(pair) != 'array' || length(pair) < 2)
			continue;
		if (!daily_by_mac[mac])
			daily_by_mac[mac] = [[0,0],[0,0],[0,0],[0,0],[0,0],[0,0],[0,0]];
		daily_by_mac[mac][i] = [+pair[0] || 0, +pair[1] || 0];
	}
}

// Whole-home traffic stats: 24h hourly (today) + 7-day daily totals
let wan_days_raw = (type(daily_raw?.wan_days) == 'object') ? daily_raw.wan_days : {};
let home_daily = [];
for (let i = 0; i < length(daily_dates); i++) {
	let dk = daily_dates[i];
	let wd = wan_days_raw[dk];
	let rx = 0, tx = 0;
	if (type(wd) == 'array' && length(wd) >= 2 && ((+wd[0] || 0) + (+wd[1] || 0)) > 0) {
		rx = +wd[0] || 0;
		tx = +wd[1] || 0;
	} else if (type(daily_days[dk]) == 'object') {
		for (let mac, pair in daily_days[dk]) {
			if (type(pair) == 'array' && length(pair) >= 2) {
				rx += (+pair[0] || 0);
				tx += (+pair[1] || 0);
			}
		}
	}
	push(home_daily, [rx, tx]);
}

let home_hourly = [];
if (daily_raw?.wan_hourly_day == today_key && type(daily_raw?.wan_hourly) == 'array' && length(daily_raw.wan_hourly) == 24) {
	for (let h = 0; h < 24; h++) {
		let hp = daily_raw.wan_hourly[h];
		push(home_hourly, type(hp) == 'array' && length(hp) >= 2 ? [+hp[0] || 0, +hp[1] || 0] : [0, 0]);
	}
} else {
	for (let h = 0; h < 24; h++)
		push(home_hourly, [0, 0]);
}
let current_hour = localtime(now).hour ?? 0;

// Build offline clients list from known roster + DHCP leases + custom entries + monthly accounting
// Exclude router's own interface MACs / LAN IP so the router never shows up as an offline client.
let self_macs = {};
for (let p in (fs.glob('/sys/class/net/*/address') ?? [])) {
	let a = lc(trim(fs.readfile(p) ?? ''));
	if (match(a, /^[0-9a-f]{2}(:[0-9a-f]{2}){5}$/) && a != '00:00:00:00:00:00')
		self_macs[a] = true;
}
let lan_self_ip = lan['ipv4-address']?.[0]?.address ?? null;

let online_macs = {};
for (let c in client_list)
	online_macs[c.mac] = true;

let offline_candidates = {};
for (let mac in keys(known_map))
	offline_candidates[lc(mac)] = true;
for (let mac in keys(dhcp_leases_map))
	offline_candidates[lc(mac)] = true;
for (let mac in keys(static_hosts))
	offline_candidates[lc(mac)] = true;
for (let mac in keys(custom_devices))
	offline_candidates[lc(mac)] = true;
for (let mac, tot in totals) {
	if (((tot?.rx ?? 0) + (tot?.tx ?? 0)) > 0)
		offline_candidates[lc(mac)] = true;
}
for (let mac, series in daily_by_mac) {
	let sum7 = 0;
	for (let pt in series)
		sum7 += (+pt[0] || 0) + (+pt[1] || 0);
	if (sum7 > 0)
		offline_candidates[lc(mac)] = true;
}

let offline_list = [];
for (let mac in keys(offline_candidates)) {
	if (!match(mac, /^[0-9a-f]{2}(:[0-9a-f]{2}){5}$/) || online_macs[mac] || self_macs[mac])
		continue;
	let known = known_map[mac] ?? {};
	let cust = custom_devices[mac];
	let lease = dhcp_leases_map[mac] ?? null;
	let shost = static_hosts[mac] ?? null;
	let hint = names[mac] ?? null;
	let orig_name = hint?.name ?? lease?.hostname ?? shost?.name ?? known.name ?? mac;
	let display_name = cust?.name ?? orig_name;
	let ip = known.ip ?? lease?.ipaddr ?? shost?.ip ?? (type(hint?.ipaddrs) == 'array' && length(hint.ipaddrs) ? hint.ipaddrs[0] : null);
	if (lan_self_ip && ip == lan_self_ip)
		continue;
	let has_traffic = ((totals[mac]?.rx ?? 0) + (totals[mac]?.tx ?? 0)) > 0 ||
		((today_totals[mac]?.rx ?? 0) + (today_totals[mac]?.tx ?? 0)) > 0;
	if (!has_traffic && daily_by_mac[mac]) {
		for (let pt in daily_by_mac[mac]) {
			if (((+pt[0] || 0) + (+pt[1] || 0)) > 0) {
				has_traffic = true;
				break;
			}
		}
	}
	// Filter out anonymous lingering IPv6-only noise MACs (no IPv4, no name, no traffic, no lease/static/custom)
	if (!ip && display_name == mac && !has_traffic && !lease && !shost && !cust)
		continue;
	let last_seen = (type(known.last_seen) == 'int' || type(known.last_seen) == 'double') ? +known.last_seen : null;
	push(offline_list, {
		mac: mac,
		name: display_name,
		hostname: orig_name,
		custom_name: cust?.name ?? null,
		icon: cust?.icon ?? null,
		ip: ip,
		ipv6: known.ipv6 ?? null,
		device: lan.l3_device ?? 'br-lan',
		state: 'OFFLINE',
		online: false,
		last_seen: last_seen,
		custom_access: cust?.access ?? null,
		access: format_custom_access(cust?.access) ?? known.access ?? '历史记录',
		signal: null,
		wireless: null,
		dhcp_expires: lease?.expires ?? null,
		dhcp_static: !!static_hosts[mac],
		conns: 0
	});
}
sort(offline_list, (a, b) => {
	let la = a.last_seen ?? 0;
	let lb = b.last_seen ?? 0;
	if (la != lb)
		return lb - la;
	let ta = (totals[a.mac]?.rx ?? 0) + (totals[a.mac]?.tx ?? 0);
	let tb = (totals[b.mac]?.rx ?? 0) + (totals[b.mac]?.tx ?? 0);
	return tb - ta;
});

let stun_host = cfg.get('maofan', 'main', 'stun_host') ?? 'stun6.gou.fan';
let raw_nat = parse(fs.readfile('/tmp/maofan-nat.json'));
function match_wan_nat(raw_n, w, shost) {
	if (!raw_n || type(raw_n) != 'object' || !w)
		return null;
	let entry = raw_n.wans?.[w.name];
	if (!entry && !raw_n.wans)
		entry = raw_n;
	if (!entry || type(entry) != 'object')
		return null;
	if (entry.wan_ip != w.ip || entry.device != w.device || entry.server != shost)
		return null;
	return entry;
}

// Read RAM ring-buffer cache from maofan-collector (if running & fresh)
let cache = parse(fs.readfile(HISTORY_PATH));
let cache_valid = false;
if (cache && type(cache) == 'object') {
	let max_stale = (cache.interval ?? 3) * 10;
	if (max_stale < 30)
		max_stale = 30;
	let sig_ok = cache.wan_sig != null ? (cache.wan_sig == wan_info.signature) : (cache.wan == iface);
	if (sig_ok && (now - (cache.updated ?? 0)) <= max_stale)
		cache_valid = true;
}

let rate_cache_valid = cache_valid && (cache.rate_device ?? null) == ctr_res.rate_device;
let cached_rates = null;
if (cache_valid && type(cache.devices) == 'object') {
	cached_rates = {};
	for (let mac, item in cache.devices) {
		if (type(item) == 'object' && (item.rx != null || item.tx != null)) {
			cached_rates[mac] = {
				rx: item.rx,
				tx: item.tx,
				h: type(item.history) == 'array' ? item.history : []
			};
		}
	}
}

let accounting_available = usage != null;
let accounting_source = accounting_available ? 'nlbwmon' : 'none';
if (!accounting_available && (
	(cache_valid && cache.accounting_source == 'conntrack') ||
	(fs.access('/proc/net/nf_conntrack') && trim(fs.readfile('/proc/sys/net/netfilter/nf_conntrack_acct') ?? '') == '1')
)) {
	accounting_available = true;
	accounting_source = 'conntrack';
	nlbw_period = '近 7 天';
	for (let mac, series in daily_by_mac) {
		let rx7 = 0, tx7 = 0;
		for (let pt in series) {
			rx7 += (+pt[0] || 0);
			tx7 += (+pt[1] || 0);
		}
		if (rx7 > 0 || tx7 > 0)
			totals[mac] = { rx: rx7, tx: tx7 };
	}
} else if (accounting_available) {
	// Per-MAC period-safe fallback: only sum daily ledger days that belong to the active nlbwmon
	// accounting period so cross-month (e.g. 1st of month) or 1d cycles never pull prior-period bytes.
	let cycle_start = null;
	let iv = nlbw_interval_raw;
	if (iv == '1d') {
		cycle_start = today_key;
	} else if (iv == '' || iv == '1' || match(iv, /^\d+-\d+-0?1\/1m$/)) {
		cycle_start = substr(today_key, 0, 8) + '01';
	} else {
		let bm = match(iv, /^([1-9]|[12][0-9]|3[01])$/) ?? match(iv, /^\d+-\d+-0?([1-9]|[12][0-9]|3[01])\/1m$/);
		if (bm) {
			let bday = +bm[1];
			let lt_now = localtime(now);
			if (lt_now.mday >= bday) {
				cycle_start = sprintf('%04d-%02d-%02d', lt_now.year, lt_now.mon, bday);
			} else {
				let py = lt_now.mon == 1 ? (lt_now.year - 1) : lt_now.year;
				let pm = lt_now.mon == 1 ? 12 : (lt_now.mon - 1);
				cycle_start = sprintf('%04d-%02d-%02d', py, pm, bday);
			}
		}
	}

	for (let mac, series in daily_by_mac) {
		let cur_rx = totals[mac]?.rx ?? 0;
		let cur_tx = totals[mac]?.tx ?? 0;
		if (cycle_start == null) {
			// Unknown custom period start (e.g. 14d or negative month-end day):
			// only fall back to today's bytes when nlbwmon missed this client (0 bytes), never bleeding prior days.
			if (cur_rx > 0 || cur_tx > 0)
				continue;
			let t0 = today_totals[mac];
			let trx = t0?.rx ?? 0;
			let ttx = t0?.tx ?? 0;
			if (trx > 0 || ttx > 0)
				totals[mac] = { rx: trx, tx: ttx };
		} else {
			let rx_p = 0, tx_p = 0;
			for (let i = 0; i < length(daily_dates); i++) {
				if (daily_dates[i] >= cycle_start && series[i]) {
					rx_p += (+series[i][0] || 0);
					tx_p += (+series[i][1] || 0);
				}
			}
			if (rx_p > cur_rx || tx_p > cur_tx)
				totals[mac] = { rx: rx_p > cur_rx ? rx_p : cur_rx, tx: tx_p > cur_tx ? tx_p : cur_tx };
		}
	}
}

let wans_out = [];
for (let w in wan_info.wans) {
	let wlat = (cache_valid && cache.wan_latencies?.[w.name]?.ip == w.gateway)
		? cache.wan_latencies[w.name].ms
		: ((cache_valid && w.name == iface && cache.gateway_latency_ip == w.gateway) ? cache.gateway_latency_ms : null);
	let wlat_miss = (cache_valid && cache.wan_latencies?.[w.name]?.ip == w.gateway)
		? (cache.wan_latencies[w.name].miss ?? 0)
		: null;
	let wrate = cache_valid ? (cache.wan_rates?.[w.name] ?? null) : null;
	let wnat = match_wan_nat(raw_nat, w, stun_host);
	push(wans_out, {
		name: w.name,
		label: w.label,
		role: w.role,
		bypass: w.bypass,
		cellular: !!w.cellular,
		up: w.up,
		device: w.device,
		phys_device: w.phys_device,
		proto: w.proto,
		metric: w.metric,
		uptime: w.uptime,
		ip: w.ip,
		gateway: w.gateway,
		gateway_latency_ms: wlat,
		gateway_latency_miss: wlat_miss,
		dns: w.dns,
		ipv6: w.ipv6,
		ipv6_addr: w.ipv6_addr,
		ipv6_prefix: w.ipv6_prefix,
		counters: wan_counters[w.name] ?? null,
		rate: wrate,
		nat: wnat
	});
}

let primary_out = null;
for (let wo in wans_out) {
	if (wo.name == iface) {
		primary_out = wo;
		break;
	}
}
let nat = primary_out?.nat ?? null;
if (!nat) {
	for (let wo in wans_out) {
		if (wo.nat) {
			nat = wo.nat;
			break;
		}
	}
}

function clean_board_model(b) {
	let raw = trim('' + (b?.model ?? ''));
	// Strip useless x86 DMI placeholder tokens like "Default string", "To be filled by O.E.M."
	let cleaned = replace(raw, /(Default string|To be filled by O\.E\.M\.|System Product Name|System manufacturer|Not Specified)/ig, '');
	cleaned = trim(replace(cleaned, /\s+/g, ' '));
	if (length(cleaned) >= 2 && !match(cleaned, /^[\s\/.,_-]+$/))
		return cleaned;
	let sys = trim('' + (b?.system ?? ''));
	if (length(sys) >= 2)
		return sys;
	let host = trim('' + (b?.hostname ?? ''));
	return length(host) ? host : (length(raw) ? raw : 'OpenWrt');
}

function detect_screen_settings() {
	let vsz = trim(fs.readfile('/sys/class/graphics/fb0/virtual_size') ?? '');
	let bpp = trim(fs.readfile('/sys/class/graphics/fb0/bits_per_pixel') ?? '');
	if (vsz != '172,320' || bpp != '16')
		return null;
	if (!fs.access('/lib/ld-musl-aarch64.so.1') && !fs.access('/lib64/ld-musl-aarch64.so.1'))
		return null;
	let installed = !!fs.access('/usr/libexec/maofan-screen', 'x');
	if (!installed) {
		return {
			supported: true,
			installed: false,
			enabled: false,
			running: false,
			brightness: 120,
			sleep_sec: 0,
			default_page: 0,
			wifi_qr: true
		};
	}
	let en = (cfg.get('maofan_screen', 'main', 'enabled') ?? '1') != '0';
	let br = int(cfg.get('maofan_screen', 'main', 'brightness') ?? '120') || 120;
	let sl = int(cfg.get('maofan_screen', 'main', 'sleep_sec') ?? '0') || 0;
	let pg = int(cfg.get('maofan_screen', 'main', 'default_page') ?? '0') || 0;
	let qr = (cfg.get('maofan_screen', 'main', 'wifi_qr') ?? '1') != '0';
	if (br < 5) br = 5;
	if (br > 120) br = 120;
	if (sl < 0) sl = 0;
	if (pg < 0 || pg > 3) pg = 0;
	let running = false;
	for (let entry in fs.lsdir('/proc') ?? []) {
		if (match(entry, /^[0-9]+$/) && fs.readlink('/proc/' + entry + '/exe') == '/usr/libexec/maofan-screen') {
			running = true;
			break;
		}
	}
	return {
		supported: true,
		installed: true,
		enabled: en,
		running,
		brightness: br,
		sleep_sec: sl,
		default_page: pg,
		wifi_qr: qr
	};
}

let screen_settings = detect_screen_settings();

let response = {
	time: now,
	uptime: info.uptime,
	board: {
		model: clean_board_model(board),
		release: board.release?.description
	},
	wan: {
		name: iface,
		role: wan_info.role,
		bypass: wan_info.bypass,
		cellular: !!(primary_out?.cellular ?? wan_info.primary?.cellular),
		up: wan_info.total_count > 0 ? wan_info.any_up : null,
		device: primary_out?.device ?? null,
		rate_device: ctr_res.rate_device,
		proto: primary_out?.proto ?? null,
		ip: primary_out?.ip ?? null,
		gateway: primary_out?.gateway ?? null,
		gateway_latency_ms: primary_out?.gateway_latency_ms ?? null,
		dns: primary_out?.dns ?? [],
		ipv6: primary_out?.ipv6 ?? null,
		ipv6_addr: primary_out?.ipv6_addr ?? null,
		ipv6_prefix: primary_out?.ipv6_prefix ?? null,
		online_count: wan_info.online_count,
		total_count: wan_info.total_count,
		multi: wan_info.total_count > 1,
		devices: wan_info.up_devices
	},
	wans: wans_out,
	counters,
	latest_rate: rate_cache_valid ? cache.wan_latest : null,
	cpu: ticks,
	cpu_cores: cpu_cores > 0 ? cpu_cores : null,
	cpu_freq_mhz: cpu_freq_mhz,
	cpu_percent: cache_valid ? cache.cpu_percent : null,
	memory: info.memory,
	storage: info.root ? { bavail: info.root.avail, btotal: info.root.total, frsize: 1024 } : null,
	temperature: cpu_temp,
	temperatures: {
		cpu: cpu_temp,
		wifi: wifi_temp,
		pon: pon_status?.temperature ?? null,
		wifi_details: wifi_temps
	},
	pon: pon_status,
	features,
	connections: {
		count: num('/proc/sys/net/netfilter/nf_conntrack_count'),
		max: num('/proc/sys/net/netfilter/nf_conntrack_max')
	},
	radios,
	clients: client_list,
	offline_clients: offline_list,
	traffic_stats: {
		dates: daily_dates,
		daily: home_daily,
		hourly: home_hourly,
		current_hour: current_hour
	},
	accounting: {
		available: accounting_available,
		source: accounting_source,
		period: nlbw_period,
		interval: cache_valid ? (cache.device_interval ?? 30) : 30,
		updated: cache_valid ? cache.device_updated : null,
		totals,
		today: today_totals,
		daily: {
			dates: daily_dates,
			by_mac: daily_by_mac
		},
		rates: cached_rates
	},
	collector: {
		running: cache_valid,
		interval: cache_valid ? cache.interval : null,
		updated: cache_valid ? cache.updated : null,
		samples: rate_cache_valid ? length(cache.wan_samples ?? []) : 0
	},
	ports,
	usb_ports,
	nat,
	nat_running: fs.access('/tmp/maofan-nat.lock'),
	update: {
		enabled: (cfg.get('maofan', 'main', 'update_check') ?? '1') != '0',
		url: trim(cfg.get('maofan', 'main', 'update_url') ?? '') || 'https://mao.fan/openwrt/theme/latest.json'
	},
	settings: {
		wan: trim('' + (cfg.get('maofan', 'main', 'wan') ?? 'auto')) || 'auto',
		nav_layout: lc(trim('' + (cfg.get('maofan', 'main', 'nav_layout') ?? 'side'))) == 'top' ? 'top' : 'side',
		temp_layout: lc(trim('' + (cfg.get('maofan', 'main', 'temp_layout') ?? 'grid'))) == 'stack' ? 'stack' : 'grid',
		brand_title: trim('' + (cfg.get('maofan', 'main', 'brand_title') ?? '')),
		wallpaper_mode: lc(trim('' + (cfg.get('maofan', 'main', 'wallpaper_mode') ?? 'bing'))) || 'bing',
		update_check: (cfg.get('maofan', 'main', 'update_check') ?? '1') != '0',
		screen: screen_settings,
		interfaces: map(
			filter(wan_info.dump_list ?? [], item => item?.interface && item.interface != 'loopback'),
			item => ({
				name: item.interface,
				up: !!item.up,
				proto: item.proto ?? null,
				device: item.l3_device ?? item.device ?? null
			})
		)
	}
};

if (include_history && cache_valid) {
	response.history = {
		interval: cache.interval,
		wan: rate_cache_valid ? (cache.wan_samples ?? []) : [],
		devices: cache.devices ?? {}
	};
}

print(response, '\n');
