'use strict';
'require view';
'require form';
'require fs';
'require ui';
'require uci';

var TASK_FIELDS = [
	'enabled', 'name', 'run_hour', 'run_minute', 'custom_cron', 'type', 'method', 'url',
	'proxy_mode', 'proxy_url', 'pre_url', 'pre_method', 'pre_data', 'pre_regex',
	'auto_update_cookie', 'headers', 'cookie', 'data', 'match_keyword', 'fail_keyword',
	'match_regex', 'script_cmd', 'script_content'
];
var ALL_NOTIFY = ['pushplus', 'serverchan', 'telegram', 'bark', 'wecom', 'dingtalk', 'feishu', 'gotify', 'ntfy', 'webhook'];
var IGNORED_HDR = { 'content-length': 1, host: 1, authority: 1, 'accept-encoding': 1, connection: 1, priority: 1, dnt: 1, 'upgrade-insecure-requests': 1 };

var PRESET_TEMPLATES = [
	{
		title: '通用 JSON API 签到（带动态时间戳）',
		desc: '常见 POST JSON 接口，支持 {{timestamp}} / {{date}} 动态变量。',
		cfg: { name: '通用 API 签到', run_hour: '08', run_minute: '30', type: 'http', method: 'POST', url: 'https://example.com/api/checkin?t={{timestamp}}', proxy_mode: 'global', headers: 'User-Agent: Mozilla/5.0\nContent-Type: application/json', data: '{"date":"{{date}}","action":"checkin"}', match_keyword: 'success|已签到|"code":0', fail_keyword: '未登录|unauthorized|expired' }
	},
	{
		title: 'Discuz! 论坛两步签到（提取 formhash）',
		desc: '先 GET 提取 formhash 注入 {{token}}，再 POST 签到。',
		cfg: { name: 'Discuz 论坛签到', run_hour: '08', run_minute: '15', type: 'http', method: 'POST', pre_url: 'https://bbs.example.com/plugin.php?id=dsu_paulsign:sign', pre_method: 'GET', pre_regex: 'formhash=([a-zA-Z0-9]+)', url: 'https://bbs.example.com/plugin.php?id=dsu_paulsign:sign&operation=qiandao&infloat=1&inajax=1', proxy_mode: 'direct', headers: 'User-Agent: Mozilla/5.0\nContent-Type: application/x-www-form-urlencoded', data: 'formhash={{token}}&qdxq=kx', match_keyword: '签到成功|已经签到', fail_keyword: '请先登录|未登录' }
	},
	{
		title: 'GLaDOS 自动签到',
		desc: 'POST JSON 签到，默认走全局代理，填入 Cookie 即可。',
		cfg: { name: 'GLaDOS 签到', run_hour: '09', run_minute: '00', type: 'http', method: 'POST', url: 'https://glados.rocks/api/user/checkin', proxy_mode: 'global', headers: 'User-Agent: Mozilla/5.0\nContent-Type: application/json;charset=UTF-8\nOrigin: https://glados.rocks', data: '{"token":"glados.one"}', match_keyword: 'Checkin!|Checkin Repeats', fail_keyword: 'Please Login|expired' }
	},
	{
		title: 'V2EX 每日登录奖励（提取 once）',
		desc: '先访问任务页提取 once 注入 {{token}}，再 GET 领铜币。',
		cfg: { name: 'V2EX 签到', run_hour: '08', run_minute: '45', type: 'http', method: 'GET', pre_url: 'https://www.v2ex.com/mission/daily', pre_method: 'GET', pre_regex: 'once=([0-9]+)', url: 'https://www.v2ex.com/mission/daily/redeem?once={{token}}', proxy_mode: 'global', headers: 'User-Agent: Mozilla/5.0\nReferer: https://www.v2ex.com/mission/daily', match_keyword: '已成功领取|每日登录奖励已领取', fail_keyword: '需要先登录|signin' }
	},
	{
		title: '百度贴吧全关注批量签到（在线脚本）',
		desc: '自动拉取全部关注贴吧并逐个签到，填入 BDUSS 即可运行。',
		cfg: { name: '百度贴吧签到', run_hour: '08', run_minute: '05', type: 'inline', script_content: '#!/bin/sh\nBDUSS="在这里填入你的BDUSS"\ntbs_json=$(curl -sSkL -m 15 -H "Cookie: BDUSS=$BDUSS" "https://tieba.baidu.com/dc/common/tbs")\nprintf \'%s\' "$tbs_json" | grep -q \'"is_login":1\' || { echo "BDUSS无效或已过期"; exit 1; }\ntbs=$(printf \'%s\' "$tbs_json" | jsonfilter -e \'@.tbs\' 2>/dev/null)\nlike_json=$(curl -sSkL -m 20 -H "Cookie: BDUSS=$BDUSS" "https://tieba.baidu.com/mo/q/newmoindex")\nforums=$(printf \'%s\' "$like_json" | jsonfilter -e \'@.data.like_forum[*].forum_name\' 2>/dev/null | awk \'!seen[$0]++\')\n[ -z "$forums" ] && { echo "未获取到关注贴吧"; exit 0; }\ntotal=0; ok=0; skip=0; fail=0; OLD_IFS="$IFS"; IFS=\'\n\'\nfor kw in $forums; do\n  [ -z "$kw" ] && continue; total=$((total+1))\n  sign=$(printf \'kw=%stbs=%stiebaclient!!!\' "$kw" "$tbs" | md5sum | awk \'{print $1}\')\n  res=$(curl -sSk -m 15 -H "Cookie: BDUSS=$BDUSS" --data-urlencode "kw=$kw" --data-urlencode "tbs=$tbs" --data-urlencode "sign=$sign" "https://c.tieba.baidu.com/c/c/forum/sign")\n  if printf \'%s\' "$res" | grep -q \'"error_code":"0"\'; then ok=$((ok+1))\n  elif printf \'%s\' "$res" | grep -q \'"error_code":"160002"\'; then skip=$((skip+1))\n  else fail=$((fail+1)); fi\ndone\nIFS="$OLD_IFS"\necho "贴吧完成: 共${total}个, 新签${ok}, 已签${skip}, 失败${fail}"\n[ "$ok" -eq 0 ] && [ "$skip" -eq 0 ] && [ "$fail" -gt 0 ] && exit 1\nexit 0' }
	},
	{
		title: '米游社原神每日签到（在线脚本）',
		desc: '自动识别原神 UID 并计算动态 DS 签名，填入 user.mihoyo.com Cookie 即可。',
		cfg: { name: '米游社原神签到', run_hour: '08', run_minute: '15', type: 'inline', script_content: '#!/bin/sh\nCOOKIE=\'在这里填入米哈游Cookie\'\nACT_ID="e202311201442471"; APP_VER="2.71.1"; SALT="t0qEgfub6cvueAPgR5m9aQWWVciEer7v"\nUA="Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 miHoYoBBS/2.71.1"\nroles=$(curl -sSk -m 15 -A "$UA" -H "Cookie: $COOKIE" "https://api-takumi.mihoyo.com/binding/api/getUserGameRolesByCookie?game_biz=hk4e_cn")\n[ "$(printf \'%s\' "$roles" | jsonfilter -e \'@.retcode\' 2>/dev/null)" = "0" ] || { echo "获取角色失败(Cookie可能已失效)"; exit 1; }\nuid=$(printf \'%s\' "$roles" | jsonfilter -e \'@.data.list[0].game_uid\' 2>/dev/null)\nregion=$(printf \'%s\' "$roles" | jsonfilter -e \'@.data.list[0].region\' 2>/dev/null)\nnick=$(printf \'%s\' "$roles" | jsonfilter -e \'@.data.list[0].nickname\' 2>/dev/null)\nt=$(date +%s)\nr=$(awk -v s="$((t+$$))" \'BEGIN{srand(s);c="abcdefghijklmnopqrstuvwxyz0123456789";for(i=1;i<=6;i++)o=o substr(c,int(rand()*36)+1,1);print o}\')\nc=$(printf \'salt=%s&t=%s&r=%s\' "$SALT" "$t" "$r" | md5sum | awk \'{print $1}\')\nres=$(curl -sSk -m 15 -X POST -A "$UA" -H "Cookie: $COOKIE" -H "DS: ${t},${r},${c}" -H "x-rpc-app_version: $APP_VER" -H "x-rpc-client_type: 5" -H "x-rpc-signgame: hk4e" -H "Origin: https://act.mihoyo.com" -H "Referer: https://act.mihoyo.com/" -H "Content-Type: application/json" -d "{\\"act_id\\":\\"$ACT_ID\\",\\"region\\":\\"$region\\",\\"uid\\":\\"$uid\\",\\"lang\\":\\"zh-cn\\"}" "https://api-takumi.mihoyo.com/event/luna/sign")\ncode=$(printf \'%s\' "$res" | jsonfilter -e \'@.retcode\' 2>/dev/null)\nif [ "$code" = "0" ] || [ "$code" = "-5003" ]; then echo "原神[$nick/$uid] 签到成功/已签"; exit 0; fi\necho "原神[$nick/$uid] 失败(retcode=$code)"; exit 1' }
	},
	{
		title: '在线 Shell 脚本示例',
		desc: '直接在网页编写自定义 Shell，退出码 0 视为成功。',
		cfg: { name: '自定义在线脚本', run_hour: '07', run_minute: '30', type: 'inline', script_content: '#!/bin/sh\nresp=$(curl -s -m 15 https://httpbin.org/get)\necho "$resp" | grep -q "url" && echo "脚本签到成功" && exit 0\necho "脚本签到失败"\nexit 1' }
	}
];

