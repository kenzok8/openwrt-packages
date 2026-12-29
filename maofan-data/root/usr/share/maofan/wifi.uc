'use strict';
import * as fs from 'fs';

// Wireless query helper supporting both rpcd/ubus iwinfo and standalone CLI iwinfo.
// Automatically falls back to CLI on Wi-Fi 7 MLO (mld-*) devices where older
// rpcd-mod-iwinfo crashes with SIGSEGV (Issue #11).

function find_iwinfo_bin() {
	if (fs.access('/usr/bin/iwinfo', 'x')) return '/usr/bin/iwinfo';
	if (fs.access('/sbin/iwinfo', 'x')) return '/sbin/iwinfo';
	if (fs.access('/usr/sbin/iwinfo', 'x')) return '/usr/sbin/iwinfo';
	return null;
}

function run_cmd(cmd) {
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
		if (length(out) > 1048576)
			break;
	}
	p.close();
	return out;
}

function has_mld_interfaces() {
	if (length(fs.glob('/sys/class/net/mld-*') ?? []) > 0)
		return true;
	if (length(fs.glob('/sys/kernel/debug/ieee80211/mld-phy*') ?? []) > 0)
		return true;
	if (length(fs.glob('/sys/class/ieee80211/mld-phy*') ?? []) > 0)
		return true;
	return false;
}

function parse_cli_devices(text) {
	let devs = [];
	let seen = {};
	for (let line in split(text ?? '', '\n')) {
		let m = match(line, /^([A-Za-z0-9_.:-]+)\s+ESSID:/);
		if (m && !seen[m[1]]) {
			seen[m[1]] = true;
			push(devs, m[1]);
		}
	}
	return devs;
}

function parse_cli_info(text) {
	let r = {};
	for (let line in split(text ?? '', '\n')) {
		let essid = match(line, /ESSID:\s*"(.*)"/);
		if (essid) {
			r.ssid = essid[1];
			continue;
		}
		let ap = match(line, /Access Point:\s*([0-9A-Fa-f:]{17})/);
		if (ap) {
			r.bssid = ap[1];
			continue;
		}
		let mode = match(line, /Mode:\s*([A-Za-z0-9_-]+)/);
		if (mode)
			r.mode = mode[1];

		let ch = match(line, /Channel:\s*(\d+)\s*\(([0-9.]+)\s*GHz\)/);
		if (ch) {
			r.channel = +ch[1];
			r.frequency = int(+ch[2] * 1000 + 0.5);
		} else {
			let ch_only = match(line, /Channel:\s*(\d+)/);
			if (ch_only && r.channel == null)
				r.channel = +ch_only[1];
		}

		let htm = match(line, /HT Mode:\s*([A-Za-z0-9_+-]+)/);
		if (htm && htm[1] != 'unknown')
			r.htmode = htm[1];

		let enc = match(line, /Encryption:\s*(.+?)\s*$/);
		if (enc) {
			let desc = trim(enc[1]);
			let is_none = (lc(desc) == 'none' || lc(desc) == 'unknown');
			r.encryption = {
				enabled: !is_none,
				description: desc
			};
		}

		let htmodes = match(line, /HT modes:\s*(.+?)\s*$/);
		if (htmodes)
			r.htmodes = split(trim(htmodes[1]), /\s+/);
	}
	if (!r.htmode && type(r.htmodes) == 'array' && length(r.htmodes))
		r.htmode = r.htmodes[length(r.htmodes) - 1];
	return r;
}

function parse_cli_assoclist(text) {
	if (!text || index(text, 'No station connected') >= 0 || index(text, 'No information') >= 0)
		return [];
	let stations = [];
	let cur = null;

	function parse_rate_line(line) {
		let m = match(line, /(RX|TX):\s+([0-9.]+)\s+M[bB]it\/s(.*)$/);
		if (!m)
			return null;
		let rest = m[3] ?? '';
		let entry = {
			rate: int(+m[2] * 1000 + 0.5)
		};
		let mhz = match(rest, /(\d+)\s*MHz/);
		if (mhz) entry.mhz = +mhz[1];
		let nss = match(rest, /(\d+)\s+spatial\s+streams?/);
		if (nss) entry.nss = +nss[1];
		let up = uc(rest);
		if (index(up, 'EHT') >= 0) entry.eht = true;
		else if (index(up, 'HE-MCS') >= 0 || index(up, ' HE ') >= 0) entry.he = true;
		else if (index(up, 'VHT') >= 0) entry.vht = true;
		else if (index(up, 'MCS') >= 0 || index(up, 'HT') >= 0) entry.ht = true;
		return { dir: lc(m[1]), entry };
	}

	for (let line in split(text, '\n')) {
		let mm = match(line, /^([0-9a-fA-F:]{17})\s+(-?\d+)\s+dBm\s*\/\s*((-?\d+)\s+dBm|unknown)/);
		if (mm) {
			cur = {
				mac: lc(mm[1]),
				signal: +mm[2],
				noise: mm[4] != null && length(mm[4]) ? +mm[4] : null,
				connected_time: null,
				rx: {},
				tx: {}
			};
			push(stations, cur);
			continue;
		}
		if (!cur)
			continue;
		let mld = match(line, /mld\s+addr:\s*([0-9a-fA-F:]{17})/i);
		if (mld) {
			let mmac = lc(mld[1]);
			if (mmac != '00:00:00:00:00:00' && mmac != cur.mac) {
				cur.link_mac = cur.mac;
				cur.mld_mac = mmac;
				cur.mac = mmac;
			}
			continue;
		}
		let parsed = parse_rate_line(line);
		if (parsed)
			cur[parsed.dir] = parsed.entry;
	}
	return stations;
}

