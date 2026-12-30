'use strict';
import * as fs from 'fs';

// Optical modem (xPON) status helper for OpenWrt/Airoha ponctl-enabled devices.
// Zero overhead on non-PON routers (exits immediately when no /sys/class/net/pon* exists).

const PON_CACHE_FILE = '/tmp/maofan-pon-cache.json';
const PON_CACHE_TTL = 10;

function run_cmd(cmd) {
	try {
		let p = fs.popen(cmd, 'r');
		if (!p)
			return '';
		let out = p.read(65536) ?? '';
		p.close();
		return out;
	} catch (e) {
		return '';
	}
}

function round_n(v, digits) {
	if (type(v) != 'int' && type(v) != 'double')
		return null;
	if (v != v)
		return null;
	let scale = digits == 2 ? 100.0 : (digits == 1 ? 10.0 : 1.0);
	return int(v * scale + (v >= 0 ? 0.5 : -0.5)) / scale;
}

function log10_n(x) {
	if (type(x) != 'int' && type(x) != 'double')
		return null;
	if (!(x > 0))
		return null;
	x = x * 1.0;
	let e = 0;
	while (x >= 10 && e < 100) { x /= 10.0; e++; }
	while (x < 1 && e > -100) { x *= 10.0; e--; }
	let y = (x - 1.0) / (x + 1.0);
	let y2 = y * y;
	let s = 0, term = y;
	for (let k = 1; k <= 20; k++) {
		s += term / (2 * k - 1);
		term *= y2;
	}
	return e + (2 * s) / 2.302585092994046;
}

function dbm_from_raw(raw) {
	if (type(raw) != 'int' && type(raw) != 'double')
		return null;
	if (!(raw > 0))
		return null;
	return round_n(10.0 * log10_n(raw * 1.0 / 10000.0), 2);
}

function find_pon_device() {
	for (let p in (fs.glob('/sys/class/net/pon*') ?? [])) {
		let name = split(p, '/')[4];
		if (type(name) == 'string' && match(name, /^pon[0-9]*$/))
			return name;
	}
	return null;
}

function find_ponctl_bin() {
	if (fs.access('/usr/sbin/ponctl', 'x')) return '/usr/sbin/ponctl';
	if (fs.access('/usr/bin/ponctl', 'x')) return '/usr/bin/ponctl';
	if (fs.access('/usr/sbin/zte-ponctl', 'x')) return '/usr/sbin/zte-ponctl';
	if (fs.access('/usr/bin/zte-ponctl', 'x')) return '/usr/bin/zte-ponctl';
	return null;
}

function format_pon_mode(raw) {
	let m = lc(trim('' + (raw ?? '')));
	if (!length(m))
		return { mode_label: null, speed_label: null };
	if (m == 'epon-10g-1g')
		return { mode_label: '10G EPON', speed_label: '10G/1G' };
	if (m == 'epon-10g-10g' || m == '10g-epon')
		return { mode_label: '10G EPON', speed_label: '10G' };
	if (m == 'epon-1g' || m == 'epon')
		return { mode_label: '1G EPON', speed_label: '1G' };
	if (index(m, 'xgs') >= 0)
		return { mode_label: '10G XGS-PON', speed_label: '10G' };
	if (index(m, 'xgpon') >= 0 || index(m, 'xg-pon') >= 0)
		return { mode_label: '10G XG-PON', speed_label: '10G/2.5G' };
	if (index(m, 'gpon') >= 0)
		return { mode_label: '2.5G GPON', speed_label: '2.5G' };
	if (index(m, 'epon') >= 0)
		return { mode_label: uc(m), speed_label: 'EPON' };
	return { mode_label: uc(m), speed_label: uc(m) };
}

function read_debugfs_mode(dev) {
	let raw = fs.readfile('/sys/kernel/debug/airoha-xpon-' + dev + '/line');
	if (!raw)
		return null;
	let m = match(raw, /active_mode:\s*([A-Za-z0-9_.-]+)/);
	return m ? m[1] : null;
}

