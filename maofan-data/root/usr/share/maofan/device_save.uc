'use strict';
import * as fs from 'fs';
import { cursor } from 'uci';

const ALLOWED_ICONS = {
	'': true,
	auto: true,
	phone: true,
	laptop: true,
	tablet: true,
	tv: true,
	nas: true,
	speaker: true,
	game: true,
	iot: true,
	router: true,
	devices: true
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

let section_id = 'd_' + replace(mac, /:/g, '');
let cfg = cursor();

if (!length(name) && (icon == 'auto' || !length(icon))) {
	cfg.delete('maofan', section_id);
} else {
	cfg.set('maofan', section_id, 'device');
	cfg.set('maofan', section_id, 'mac', mac);
	if (length(name))
		cfg.set('maofan', section_id, 'name', name);
	else
		cfg.delete('maofan', section_id, 'name');
	if (length(icon) && icon != 'auto')
		cfg.set('maofan', section_id, 'icon', icon);
	else
		cfg.delete('maofan', section_id, 'icon');
}

if (!cfg.commit('maofan')) {
	print({ ok: false, error: '保存配置失败' }, '\n');
	exit(0);
}

print({
	ok: true,
	mac,
	name: length(name) ? name : null,
	icon: (length(icon) && icon != 'auto') ? icon : null
}, '\n');
