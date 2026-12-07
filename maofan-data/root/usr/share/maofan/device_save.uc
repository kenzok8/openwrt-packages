'use strict';
import * as fs from 'fs';
import { cursor } from 'uci';

const ALLOWED_ICONS = {
	'': true,
	auto: true,
	phone: true,
	laptop: true,
	desktop: true,
	tablet: true,
	tv: true,
	nas: true,
	speaker: true,
	game: true,
	camera: true,
	printer: true,
	ac: true,
	docker: true,
	iot: true,
	router: true,
	devices: true
};

const ALLOWED_ACCESS = {
	'': true,
	auto: true,
	wired: true,
	wifi: true,
	'2.4g': true,
	'5g': true
};

let req = null;
try {
	if (fs.stdin && !fs.stdin.isatty()) {
		let raw = fs.stdin.read(4096);
		if (raw && length(trim(raw)))
			req = json(raw);
	}
} catch (e) {}

if (type(req) != 'object' || type(req.mac) != 'string') {
	print({ ok: false, error: '缺少有效的 MAC 地址' }, '\n');
	exit(0);
}

let mac = lc(trim(req.mac));
if (!match(mac, /^([0-9a-f]{2}:){5}[0-9a-f]{2}$/)) {
	print({ ok: false, error: 'MAC 地址格式不正确' }, '\n');
	exit(0);
}

let name = type(req.name) == 'string' ? trim(replace(req.name, /[[:cntrl:]]/g, '')) : '';
if (length(name) > 48)
	name = substr(name, 0, 48);

let icon = type(req.icon) == 'string' ? lc(trim(req.icon)) : 'auto';
if (!ALLOWED_ICONS[icon])
	icon = 'auto';

let access = type(req.access) == 'string' ? lc(trim(req.access)) : 'auto';
if (!ALLOWED_ACCESS[access])
	access = 'auto';

let section_id = 'd_' + replace(mac, /:/g, '');
let cfg = cursor();

let has_icon = (length(icon) && icon != 'auto');
let has_access = (length(access) && access != 'auto');

if (!length(name) && !has_icon && !has_access) {
	cfg.delete('maofan', section_id);
} else {
	cfg.set('maofan', section_id, 'device');
	cfg.set('maofan', section_id, 'mac', mac);
	if (length(name))
		cfg.set('maofan', section_id, 'name', name);
	else
		cfg.delete('maofan', section_id, 'name');
	if (has_icon)
		cfg.set('maofan', section_id, 'icon', icon);
	else
		cfg.delete('maofan', section_id, 'icon');
	if (has_access)
		cfg.set('maofan', section_id, 'access', access);
	else
		cfg.delete('maofan', section_id, 'access');
}

if (!cfg.commit('maofan')) {
	print({ ok: false, error: '保存配置失败' }, '\n');
	exit(0);
}

print({
	ok: true,
	mac,
	name: length(name) ? name : null,
	icon: has_icon ? icon : null,
	access: has_access ? access : null
}, '\n');