// RTL9617C native PON driver (#107): pon-status JSON + debugfs optical/state/ploam.
// Returns a ponctl-compatible structure, or null when unavailable (zero overhead on other devices).
function read_rtl9617c_status(pon_dev) {
	let optical = fs.readfile('/sys/kernel/debug/rtl9617c-pon/optical') ?? '';
	let state = fs.readfile('/sys/kernel/debug/rtl9617c-pon/state') ?? '';
	let ploam = fs.readfile('/sys/kernel/debug/rtl9617c-pon/ploam') ?? '';
	if (!length(optical) && !length(state))
		return null;

	let ps = null;
	if (fs.access('/usr/sbin/pon-status', 'x')) {
		let raw = run_cmd('/usr/sbin/pon-status 2>/dev/null');
		if (length(trim(raw))) {
			try { ps = json(raw); } catch (e) {}
		}
	}

	let g = function(m) { return m ? m[1] : null; };
	let m_mode = g(match(optical, /mode=([A-Za-z0-9_.:-]+)/)) ?? g(match(state, /mode=([A-Za-z0-9_.:-]+)/));
	let m_rx_los = g(match(optical, /rx_los=([A-Za-z0-9_.:-]+)/));
	let m_absent = g(match(optical, /module_absent=([A-Za-z0-9_.:-]+)/));

	let t_raw = g(match(optical, /temperature_raw=(-?[0-9]+)/));
	let v_raw = g(match(optical, /voltage_raw=([0-9]+)/));
	let b_raw = g(match(optical, /bias_raw=([0-9]+)/));
	let tx_raw = g(match(optical, /tx_power_raw=([0-9]+)/));
	let rx_raw = g(match(optical, /rx_power_raw=([0-9]+)/));

	let carrier = trim(fs.readfile('/sys/class/net/' + (pon_dev || 'pon0') + '/carrier') ?? '') == '1';
	let optical_ok = carrier && m_rx_los == '0' && m_absent == '0';

	let ploam_state = ps?.summary?.ploam_state ?? g(match(ploam, /activation=([A-Za-z0-9_.:-]+)/));
	let hw_state = g(match(state, /ploam_state=([A-Za-z0-9_.:-]+)/));
	let omcc = ps?.summary?.omcc;
	let onu_id = ps?.summary?.onu_id ?? g(match(state, /onu_id=([A-Za-z0-9_.:-]+)/));
	let omci_up = ps?.summary?.pon_omci_link_up === true;
	let registered = (ploam_state == 'O5' || hw_state == '3' || hw_state == '5') &&
		(omcc == null || omcc == 1 || omci_up);

	let to_num = function(s) {
		return (s == null || !match(s, /^-?[0-9]+$/)) ? null : int(s);
	};

	return {
		line: {
			active_mode: m_mode,
			optical_signal: optical_ok
		},
		registration: {
			onu_state: registered ? 'O5' : (optical_ok ? 'O1' : 'O0'),
			llid_valid: onu_id != null && onu_id != '255',
			llid: onu_id != null && onu_id != '255' ? int(onu_id) : null
		},
		frontend: {
			rx_power_dbm: dbm_from_raw(to_num(rx_raw)),
			tx_power_dbm: dbm_from_raw(to_num(tx_raw)),
			temperature_celsius: to_num(t_raw) != null ? round_n(to_num(t_raw) * 1.0 / 256.0, 1) : null,
			voltage_volts: to_num(v_raw) != null ? round_n(to_num(v_raw) * 1.0 / 10000.0, 2) : null,
			tx_bias_ma: to_num(b_raw) != null ? round_n(to_num(b_raw) * 0.002, 1) : null
		}
	};
}

function detect_pon_bridge(pon_dev) {
	if (type(pon_dev) != 'string' || !length(pon_dev))
		return null;
	let prefix = pon_dev + '.';
	for (let brpath in (fs.glob('/sys/class/net/*/brif') ?? [])) {
		let br = split(brpath, '/')[4];
		if (!br || br == 'br-lan')
			continue;
		let has_pon = false;
		let members = [];
		for (let mpath in (fs.glob(brpath + '/*') ?? [])) {
			let mname = split(mpath, '/')[6];
			if (!mname)
				continue;
			if (mname == pon_dev || substr(mname, 0, length(prefix)) == prefix) {
				has_pon = true;
			} else {
				push(members, mname);
			}
		}
		if (has_pon)
			return { bridge: br, members: members };
	}
	return null;
}