function enrich_mld_assoc(bin, dev, assoc) {
	if (!bin || !length(assoc))
		return assoc;
	if (!match(dev, /^ra/) && !fs.access('/sys/module/mt_wifi') && !fs.access('/usr/sbin/mwctl'))
		return assoc;
	let cli_list = parse_cli_assoclist(run_cmd(bin + ' ' + dev + ' assoclist 2>/dev/null'));
	let link_to_mld = {};
	for (let cs in cli_list) {
		if (cs.link_mac && cs.mld_mac)
			link_to_mld[cs.link_mac] = cs.mld_mac;
	}
	if (!length(keys(link_to_mld)))
		return assoc;
	for (let st in assoc) {
		if (!st?.mac)
			continue;
		let lm = lc(st.mac);
		let mm = link_to_mld[lm];
		if (mm) {
			st.link_mac = lm;
			st.mld_mac = mm;
			st.mac = mm;
		}
	}
	return assoc;
}

function parse_hex_flags(s) {
	if (type(s) != 'string')
		return null;
	let t = lc(trim(s));
	if (substr(t, 0, 2) == '0x')
		t = substr(t, 2);
	if (!length(t) || !match(t, /^[0-9a-f]+$/))
		return null;
	let v = 0;
	for (let i = 0; i < length(t); i++) {
		let c = ord(t, i);
		v = v * 16 + (c >= 97 ? (c - 87) : (c - 48));
	}
	return v;
}

function is_netdev_up(dev) {
	let raw = fs.readfile('/sys/class/net/' + dev + '/flags');
	if (raw == null)
		return true; // Unknown/unavailable sysfs flags: keep original query behavior
	let fv = parse_hex_flags(raw);
	return fv == null ? true : ((fv & 1) != 0);
}

function query_wireless(call_fn, cfg_mode) {
	let mode = lc(trim('' + (cfg_mode ?? 'auto')));
	if (mode != 'cli' && mode != 'ubus')
		mode = 'auto';

	let bin = find_iwinfo_bin();
	let use_cli = (mode == 'cli');
	if (mode == 'auto' && has_mld_interfaces() && bin)
		use_cli = true;

	let devices = [];
	if (use_cli && bin) {
		devices = parse_cli_devices(run_cmd(bin + ' 2>/dev/null'));
	} else {
		devices = call_fn('iwinfo', 'devices')?.devices ?? [];
		if (mode == 'auto' && bin) {
			for (let d in devices) {
				if (match(d, /^mld-/)) {
					use_cli = true;
					break;
				}
			}
		}
	}

	let out = [];
	for (let dev in devices) {
		if (type(dev) != 'string' || !match(dev, /^[A-Za-z0-9_.:-]{1,32}$/))
			continue;
		// Skip administratively down wireless interfaces (e.g. idle mtwifi ra1-3/apcli0)
		// to prevent kernel rt28xx_ap_ioctl() interface-is-down log spam (#47).
		if (!is_netdev_up(dev))
			continue;
		let info = {};
		let assoc = [];
		if (use_cli && bin) {
			info = parse_cli_info(run_cmd(bin + ' ' + dev + ' info 2>/dev/null'));
			assoc = parse_cli_assoclist(run_cmd(bin + ' ' + dev + ' assoclist 2>/dev/null'));
		} else {
			info = call_fn('iwinfo', 'info', { device: dev }) ?? {};
			assoc = enrich_mld_assoc(bin, dev, call_fn('iwinfo', 'assoclist', { device: dev })?.results ?? []);
		}
		push(out, { device: dev, info, assoc });
	}
	return { mode: use_cli ? 'cli' : 'ubus', list: out };
}

export { has_mld_interfaces, parse_hex_flags, is_netdev_up, parse_cli_devices, parse_cli_info, parse_cli_assoclist, query_wireless };