function isIgnoredHeader(name) {
	var l = name.toLowerCase();
	return l.startsWith(':') || l.startsWith('sec-ch-ua') || l.startsWith('sec-fetch-') || !!IGNORED_HDR[l];
}

function validateCronExpr(expr) {
	if (!expr) return true;
	var s = String(expr).trim();
	if (!s) return true;
	if (/[\r\n;|&`$><"'\\]/.test(s)) return _('Cron 表达式包含非法字符');
	var p = s.split(/\s+/);
	if (p.length !== 5) return _('必须为 5 段 Cron 表达式（分 时 日 月 周），例如 0 8 * * 1-5');
	for (var i = 0; i < 5; i++) if (!/^[0-9*,\/-]+$/.test(p[i])) return _('第 %d 段格式无效: %s').format(i + 1, p[i]);
	return true;
}

function tokenizeArgs(cmdStr) {
	var tokens = [], cur = '', inS = false, inD = false, esc = false;
	var cleaned = cmdStr.replace(/[\\\^`][\r\n]+/g, ' ');
	if (/\^["&%|<>^]/.test(cleaned)) cleaned = cleaned.replace(/\^([&%|<>^"])/g, '$1');
	for (var i = 0; i < cleaned.length; i++) {
		var ch = cleaned[i];
		if (esc) { cur += ch; esc = false; continue; }
		if (ch === '\\' && !inS) { esc = true; continue; }
		if (ch === "'" && !inD) { inS = !inS; continue; }
		if (ch === '"' && !inS) { inD = !inD; continue; }
		if (/\s/.test(ch) && !inS && !inD) { if (cur) { tokens.push(cur); cur = ''; } continue; }
		cur += ch;
	}
	if (cur) tokens.push(cur);
	return tokens;
}