function collect_pon_status(now, self_pid) {
	let pon_dev = find_pon_device();
	if (!pon_dev)
		return null;

	let tnow = now ?? time();
	let st = fs.stat(PON_CACHE_FILE);
	if (st && (tnow - (st.mtime ?? 0)) <= PON_CACHE_TTL) {
		let cached_raw = fs.readfile(PON_CACHE_FILE);
		if (cached_raw) {
			try {
				let cached = json(cached_raw);
				if (type(cached) == 'object' && cached.device == pon_dev)
					return cached;
			} catch (e) {}
		}
	}

	let data = read_rtl9617c_status(pon_dev);
	let bin = data ? null : find_ponctl_bin();
	let is_zte = bin && index(bin, 'zte-ponctl') >= 0;
	if (bin) {
		let raw = '';
		if (is_zte)
			raw = run_cmd(bin + ' status-json 2>/dev/null');
		if (!length(trim(raw)))
			raw = run_cmd(bin + (is_zte ? ' status --json' : ' --device ' + pon_dev + ' status --json') + ' 2>/dev/null');
		if (!is_zte && !length(trim(raw)))
			raw = run_cmd(bin + ' status --json 2>/dev/null');
		if (length(trim(raw))) {
			try { data = json(raw); } catch (e) {}
		}
	}

	let line = type(data?.line) == 'object' ? data.line : {};
	let reg = type(data?.registration) == 'object' ? data.registration : {};
	let fe = type(data?.frontend) == 'object' ? data.frontend : {};
	// ZTE zte-ponctl uses a flat optical/driver schema instead of Airoha line/registration/frontend
	if (is_zte && type(data?.optical) == 'object') {
		let d = type(data?.driver) == 'object' ? data.driver : {};
		let o = data.optical;
		line = {
			active_mode: d.mode,
			optical_signal: d.rx_los != null ? (trim('' + d.rx_los) == '0') : null,
			lifecycle: trim('' + (d.service_ready ?? '')) == '1' ? 'operational' : null
		};
		reg = { onu_state: split(trim('' + (d.onu_state ?? '')), ' ')[0] };
		fe = {
			rx_power_dbm: o.rx_power_dbm,
			tx_power_dbm: o.tx_power_dbm,
			temperature_celsius: o.temp_c,
			voltage_volts: o.vcc_v,
			tx_bias_ma: o.tx_bias_ma
		};
	}

	let raw_mode = line.active_mode ?? line.configured_mode ?? read_debugfs_mode(pon_dev);
	let fmt = format_pon_mode(raw_mode);
	let carrier = trim(fs.readfile('/sys/class/net/' + pon_dev + '/carrier') ?? '') == '1';
	let optical_signal = (line.optical_signal != null) ? !!line.optical_signal : carrier;
	let mpcp_ok = lc(trim('' + (reg.mpcp_state ?? ''))) == 'registered';
	let onu_state = uc(trim('' + (reg.onu_state ?? '')));
	let onu_ok = (onu_state == 'O5' || onu_state == 'OPERATION' || onu_state == 'REGISTERED');
	let lifecycle_ok = lc(trim('' + (line.lifecycle ?? ''))) == 'operational';
	let registered = mpcp_ok || onu_ok || (lifecycle_ok && optical_signal);

	let state_label = !optical_signal ? '无光信号' : (registered ? '已注册' : '注册中');
	let br_info = detect_pon_bridge(pon_dev);

	let res = {
		device: pon_dev,
		mode: raw_mode ?? null,
		mode_label: fmt.mode_label,
		speed_label: fmt.speed_label,
		optical_signal: optical_signal,
		registered: registered,
		state_label: state_label,
		rx_power: round_n(fe.rx_power_dbm, 2),
		tx_power: round_n(fe.tx_power_dbm, 2),
		temperature: round_n(fe.temperature_celsius, 1),
		voltage: round_n(fe.voltage_volts, 2),
		tx_bias: round_n(fe.tx_bias_ma, 1),
		llid: reg.llid_valid ? reg.llid : null,
		bridge: br_info?.bridge ?? null
	};

	let tmp = PON_CACHE_FILE + '.' + (self_pid ?? tnow);
	if (fs.writefile(tmp, sprintf('%J', res)))
		fs.rename(tmp, PON_CACHE_FILE);
	else
		try { fs.unlink(tmp); } catch (e) {}

	return res;
}

export { find_pon_device, detect_pon_bridge, collect_pon_status };
