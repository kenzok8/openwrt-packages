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

function find_pon_device() {
	for (let p in (fs.glob('/sys/class/net/pon*') ?? [])) {
		let name = split(p, '/')[4];
		if (type(name) == 'string' && match(name, /^pon[0-9]+$/))
			return name;
	}
	return null;
}

function find_ponctl_bin() {
	if (fs.access('/usr/sbin/ponctl', 'x')) return '/usr/sbin/ponctl';
	if (fs.access('/usr/bin/ponctl', 'x')) return '/usr/bin/ponctl';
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

	let bin = find_ponctl_bin();
	let data = null;
	if (bin) {
		let raw = run_cmd(bin + ' --device ' + pon_dev + ' status --json 2>/dev/null');
		if (!length(trim(raw)))
			raw = run_cmd(bin + ' status --json 2>/dev/null');
		if (length(trim(raw))) {
			try { data = json(raw); } catch (e) {}
		}
	}

	let line = type(data?.line) == 'object' ? data.line : {};
	let reg = type(data?.registration) == 'object' ? data.registration : {};
	let fe = type(data?.frontend) == 'object' ? data.frontend : {};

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
