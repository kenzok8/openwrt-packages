'use strict';
import * as fs from 'fs';

const STATE_FILE = '/tmp/maofan-upgrade.json';
const LOG_FILE = '/tmp/maofan-upgrade.log';
const LOCK_PID_FILE = '/tmp/maofan-upgrade.lock/pid';
const UPGRADE_BIN = '/usr/libexec/maofan-upgrade.sh';

function reply(obj) {
	print(obj, '\n');
	exit(0);
}

function pid_alive(pid) {
	let n = +pid;
	if (n != n || n <= 1)
		return false;
	return !!fs.access('/proc/' + n);
}

function read_tail_log(max_lines) {
	let raw = fs.readfile(LOG_FILE);
	if (!raw)
		return '';
	let lines = split(trim(raw), '\n');
	if (length(lines) > max_lines)
		lines = slice(lines, length(lines) - max_lines);
	return join('\n', lines);
}

let action = ARGV[0] ?? 'status';

if (action == 'status') {
	let raw = fs.readfile(STATE_FILE);
	if (!raw) {
		reply({
			ok: true,
			state: 'idle',
			step: 0,
			total: 5,
			percent: 0,
			version: '',
			message: '',
			log: ''
		});
	}
	let st = null;
	try {
		st = json(raw);
	} catch (e) {}
	if (type(st) != 'object') {
		reply({
			ok: true,
			state: 'idle',
			step: 0,
			total: 5,
			percent: 0,
			version: '',
			message: '',
			log: read_tail_log(40)
		});
	}
	if (st.state == 'running') {
		let lpid = trim(fs.readfile(LOCK_PID_FILE) ?? '') || ('' + (st.pid ?? ''));
		if (!pid_alive(lpid)) {
			st.state = 'error';
			st.message = '升级进程已意外中止，请查看日志或改用 SSH 命令升级';
		}
	}
	st.ok = true;
	st.log = read_tail_log(40);
	reply(st);
}

if (action == 'start') {
	let req = {};
	try {
		if (fs.stdin && !fs.stdin.isatty()) {
			let raw = fs.stdin.read(4096);
			if (raw && length(trim(raw)))
				req = json(raw) ?? {};
		}
	} catch (e) {}

	if (!fs.access(UPGRADE_BIN, 'x'))
		reply({ ok: false, error: '未找到升级脚本 /usr/libexec/maofan-upgrade.sh' });

	let existing_pid = trim(fs.readfile(LOCK_PID_FILE) ?? '');
	if (length(existing_pid) && pid_alive(existing_pid))
		reply({ ok: true, started: false, running: true, message: '升级任务正在进行中' });

	let use_mirror = (req.use_mirror !== false);
	let screen_only = (req.screen_only === true || req.screen_only === 1 || req.screen_only === '1');
	let target = (type(req.target) == 'string') ? trim(replace(req.target, /^[vV]/, '')) : '';
	if (length(target) && !match(target, /^[0-9]+\.[0-9]+\.[0-9]+$/))
		reply({ ok: false, error: '目标版本号格式不正确' });

	let args = use_mirror ? '--mirror' : '--direct';
	if (screen_only)
		args += ' --screen-only';
	if (length(target))
		args += " --target '" + target + "'";

	// Run detached from rpcd process group so reloading rpcd never terminates the upgrade
	let launcher = fs.access('/usr/bin/setsid', 'x')
		? '/usr/bin/setsid '
		: (fs.access('/bin/setsid', 'x') ? '/bin/setsid ' : '');

	let cmd = launcher + UPGRADE_BIN + ' ' + args + ' </dev/null >/dev/null 2>&1 &';
	let rc = system(cmd);
	if (rc != 0)
		reply({ ok: false, error: '启动后台升级进程失败' });

	reply({
		ok: true,
		started: true,
		use_mirror: use_mirror,
		target: length(target) ? target : null
	});
}

reply({ ok: false, error: '未知操作' });