function parseRawHttp(rawText) {
	var t = rawText.trim(), nl = t.indexOf('\n');
	if (nl === -1) return null;
	var m = t.substring(0, nl).trim().match(/^(GET|POST|PUT|DELETE|PATCH|HEAD|OPTIONS)\s+([^\s]+)\s+HTTP\/[0-9.]+/i);
	if (!m) return null;
	var parts = t.substring(nl + 1).split(/\r?\n\r?\n/), headers = [], cookie = '', host = '';
	(parts[0] || '').split(/\r?\n/).forEach(function(line) {
		var idx = line.indexOf(':');
		if (idx <= 0) return;
		var k = line.substring(0, idx).trim(), v = line.substring(idx + 1).trim(), kl = k.toLowerCase();
		if (kl === 'host') host = v;
		else if (kl === 'cookie') cookie = v;
		else if (!isIgnoredHeader(k)) headers.push(k + ': ' + v);
	});
	var url = m[2];
	if (!/^https?:\/\//i.test(url)) url = 'https://' + (host || 'example.com') + url;
	return { method: m[1].toUpperCase(), url: url, headers: headers, cookie: cookie, data: parts.length > 1 ? parts.slice(1).join('\n\n').trim() : '' };
}

function parseCurl(rawText) {
	var raw = rawText.trim(), httpRes = parseRawHttp(raw);
	if (httpRes) return httpRes;
	var ci = raw.indexOf('curl');
	if (ci !== -1) raw = raw.substring(ci);
	var tokens = tokenizeArgs(raw), method = '', forceGet = false, url = '', headers = [], cookie = '', data = '', hasCT = false;
	function addHdr(s) {
		var idx = s ? s.indexOf(':') : -1;
		if (idx <= 0) return;
		var k = s.substring(0, idx).trim(), v = s.substring(idx + 1).trim(), kl = k.toLowerCase();
		if (kl === 'cookie') cookie = v;
		else if (!isIgnoredHeader(k)) { if (kl === 'content-type') hasCT = true; headers.push(k + ': ' + v); }
	}
	for (var i = 0; i < tokens.length; i++) {
		var tk = tokens[i];
		if (tk === 'curl' || tk === 'curl.exe') continue;
		if (tk === '-G' || tk === '--get') { forceGet = true; continue; }
		if (tk === '-X' || tk === '--request') { if (i + 1 < tokens.length) method = tokens[++i].toUpperCase(); continue; }
		if (tk.startsWith('-X') && tk.length > 2) { method = tk.substring(2).toUpperCase(); continue; }
		if (tk === '-H' || tk === '--header') { if (i + 1 < tokens.length) addHdr(tokens[++i]); continue; }
		if (tk.startsWith('-H') && tk.length > 2) { addHdr(tk.substring(2)); continue; }
		if (tk === '-b' || tk === '--cookie') { if (i + 1 < tokens.length) cookie = tokens[++i]; continue; }
		if (tk.startsWith('-b') && tk.length > 2) { cookie = tk.substring(2); continue; }
		if (tk === '--json' && i + 1 < tokens.length) {
			data += tokens[++i];
			if (!hasCT) { headers.push('Content-Type: application/json'); hasCT = true; }
			if (!method) method = 'POST';
			continue;
		}
		if (/^(--data(-(raw|binary|ascii|urlencode))?|-d)$/.test(tk) && i + 1 < tokens.length) {
			var d = tokens[++i]; data = data ? (data + '&' + d) : d; continue;
		}
		if (tk.startsWith('-d') && tk.length > 2) { var d2 = tk.substring(2); data = data ? (data + '&' + d2) : d2; continue; }
		if (tk === '--url' && i + 1 < tokens.length) { url = tokens[++i]; continue; }
		if (!tk.startsWith('-') && !url && (/^https?:\/\//i.test(tk) || tk.indexOf('.') !== -1)) url = tk;
	}
	method = forceGet ? 'GET' : (method || (data ? 'POST' : 'GET'));
	if (url && !/^https?:\/\//i.test(url)) url = 'https://' + url;
	return { method: method, url: url, headers: headers, cookie: cookie, data: data };
}

function suggestTaskName(urlStr) {
	if (!urlStr) return '导入任务';
	try {
		var host = new URL(urlStr).hostname.toLowerCase();
		var m = [['baidu.com','百度贴吧签到'],['tieba','百度贴吧签到'],['bilibili.com','哔哩哔哩签到'],['jd.com','京东签到'],['aliyun.com','阿里云盘签到'],['v2ex.com','V2EX 签到'],['smzdm.com','什么值得买签到'],['glados','GLaDOS 签到'],['right.com.cn','恩山论坛签到'],['mihoyo.com','米游社签到'],['github.com','GitHub 任务']];
		for (var i = 0; i < m.length; i++) if (host.indexOf(m[i][0]) !== -1) return m[i][1];
		var p = host.split('.');
		return (p.length >= 2 ? p[p.length - 2] : host) + ' 签到';
	} catch (e) { return '导入任务'; }
}

function parseStatusText(raw) {
	var map = {};
	(raw || '').split(/\r?\n/).forEach(function(line) {
		var p = line.trim().split('|');
		if (p.length >= 3) map[p[0]] = { status: p[1], time: p[2], streak: p.length >= 4 ? (parseInt(p[3], 10) || 0) : 0 };
	});
	return map;
}

function formatStatusEl(e) {
	if (!e) return E('span', { style: 'color:#888;' }, ['-']);
	var st = { ok: [_('成功'), '#15803d'], expired: [_('Cookie 失效'), '#b45309'], fail: [_('失败'), '#b91c1c'] }[e.status] || [e.status, '#666'];
	var ex = (e.status !== 'ok' && e.streak > 1) ? (' · 连续' + e.streak + '次') : '';
	return E('span', { style: 'color:' + st[1] + ';white-space:nowrap;' }, [st[0] + ' (' + e.time + ex + ')']);
}

function readLog() {
	var fallback = function() {
		return fs.exec('/usr/share/autosign/autosign.sh', ['readlog']).then(function(r) { return (r && r.stdout) || ''; }).catch(function() { return ''; });
	};
	return fs.read('/var/log/autosign.log').then(function(c) { return (c && c.trim()) ? c : fallback(); }).catch(fallback);
}

function fmtErr(res) {
	if (!res) return '';
	var d = (res.stderr || res.stdout || '').trim();
	return ' (exit=' + res.code + (d ? ', ' + (d.length > 200 ? d.substring(0, 200) + '...' : d) : '') + ')';
}

function downloadBlob(name, text, mime) {
	var u = URL.createObjectURL(new Blob([text], { type: mime })), a = document.createElement('a');
	a.href = u; a.download = name; document.body.appendChild(a); a.click();
	setTimeout(function() { document.body.removeChild(a); URL.revokeObjectURL(u); }, 200);
}

function fillTimeOpts(opt, count, unit) {
	for (var i = 0; i < count; i++) { var v = (i < 10 ? '0' : '') + i; opt.value(v, v + ' ' + unit); }
}

function depNotify(opt) {
	ALL_NOTIFY.forEach(function(t) { opt.depends('notify_type', t); });
	return opt;
}

return view.extend({
	load: function() {
		return Promise.all([uci.load('autosign'), readLog(), fs.read('/tmp/autosign_status.txt').catch(function() { return ''; })]);
	},

	render: function(data) {
		var rawLogText = data[1] || '', statusMap = parseStatusText(data[2]), statusCells = {};
		var m = new form.Map('autosign', _('定时签到'), _('轻量级 OpenWrt 自动签到插件，支持两步签到、自动续期 Cookie、动态变量、代理与多渠道日报。'));

		var healthBar = E('div', { style: 'display:flex;gap:10px;flex-wrap:wrap;margin:6px 0 10px;font-size:12px;' });
		var renderHealth = function() {
			var secs = uci.sections('autosign', 'task'), en = 0, ok = 0, bad = 0;
			secs.forEach(function(s) {
				if (s.enabled === '1') en++;
				var st = statusMap[s['.name']];
				if (st) { if (st.status === 'ok') ok++; else bad++; }
			});
			var pill = function(t, bg, fg) { return E('span', { style: 'padding:3px 10px;border-radius:12px;background:' + bg + ';color:' + fg + ';font-weight:500;' }, [t]); };
			healthBar.innerHTML = '';
			healthBar.appendChild(pill(_('总任务: %d').format(secs.length), 'rgba(125,125,125,.12)', 'inherit'));
			healthBar.appendChild(pill(_('已启用: %d').format(en), 'rgba(37,99,235,.12)', '#2563eb'));
			healthBar.appendChild(pill(_('最近成功: %d').format(ok), 'rgba(21,128,61,.12)', '#15803d'));
			healthBar.appendChild(pill(_('最近异常: %d').format(bad), bad ? 'rgba(185,28,28,.15)' : 'rgba(125,125,125,.12)', bad ? '#b91c1c' : '#888'));
		};
		renderHealth();

		var logTaskSel = E('select', { class: 'cbi-input-select', style: 'width:auto;min-width:130px;margin-right:8px;' });
		var logKwIn = E('input', { type: 'text', class: 'cbi-input-text', style: 'width:180px;margin-right:8px;', placeholder: _('搜索日志关键词...') });
		var logErrChk = E('input', { type: 'checkbox', style: 'margin-right:4px;' });
		logTaskSel.appendChild(E('option', { value: '' }, [_('全部任务')]));
		uci.sections('autosign', 'task').forEach(function(s) {
			var nm = s.name || s['.name'];
			logTaskSel.appendChild(E('option', { value: nm }, [nm]));
		});

		var logBox = E('pre', { id: 'autosign_log_view', style: 'background:#1e1e1e;color:#d4d4d4;padding:12px;border-radius:4px;font-family:monospace;font-size:12px;line-height:1.5;max-height:420px;overflow-y:auto;white-space:pre-wrap;word-break:break-all;' });
		var renderLog = function() {
			if (!rawLogText.trim()) { logBox.textContent = '暂无日志。'; return; }
			var ts = logTaskSel.value, kw = logKwIn.value.trim().toLowerCase(), oe = logErrChk.checked;
			var out = rawLogText.split(/\r?\n/).filter(function(l) {
				if (!l) return false;
				if (ts && l.indexOf('[' + ts + ']') === -1) return false;
				if (kw && l.toLowerCase().indexOf(kw) === -1) return false;
				if (oe && !/(失败|失效|异常|错误|未通过|跳过|警告|熔断)/.test(l)) return false;
				return true;
			});
			logBox.textContent = out.length ? out.join('\n') : '（无匹配日志）';
			logBox.scrollTop = logBox.scrollHeight;
		};
		renderLog();
		logTaskSel.addEventListener('change', renderLog);
		logKwIn.addEventListener('input', renderLog);
		logErrChk.addEventListener('change', renderLog);

		var refreshAll = function() {
			return Promise.all([readLog(), fs.read('/tmp/autosign_status.txt').catch(function() { return ''; })]).then(function(r) {
				rawLogText = r[0] || ''; renderLog();
				statusMap = parseStatusText(r[1]); renderHealth();
				Object.keys(statusCells).forEach(function(sid) {
					var c = statusCells[sid];
					if (c) { c.innerHTML = ''; c.appendChild(formatStatusEl(statusMap[sid])); }
				});
			});
		};

		var saveFormFirst = function() { return m.save ? Promise.resolve(m.save()).catch(function() { return true; }) : Promise.resolve(); };
		var cancelBtn = function(label) { return E('button', { class: 'cbi-button cbi-button-neutral', click: function(ev) { ev.preventDefault(); ui.hideModal(); } }, [label || _('取消')]); };

		// 基本设置
		var s_gen = m.section(form.NamedSection, 'global', 'autosign', _('基本设置'));
		s_gen.anonymous = true; s_gen.addremove = false;
		var o;
		o = s_gen.option(form.Flag, 'enabled', _('启用'), _('开启后将已启用的任务写入 cron 定时执行。')); o.rmempty = false;
		o = s_gen.option(form.Value, 'random_delay', _('随机延迟 (秒)'), _('到点后随机等待 0 ~ N 秒再执行，填 0 不延迟。')); o.datatype = 'range(0, 3600)'; o.placeholder = o.default = '0';
		o = s_gen.option(form.Value, 'retry_count', _('失败重试次数'), _('HTTP 请求失败时的最大尝试次数（手动测试固定 1 次防超时）。')); o.datatype = 'range(1, 10)'; o.placeholder = o.default = '3';
		o = s_gen.option(form.Value, 'retry_interval', _('重试间隔 (秒)'), _('两次重试之间的等待时间。')); o.datatype = 'range(1, 600)'; o.placeholder = o.default = '60';
		o = s_gen.option(form.Value, 'max_fail_disable', _('连续失败自动暂停'), _('定时任务连续失败 N 次后自动停用并告警；填 0 不启用。')); o.datatype = 'range(0, 30)'; o.placeholder = o.default = '0';
		o = s_gen.option(form.Value, 'global_proxy', _('全局代理'), _('应用于「跟随全局代理」的 HTTP 任务及未配反代的 Telegram，如 <code>http://127.0.0.1:7890</code> 或 <code>socks5h://127.0.0.1:1080</code>。')); o.placeholder = '留空表示直连';

		// 任务列表
		var s_tasks = m.section(form.GridSection, 'task', _('任务列表'), _('支持每天定时或自定义 Cron，点击编辑可配置两步签到、自动续期 Cookie、动态变量与脚本。'));
		s_tasks.addremove = s_tasks.anonymous = s_tasks.sortable = true;

		var cloneTask = function(sid) {
			var nm = (uci.get('autosign', sid, 'name') || sid) + ' (副本)';
			saveFormFirst().then(function() {
				var nsid = uci.add('autosign', 'task');
				TASK_FIELDS.forEach(function(f) { var v = uci.get('autosign', sid, f); if (v !== undefined && v !== null && v !== '') uci.set('autosign', nsid, f, v); });
				uci.set('autosign', nsid, 'name', nm);
				return uci.save();
			}).then(function() {
				ui.addNotification(null, E('p', _('已复制任务「%s」，请核对后保存并应用。').format(nm)), 'info');
				window.location.reload();
			}).catch(function(e) { ui.addNotification(null, E('p', _('复制失败: ') + (e.message || e)), 'error'); });
		};

		var showTemplateModal = function() {
			var cards = PRESET_TEMPLATES.map(function(tpl) {
				return E('div', { style: 'display:flex;justify-content:space-between;align-items:center;gap:12px;padding:10px 12px;margin-bottom:8px;border:1px solid rgba(125,125,125,.25);border-radius:4px;' }, [
					E('div', {}, [E('div', { style: 'font-weight:bold;margin-bottom:2px;' }, [tpl.title]), E('div', { style: 'font-size:12px;color:#888;' }, [tpl.desc])]),
					E('button', {
						class: 'cbi-button cbi-button-action', style: 'flex-shrink:0;',
						click: function(ev) {
							ev.preventDefault();
							saveFormFirst().then(function() {
								var sid = uci.add('autosign', 'task'); uci.set('autosign', sid, 'enabled', '1');
								Object.keys(tpl.cfg).forEach(function(k) { uci.set('autosign', sid, k, tpl.cfg[k]); });
								return uci.save();
							}).then(function() {
								ui.hideModal();
								ui.addNotification(null, E('p', _('已套用模板「%s」，请编辑填入 Cookie 后保存并应用。').format(tpl.cfg.name)), 'info');
								window.location.reload();
							}).catch(function(e) { ui.addNotification(null, E('p', _('添加失败: ') + (e.message || e)), 'error'); });
						}
					}, [_('套用')])
				]);
			});
			ui.showModal(_('选择预设模板'), [E('div', { style: 'font-size:13px;' }, cards.concat([E('div', { style: 'text-align:right;margin-top:10px;' }, [cancelBtn(_('关闭'))])]))]);
		};

		var showExportModal = function() {
			var chk = E('input', { type: 'checkbox', checked: true, style: 'margin-right:6px;' });
			ui.showModal(_('导出任务配置'), [E('div', { style: 'font-size:13px;line-height:1.6;' }, [
				E('p', { style: 'margin:0 0 10px;' }, [_('将当前已保存的所有任务导出为 JSON 文件，便于刷机或迁移设备。')]),
				E('label', { style: 'display:flex;align-items:center;cursor:pointer;margin-bottom:14px;' }, [chk, _('脱敏导出（清空所有任务的 Cookie 字段）')]),
				E('div', { style: 'text-align:right;' }, [
					cancelBtn(),
					E('button', {
						class: 'cbi-button cbi-button-action', style: 'margin-left:8px;',
						click: function(ev) {
							ev.preventDefault();
							var tasks = uci.sections('autosign', 'task').map(function(sec) {
								var it = {};
								TASK_FIELDS.forEach(function(f) { if (sec[f] !== undefined && sec[f] !== '') it[f] = (chk.checked && f === 'cookie') ? '' : sec[f]; });
								return it;
							});
							var d = new Date(), pad = function(n) { return (n < 10 ? '0' : '') + n; };
							downloadBlob('autosign-tasks-' + d.getFullYear() + pad(d.getMonth() + 1) + pad(d.getDate()) + '.json', JSON.stringify({ version: '1.4.0', exported_at: d.toISOString(), tasks: tasks }, null, 2), 'application/json;charset=utf-8');
							ui.hideModal();
							ui.addNotification(null, E('p', _('已导出 %d 个任务。').format(tasks.length)), 'info');
						}
					}, [_('下载 JSON')])
				])
			])]);
		};

		var showJsonImportModal = function() {
			var fi = E('input', { type: 'file', accept: '.json,application/json', style: 'margin-bottom:10px;' });
			var ta = E('textarea', { class: 'cbi-input-textarea', spellcheck: 'false', style: 'width:100%;min-height:150px;font-family:monospace;font-size:12px;padding:8px;box-sizing:border-box;resize:vertical;', placeholder: _('选择 JSON 文件或直接粘贴导出的 JSON...') });
			var tip = E('div', { style: 'margin-top:8px;font-size:13px;color:#888;' }, [_('等待输入 JSON 配置。')]);
			var list = null, btn = E('button', { class: 'cbi-button cbi-button-action', disabled: true, style: 'margin-left:8px;' }, [_('导入任务')]);
			var parse = function() {
				var txt = ta.value.trim(); list = null; btn.disabled = true;
				if (!txt) { tip.style.color = '#888'; tip.textContent = _('等待输入 JSON 配置。'); return; }
				try {
					var o = JSON.parse(txt), arr = Array.isArray(o) ? o : (o && Array.isArray(o.tasks) ? o.tasks : null);
					if (!arr || !arr.length) { tip.style.color = '#c9302c'; tip.textContent = _('未找到有效的 tasks 数组。'); return; }
					list = arr; tip.style.color = '#15803d'; tip.textContent = _('已识别 %d 个任务，点击导入将追加到当前列表。').format(arr.length); btn.disabled = false;
				} catch (e) { tip.style.color = '#c9302c'; tip.textContent = _('JSON 解析失败: ') + e.message; }
			};
			fi.addEventListener('change', function() { var f = fi.files && fi.files[0]; if (!f) return; var r = new FileReader(); r.onload = function(e) { ta.value = e.target.result || ''; parse(); }; r.readAsText(f); });
			ta.addEventListener('input', parse);
			btn.addEventListener('click', function(ev) {
				ev.preventDefault(); if (!list) return;
				ui.showModal(_('正在导入'), [E('p', { class: 'spinning' }, _('正在写入配置...'))]);
				saveFormFirst().then(function() {
					list.forEach(function(it) {
						if (!it || typeof it !== 'object') return;
						var sid = uci.add('autosign', 'task');
						TASK_FIELDS.forEach(function(f) { if (it[f] !== undefined && it[f] !== null && it[f] !== '') uci.set('autosign', sid, f, String(it[f])); });
						if (!it.name) uci.set('autosign', sid, 'name', '导入任务');
						if (!it.type) uci.set('autosign', sid, 'type', 'http');
						if (it.enabled === undefined) uci.set('autosign', sid, 'enabled', '1');
					});
					return uci.save();
				}).then(function() {
					ui.hideModal();
					ui.addNotification(null, E('p', _('已导入 %d 个任务，请核对后保存并应用。').format(list.length)), 'info');
					window.location.reload();
				}).catch(function(e) { ui.hideModal(); ui.addNotification(null, E('p', _('导入失败: ') + (e.message || e)), 'error'); });
			});
			ui.showModal(_('导入任务配置 (JSON)'), [E('div', { style: 'font-size:13px;' }, [E('div', { style: 'margin-bottom:8px;' }, [fi]), ta, tip, E('div', { style: 'text-align:right;margin-top:14px;' }, [cancelBtn(), btn])])]);
		};

		var showImportModal = function() {
			var ta = E('textarea', { class: 'cbi-input-textarea', spellcheck: 'false', style: 'width:100%;min-height:140px;font-family:monospace;font-size:12px;line-height:1.4;padding:8px;box-sizing:border-box;resize:vertical;', placeholder: "粘贴浏览器复制的 cURL 或原始 HTTP 报文..." });
			var inName = E('input', { type: 'text', class: 'cbi-input-text', style: 'width:100%;', placeholder: _('留空按域名自动命名') });
			var selH = E('select', { class: 'cbi-input-select', style: 'width:100px;margin-right:8px;' });
			var selM = E('select', { class: 'cbi-input-select', style: 'width:100px;' });
			for (var h = 0; h < 24; h++) { var hs = (h < 10 ? '0' : '') + h; selH.appendChild(E('option', { value: hs, selected: hs === '08' ? true : null }, [hs + ' 点'])); }
			for (var mi = 0; mi < 60; mi++) { var ms = (mi < 10 ? '0' : '') + mi; selM.appendChild(E('option', { value: ms, selected: ms === '30' ? true : null }, [ms + ' 分'])); }
			var card = E('div', { style: 'margin-top:12px;padding:10px 12px;background:rgba(125,125,125,.08);border:1px solid rgba(125,125,125,.25);border-radius:4px;font-size:13px;line-height:1.6;' }, [E('div', { style: 'color:#888;' }, [_('粘贴内容后将在此显示解析结果。')])]);
			var btn = E('button', { class: 'cbi-button cbi-button-action', disabled: true, style: 'margin-left:8px;' }, [_('添加任务')]);
			var update = function() {
				var t = ta.value.trim(); card.innerHTML = '';
				if (!t) { card.appendChild(E('div', { style: 'color:#888;' }, [_('粘贴内容后将在此显示解析结果。')])); btn.disabled = true; return; }
				var p = parseCurl(t);
				if (!p || !p.url) { card.appendChild(E('div', { style: 'color:#c9302c;' }, [_('未识别到有效 URL，请检查粘贴的内容。')])); btn.disabled = true; return; }
				btn.disabled = false;
				if (!inName.value || inName.dataset.auto === '1') { inName.value = suggestTaskName(p.url); inName.dataset.auto = '1'; }
				card.appendChild(E('div', {}, [E('strong', {}, [_('方法: ')]), E('code', {}, [p.method]), E('strong', { style: 'margin-left:12px;' }, ['URL: ']), E('span', { style: 'word-break:break-all;font-family:monospace;' }, [p.url])]));
				if (p.cookie) card.appendChild(E('div', { style: 'margin-top:4px;' }, [E('strong', {}, ['Cookie: ']), E('span', { style: 'font-family:monospace;word-break:break-all;' }, [(p.cookie.length > 70 ? p.cookie.substring(0, 70) + '...' : p.cookie) + ' (' + p.cookie.length + ' 字符)'])]));
				if (p.headers.length) card.appendChild(E('div', { style: 'margin-top:4px;' }, [E('strong', {}, ['Headers: ']), E('span', {}, [_('%d 条').format(p.headers.length)])]));
				if (p.data) card.appendChild(E('div', { style: 'margin-top:4px;' }, [E('strong', {}, ['Body: ']), E('span', { style: 'font-family:monospace;word-break:break-all;' }, [p.data.length > 80 ? p.data.substring(0, 80) + '...' : p.data])]));
			};
			ta.addEventListener('input', update); ta.addEventListener('change', update);
			inName.addEventListener('input', function() { inName.dataset.auto = '0'; });
			btn.addEventListener('click', function(ev) {
				ev.preventDefault();
				var p = parseCurl(ta.value.trim()); if (!p || !p.url) return;
				var nm = inName.value.trim() || suggestTaskName(p.url);
				ui.showModal(_('正在导入'), [E('p', { class: 'spinning' }, _('正在写入配置...'))]);
				saveFormFirst().then(function() {
					var sid = uci.add('autosign', 'task');
					uci.set('autosign', sid, 'enabled', '1'); uci.set('autosign', sid, 'name', nm);
					uci.set('autosign', sid, 'run_hour', selH.value); uci.set('autosign', sid, 'run_minute', selM.value);
					uci.set('autosign', sid, 'type', 'http'); uci.set('autosign', sid, 'method', p.method || 'GET');
					uci.set('autosign', sid, 'url', p.url); uci.set('autosign', sid, 'proxy_mode', 'global');
					if (p.headers.length) uci.set('autosign', sid, 'headers', p.headers.join('\n'));
					if (p.cookie) uci.set('autosign', sid, 'cookie', p.cookie);
					if (p.data) uci.set('autosign', sid, 'data', p.data);
					return uci.save();
				}).then(function() {
					ui.hideModal();
					ui.addNotification(null, E('p', _('已添加任务「%s」，请核对后保存并应用。').format(nm)), 'info');
					window.location.reload();
				}).catch(function(e) { ui.hideModal(); ui.addNotification(null, E('p', _('导入失败: ') + (e.message || e)), 'error'); });
			});
			ui.showModal(_('从 cURL / HTTP 报文导入'), [E('div', { style: 'font-size:13px;' }, [
				E('div', { style: 'margin-bottom:10px;' }, [E('label', { style: 'display:block;font-weight:bold;margin-bottom:4px;' }, [_('cURL 或 HTTP 报文')]), ta]),
				E('div', { style: 'display:flex;gap:16px;margin-bottom:10px;flex-wrap:wrap;' }, [
					E('div', { style: 'flex:2;min-width:200px;' }, [E('label', { style: 'display:block;font-weight:bold;margin-bottom:4px;' }, [_('任务名称')]), inName]),
					E('div', { style: 'flex:1;min-width:210px;' }, [E('label', { style: 'display:block;font-weight:bold;margin-bottom:4px;' }, [_('执行时间')]), E('div', { style: 'display:flex;align-items:center;' }, [selH, selM])])
				]),
				card,
				E('div', { style: 'text-align:right;margin-top:14px;' }, [cancelBtn(), btn])
			])]);
		};

		var origRender = s_tasks.render;
		s_tasks.render = function() {
			var res = origRender.apply(this, arguments);
			var wrap = function(node) {
				var hdr = E('div', {}, [healthBar, E('div', { style: 'margin:8px 0;display:flex;gap:8px;flex-wrap:wrap;' }, [
					E('button', { class: 'cbi-button cbi-button-action', click: function(e) { e.preventDefault(); showImportModal(); } }, [_('从 cURL / 报文导入')]),
					E('button', { class: 'cbi-button cbi-button-neutral', click: function(e) { e.preventDefault(); showTemplateModal(); } }, [_('预设模板')]),
					E('button', { class: 'cbi-button cbi-button-neutral', click: function(e) { e.preventDefault(); showJsonImportModal(); } }, [_('导入 JSON')]),
					E('button', { class: 'cbi-button cbi-button-neutral', click: function(e) { e.preventDefault(); showExportModal(); } }, [_('导出 JSON')])
				])]);
				var t = node && node.querySelector && (node.querySelector('.cbi-section-node') || node.querySelector('table') || node.firstChild);
				if (t && t.parentNode) { t.parentNode.insertBefore(hdr, t); return node; }
				return E('div', {}, [hdr, node]);
			};
			return (res instanceof Promise) ? res.then(wrap) : wrap(res);
		};

		o = s_tasks.option(form.Flag, 'enabled', _('启用')); o.rmempty = false; o.default = '1'; o.editable = true;
		o = s_tasks.option(form.Value, 'name', _('任务名称')); o.rmempty = false; o.placeholder = '每日签到'; o.editable = true;

		o = s_tasks.option(form.DummyValue, '_schedule', _('执行计划')); o.modalonly = false;
		o.textvalue = function(sid) {
			var c = (uci.get('autosign', sid, 'custom_cron') || '').trim();
			return c ? E('code', { style: 'white-space:nowrap;' }, [c]) : E('span', { style: 'white-space:nowrap;' }, [_('每天 %s:%s').format(uci.get('autosign', sid, 'run_hour') || '08', uci.get('autosign', sid, 'run_minute') || '30')]);
		};
		o.render = function() { return E([]); };

		o = s_tasks.option(form.ListValue, 'type', _('类型'));
		o.value('http', _('HTTP 请求')); o.value('script', _('本地脚本')); o.value('inline', _('在线脚本'));
		o.default = 'http'; o.editable = true;

		o = s_tasks.option(form.DummyValue, '_status', _('上次运行')); o.modalonly = false;
		o.textvalue = function(sid) { var w = E('span', {}, [formatStatusEl(statusMap[sid])]); statusCells[sid] = w; return w; };
		o.render = function() { return E([]); };

		o = s_tasks.option(form.DummyValue, '_actions', _('操作')); o.modalonly = false;
		o.textvalue = function(sid) {
			return E('span', { style: 'white-space:nowrap;' }, [
				E('button', {
					class: 'cbi-button cbi-button-neutral', style: 'margin-right:4px;',
					click: function(ev) {
						ev.preventDefault();
						var nm = uci.get('autosign', sid, 'name') || sid;
						ui.showModal(_('执行中'), [E('p', { class: 'spinning' }, _('正在测试任务「%s」...').format(nm))]);
						fs.exec('/usr/share/autosign/autosign.sh', ['run', sid, 'force']).then(function(r) {
							ui.hideModal(); refreshAll();
							ui.addNotification(null, E('p', (r && r.code !== 0) ? (_('任务未保存或执行出错，新增任务请先保存并应用。') + fmtErr(r)) : _('任务「%s」测试完成，可在下方查看日志。').format(nm)), (r && r.code !== 0) ? 'warning' : 'info');
						}).catch(function(e) { ui.hideModal(); ui.addNotification(null, E('p', _('执行失败: ') + (e.message || e)), 'error'); });
					}
				}, [_('测试')]),
				E('button', { class: 'cbi-button cbi-button-neutral', click: function(ev) { ev.preventDefault(); cloneTask(sid); } }, [_('复制')])
			]);
		};
		o.render = function() { return E([]); };

		// 弹窗编辑项
		var httpOpt = function(cls, key, title, desc) { var x = s_tasks.option(cls, key, title, desc); x.depends('type', 'http'); x.modalonly = true; return x; };
		o = s_tasks.option(form.ListValue, 'run_hour', _('小时')); fillTimeOpts(o, 24, '点'); o.default = '08'; o.rmempty = false; o.modalonly = true;
		o = s_tasks.option(form.ListValue, 'run_minute', _('分钟')); fillTimeOpts(o, 60, '分'); o.default = '30'; o.rmempty = false; o.modalonly = true;
		o = s_tasks.option(form.Value, 'custom_cron', _('自定义 Cron'), _('留空按每天定时执行；填 5 段 Cron 可自定义周期（如 <code>0 8 * * 1-5</code>）。')); o.placeholder = '留空按每天定时执行'; o.modalonly = true; o.validate = function(s, v) { return validateCronExpr(v); };

		o = httpOpt(form.ListValue, 'method', _('请求方法')); ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'].forEach(function(v) { o.value(v, v); }); o.default = 'POST';
		o = httpOpt(form.Value, 'url', _('请求 URL'), _('支持动态变量：<code>{{timestamp}}</code>、<code>{{timestamp_ms}}</code>、<code>{{date}}</code>、<code>{{ymd}}</code>、<code>{{rand}}</code>、<code>{{token}}</code>。')); o.placeholder = 'https://example.com/api/checkin';
		o = httpOpt(form.ListValue, 'proxy_mode', _('代理模式')); o.value('global', _('跟随全局代理')); o.value('direct', _('直连（不走代理）')); o.value('custom', _('自定义代理')); o.default = 'global';
		o = s_tasks.option(form.Value, 'proxy_url', _('自定义代理地址'), _('如 <code>http://127.0.0.1:7890</code> 或 <code>socks5h://127.0.0.1:1080</code>。')); o.placeholder = 'http://127.0.0.1:7890'; o.depends({ type: 'http', proxy_mode: 'custom' }); o.modalonly = true;
		o = httpOpt(form.Value, 'pre_url', _('前置请求 URL (两步签到)'), _('可选。主请求前先请求该地址（登录/刷 Token/取 formhash），自动延续 Set-Cookie 并提取 <code>{{token}}</code>。')); o.placeholder = '留空表示直接执行主请求';
		o = httpOpt(form.ListValue, 'pre_method', _('前置请求方法')); o.value('GET', 'GET'); o.value('POST', 'POST'); o.default = 'GET';
		o = s_tasks.option(form.TextValue, 'pre_data', _('前置请求体 (POST Body)'), _('前置请求为 POST 时发送的数据。')); o.placeholder = '{"refresh_token":"xxxx"}'; o.rows = 2; o.depends({ type: 'http', pre_method: 'POST' }); o.modalonly = true;
		o = httpOpt(form.Value, 'pre_regex', _('前置提取正则'), _('从前置响应提取 <code>{{token}}</code>（优先取括号分组 1），如 <code>formhash=([a-zA-Z0-9]+)</code>。')); o.placeholder = '如 formhash=([a-zA-Z0-9]+)';
		o = httpOpt(form.Flag, 'auto_update_cookie', _('自动续期 Cookie'), _('主请求成功且服务端返回新的 <code>Set-Cookie</code> 时自动合并保存。')); o.default = '0';
		o = httpOpt(form.TextValue, 'headers', _('请求头 (Headers)'), _('每行一条，支持动态变量占位符。')); o.placeholder = 'User-Agent: Mozilla/5.0'; o.rows = 3;
		o = httpOpt(form.TextValue, 'cookie', _('Cookie'), _('完整 Cookie 字符串。')); o.placeholder = 'session=xxxx; token=yyyy'; o.rows = 2;
		o = httpOpt(form.TextValue, 'data', _('请求体 (Body)'), _('POST / PUT / PATCH / DELETE 发送的数据，支持动态变量。')); o.placeholder = '{"action":"sign"}'; o.rows = 3;
		o = httpOpt(form.Value, 'match_keyword', _('成功关键词'), _('支持 <code>|</code> 分隔多关键词（如 <code>签到成功|已签到</code>）；留空仅查 HTTP 2xx/3xx。')); o.placeholder = '如 签到成功|已签到';
		o = httpOpt(form.Value, 'fail_keyword', _('失效关键词'), _('命中时判定 Cookie 失效并停止重试，支持 <code>|</code> 分隔。')); o.placeholder = '如 未登录|expired';
		o = httpOpt(form.Flag, 'match_regex', _('正则匹配'), _('按扩展正则表达式 (grep -E) 匹配关键词。')); o.default = '0';

		o = s_tasks.option(form.Value, 'script_cmd', _('脚本命令'), _('本地命令或脚本路径，退出码 0 视为成功。')); o.placeholder = '/bin/sh /etc/autosign/checkin.sh'; o.depends('type', 'script'); o.modalonly = true;
		o = s_tasks.option(form.TextValue, 'script_content', _('在线脚本内容'), _('直接编写 Shell 脚本（由 /bin/sh 执行，退出码 0 视为成功）。')); o.placeholder = '#!/bin/sh\necho "开始签到"'; o.rows = 8; o.monospace = true; o.depends('type', 'inline'); o.modalonly = true;

		// 消息推送
		var s_notify = m.section(form.NamedSection, 'global', 'autosign', _('消息推送'));
		s_notify.anonymous = true; s_notify.addremove = false;
		o = s_notify.option(form.ListValue, 'notify_type', _('推送渠道'));
		[['none', _('关闭')], ['pushplus', 'PushPlus'], ['serverchan', _('Server酱')], ['telegram', 'Telegram'], ['bark', 'Bark'], ['wecom', _('企业微信机器人')], ['dingtalk', _('钉钉机器人')], ['feishu', _('飞书机器人')], ['gotify', 'Gotify'], ['ntfy', 'Ntfy'], ['webhook', _('自定义 Webhook')]].forEach(function(p) { o.value(p[0], p[1]); });
		o.default = 'none';

		depNotify(s_notify.option(form.Flag, 'notify_on_fail', _('仅失败时推送'), _('仅失败或 Cookie 失效时实时推送；可搭配每日汇总日报。'))).default = '0';
		depNotify(s_notify.option(form.Flag, 'notify_include_resp', _('附带响应摘要'), _('推送正文附带截断后的响应或脚本输出。'))).default = '1';
		depNotify(s_notify.option(form.Flag, 'daily_summary', _('每日汇总推送 (日报)'), _('每天定时将所有已启用任务的最新状态合并发送 1 条日报。'))).default = '0';
		o = s_notify.option(form.ListValue, 'summary_hour', _('日报小时')); fillTimeOpts(o, 24, '点'); o.default = '21'; o.depends('daily_summary', '1');
		o = s_notify.option(form.ListValue, 'summary_minute', _('日报分钟')); fillTimeOpts(o, 60, '分'); o.default = '00'; o.depends('daily_summary', '1');

		o = depNotify(s_notify.option(form.Value, 'notify_token', _('Token / Key / Webhook'), _('PushPlus Token / Server酱 Key / TG Bot Token / Bark Key / 企微·钉钉·飞书 Webhook / Gotify Token / Ntfy Topic。'))); o.password = true;
		o = s_notify.option(form.Value, 'notify_secret', _('Chat ID / Secret'), _('TG Chat ID / 钉钉加签 Secret（需 openssl）/ Ntfy Bearer Token。')); o.password = true;
		['telegram', 'dingtalk', 'ntfy'].forEach(function(t) { o.depends('notify_type', t); });
		o = s_notify.option(form.Value, 'notify_url', _('自定义服务器 / Webhook URL'), _('TG 反代 / Bark 自建 / Gotify 地址（必填）/ Ntfy 地址 / 自定义 Webhook URL。')); o.placeholder = '如 https://api.day.app';
		['telegram', 'bark', 'gotify', 'ntfy', 'webhook'].forEach(function(t) { o.depends('notify_type', t); });
		o = s_notify.option(form.TextValue, 'notify_template', _('自定义 JSON 模板'), _('支持 <code>{{title}}</code> 和 <code>{{content}}</code>。')); o.placeholder = '{"title":"{{title}}","message":"{{content}}"}'; o.rows = 3; o.depends('notify_type', 'webhook');

		o = depNotify(s_notify.option(form.Button, '_test_notify', _('测试推送'), _('修改参数后请先「保存并应用」再测试。')));
		o.inputtitle = _('发送测试消息'); o.inputstyle = 'neutral';
		o.onclick = function() {
			return fs.exec('/usr/share/autosign/autosign.sh', ['testnotify']).then(function(r) {
				refreshAll();
				ui.addNotification(null, E('p', (r && r.code !== 0) ? (_('测试推送失败，请检查日志与配置。') + fmtErr(r)) : _('测试消息发送成功，请检查接收端。')), (r && r.code !== 0) ? 'warning' : 'info');
			}).catch(function(e) { ui.addNotification(null, E('p', _('测试推送出错: ') + (e.message || e)), 'error'); });
		};

		o = s_notify.option(form.Button, '_test_summary', _('立即发送日报'), _('按当前各任务最新状态立即发送一次汇总日报。'));
		o.inputtitle = _('发送汇总日报'); o.inputstyle = 'neutral'; o.depends('daily_summary', '1');
		o.onclick = function() {
			return fs.exec('/usr/share/autosign/autosign.sh', ['summary']).then(function(r) {
				refreshAll();
				ui.addNotification(null, E('p', (r && r.code !== 0) ? (_('日报推送失败。') + fmtErr(r)) : _('汇总日报已发送。')), (r && r.code !== 0) ? 'warning' : 'info');
			}).catch(function(e) { ui.addNotification(null, E('p', _('发送日报出错: ') + (e.message || e)), 'error'); });
		};

		// 运行日志
		var s_log = m.section(form.NamedSection, 'global', 'autosign', _('运行日志'));
		s_log.anonymous = true; s_log.addremove = false;
		var btnRefresh = E('button', {
			class: 'cbi-button cbi-button-neutral', style: 'margin-right:8px;',
			click: function(ev) { ev.preventDefault(); btnRefresh.disabled = true; refreshAll().then(function() { btnRefresh.disabled = false; }, function() { btnRefresh.disabled = false; }); }
		}, [_('刷新日志')]);

		var toolbar = E('div', { style: 'margin:10px 0;display:flex;flex-wrap:wrap;align-items:center;gap:8px;' }, [
			E('div', {}, [
				E('button', {
					class: 'cbi-button cbi-button-action', style: 'margin-right:8px;',
					click: function(ev) {
						ev.preventDefault();
						ui.showModal(_('执行中'), [E('p', { class: 'spinning' }, _('正在执行全部已启用的任务...'))]);
						fs.exec('/usr/share/autosign/autosign.sh', ['run', 'force']).then(function(r) {
							ui.hideModal(); refreshAll();
							ui.addNotification(null, E('p', (r && r.code !== 0) ? (_('测试执行出错') + fmtErr(r)) : _('测试执行完成，可在下方查看日志。')), (r && r.code !== 0) ? 'warning' : 'info');
						}).catch(function(e) { ui.hideModal(); ui.addNotification(null, E('p', _('执行失败: ') + (e.message || e)), 'error'); });
					}
				}, [_('立即测试全部')]),
				btnRefresh,
				E('button', { class: 'cbi-button cbi-button-neutral', style: 'margin-right:8px;', click: function(ev) { ev.preventDefault(); downloadBlob('autosign.log', rawLogText, 'text/plain;charset=utf-8'); } }, [_('下载日志')]),
				E('button', {
					class: 'cbi-button cbi-button-remove',
					click: function(ev) {
						ev.preventDefault();
						fs.exec('/usr/share/autosign/autosign.sh', ['clearlog']).then(function(r) {
							refreshAll();
							ui.addNotification(null, E('p', (r && r.code !== 0) ? (_('清空日志失败') + fmtErr(r)) : _('日志已清空')), (r && r.code !== 0) ? 'warning' : 'info');
						}).catch(function(e) { ui.addNotification(null, E('p', _('清空失败: ') + (e.message || e)), 'error'); });
					}
				}, [_('清空日志')])
			]),
			E('div', { style: 'display:flex;align-items:center;flex-wrap:wrap;margin-left:auto;' }, [
				logTaskSel, logKwIn, E('label', { style: 'display:inline-flex;align-items:center;cursor:pointer;font-size:12px;' }, [logErrChk, _('仅看异常')])
			])
		]);

		s_log.option(form.DummyValue, '_logview').render = function() { return E('div', {}, [toolbar, logBox]); };
		document.addEventListener('uci-applied', function() { fs.exec('/etc/init.d/autosign', ['reload']); });
		return m.render();
	}
});
