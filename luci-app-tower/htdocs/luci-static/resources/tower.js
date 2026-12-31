'use strict';
'require baseclass';
'require rpc';

const callListSubs = rpc.declare({ object: 'luci.tower', method: 'subscriptions' });
const callListNodes = rpc.declare({ object: 'luci.tower', method: 'nodes' });
const callNodesBegin = rpc.declare({ object: 'luci.tower', method: 'nodes_begin' });
const callNodesStage = rpc.declare({ object: 'luci.tower', method: 'nodes_stage', params: ['id', 'chunk', 'append'] });
const callUpdateNode = rpc.declare({ object: 'luci.tower', method: 'update_node', params: ['node_json'] });
const callRemoveNode = rpc.declare({ object: 'luci.tower', method: 'remove_node', params: ['id'] });
const callAddSub = rpc.declare({ object: 'luci.tower', method: 'add_subscription', params: ['name', 'url', 'user_agent'] });
const callRemoveSub = rpc.declare({ object: 'luci.tower', method: 'remove_subscription', params: ['id'] });
const callRefresh = rpc.declare({ object: 'luci.tower', method: 'refresh', params: ['id'] });
const callScheduleGet = rpc.declare({ object: 'luci.tower', method: 'schedule_get' });
const callScheduleSet = rpc.declare({ object: 'luci.tower', method: 'schedule_set', params: ['enabled', 'interval'] });
const callExportBegin = rpc.declare({ object: 'luci.tower', method: 'export_begin', params: ['target', 'protocols', 'nodes', 'scheme', 'prefer_rule_sets', 'plan_digest', 'accept_degradations', 'strict', 'service_regions'] });
const callExportRead = rpc.declare({ object: 'luci.tower', method: 'export_read', params: ['id', 'offset'] });
const callExportDiscard = rpc.declare({ object: 'luci.tower', method: 'export_discard', params: ['id'] });
const callPreflightExport = rpc.declare({ object: 'luci.tower', method: 'preflight_export', params: ['target', 'protocols', 'nodes', 'scheme', 'prefer_rule_sets', 'strict', 'service_regions'] });
const callCapabilities = rpc.declare({ object: 'luci.tower', method: 'capabilities' });
const callLinks = rpc.declare({ object: 'luci.tower', method: 'links', params: ['protocols', 'nodes'] });
const callLinksBegin = rpc.declare({ object: 'luci.tower', method: 'links_begin', params: ['protocols', 'nodes'] });
const callShareCreate = rpc.declare({ object: 'luci.tower', method: 'share_create', params: ['destination', 'nodes', 'scheme', 'prefer_rule_sets', 'plan_digest', 'accept_degradations', 'strict', 'service_regions'] });
const callShareRevoke = rpc.declare({ object: 'luci.tower', method: 'share_revoke' });
const callImport = rpc.declare({ object: 'luci.tower', method: 'import_nodes', params: ['content'] });
const callSchemes = rpc.declare({ object: 'luci.tower', method: 'schemes' });
const callSchemeDetail = rpc.declare({ object: 'luci.tower', method: 'scheme_detail', params: ['id'] });
const callAddScheme = rpc.declare({ object: 'luci.tower', method: 'add_scheme', params: ['name', 'config', 'source_url'] });
const callRemoveScheme = rpc.declare({ object: 'luci.tower', method: 'remove_scheme', params: ['id'] });
const callRenameScheme = rpc.declare({ object: 'luci.tower', method: 'rename_scheme', params: ['id', 'name'] });
const callRefreshScheme = rpc.declare({ object: 'luci.tower', method: 'refresh_scheme', params: ['id'] });

function rpcError(r) {
	if (r && r.error)
		throw new Error(r.error);
	return r;
}

function decodeBase64Chunk(encoded) {
	var raw = window.atob(encoded || '');
	var bytes = new Uint8Array(raw.length);
	for (var i = 0; i < raw.length; i++)
		bytes[i] = raw.charCodeAt(i);
	return bytes;
}

function verifyStreamHash(bytes, expected) {
	if (!window.crypto || !window.crypto.subtle || !window.crypto.subtle.digest)
		return Promise.resolve();
	return window.crypto.subtle.digest('SHA-256', bytes).then(function(hash) {
		var actual = Array.prototype.map.call(new Uint8Array(hash), function(v) {
			return ('0' + v.toString(16)).slice(-2);
		}).join('');
		if (actual !== expected.toLowerCase())
			throw new Error(_('数据校验失败，请重试。'));
	});
}

function readChunkedStream(beginPromise) {
	return beginPromise.then(function(r) {
		var meta = rpcError(r).data;
		if (!meta || typeof meta.id !== 'string' || !meta.id || !Number.isSafeInteger(meta.size) || meta.size < 0 || typeof meta.sha256 !== 'string' || !/^[a-f0-9]{64}$/i.test(meta.sha256))
			throw new Error(_('分片初始化信息无效。'));
		var chunks = [];
		function cleanup() {
			return callExportDiscard(meta.id).catch(function() {});
		}
		function readNext(offset, total) {
			return callExportRead(meta.id, offset).then(function(cr) {
				var chunk = rpcError(cr).data;
				if (!chunk || chunk.offset !== offset || !Number.isSafeInteger(chunk.next) || typeof chunk.eof !== 'boolean')
					throw new Error(_('分片位置无效。'));
				var bytes = decodeBase64Chunk(chunk.data);
				if (bytes.length > 128 * 1024 || chunk.next !== offset + bytes.length || chunk.next > meta.size || (bytes.length === 0 && !chunk.eof))
					throw new Error(_('分片长度无效。'));
				chunks.push(bytes);
				total += bytes.length;
				if (total > meta.size || chunk.eof !== (chunk.next === meta.size))
					throw new Error(_('分片结束位置无效。'));
				if (!chunk.eof)
					return readNext(chunk.next, total);
				var content = new Uint8Array(total);
				var cursor = 0;
				chunks.forEach(function(part) { content.set(part, cursor); cursor += part.length; });
				return verifyStreamHash(content, meta.sha256).then(function() {
					return new TextDecoder('utf-8').decode(content);
				});
			});
		}
		return readNext(0, 0).then(function(text) {
			return cleanup().then(function() { return text; });
		}, function(err) {
			return cleanup().then(function() { throw err; });
		});
	});
}

/* Export destinations share the existing format generators. */
const clients = [
	{ id: 'clash-verge', name: 'Clash Verge', icon: 'ClientClashVerge.png' },
	{ id: 'clash', name: 'Stash', icon: 'ClientStash.png' },
	{ id: 'clash-apple', name: 'Clash', icon: 'ClientClash.png' },
	{ id: 'clashmac', name: 'ClashMac', icon: 'ClientClashMac.png' },
	{ id: 'flclash', name: 'FlClash', icon: 'ClientFlClash.png' },
	{ id: 'mihomo-party', name: 'Clash Party', icon: 'ClientMihomoParty.png' },
	{ id: 'clash-mi', name: 'Clash Mi', icon: 'ClientClashMi.png' },
	{ id: 'karing', name: 'Karing', icon: 'ClientKaring.png' },
	{ id: 'sing-box', name: 'sing-box MT', icon: 'ClientSingBox.png' },
	{ id: 'hiddify', name: 'Hiddify', icon: 'ClientHiddify.png' },
	{ id: 'surge', name: 'Surge', icon: 'ClientSurge.png' },
	{ id: 'surge-mac', name: 'Surge Mac', icon: 'ClientSurgeMac.png' },
	{ id: 'shadowrocket', name: 'Shadowrocket', icon: 'ClientShadowrocket.png' }
];

const openwrtClients = [
	{ id: 'openclash', name: 'OpenClash', icon: 'OpenClash.png', detail: 'Mihomo YAML' },
	{ id: 'nikki', name: 'Nikki', icon: 'Nikki.png', detail: 'Mihomo YAML' },
	{ id: 'clashoo-mihomo', name: 'Clashoo · Mihomo', icon: 'Clashoo.png', detail: 'Mihomo YAML' },
	{ id: 'clashoo-singbox', name: 'Clashoo · sing-box', icon: 'Clashoo.png', detail: 'sing-box JSON' },
	{ id: 'momo', name: 'Momo', icon: 'ClientSingBox.png', detail: 'sing-box JSON' },
	{ id: 'dae-config', name: 'daede · dae 配置', icon: 'ClientDae.png', detail: '完整配置 · Kenzo 模板' },
	{ id: 'honk-config', name: 'Honk · dae 配置', icon: 'ClientHonk.png', detail: '完整配置 · Kenzo 模板' }
];

/* Protocol filter options. */
/* User-Agent presets for subscription fetch. */
const userAgents = [
	{ id: '', name: _('自动选择 User-Agent（推荐）') },
	{ id: 'ClashMeta', name: 'ClashMeta' },
	{ id: 'clash-verge/v2.4.2', name: 'clash-verge/v2.4.2' },
	{ id: 'ClashForWindows/0.20.39', name: 'ClashForWindows/0.20.39' },
	{ id: 'Clash', name: 'Clash' },
	{ id: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36', name: _('浏览器 User-Agent') }
];

const protocols = [
	{ id: 'ss', name: 'Shadowsocks' },
	{ id: 'ssr', name: 'ShadowsocksR' },
	{ id: 'vmess', name: 'VMess' },
	{ id: 'vless', name: 'VLESS' },
	{ id: 'trojan', name: 'Trojan' },
	{ id: 'hysteria', name: 'Hysteria' },
	{ id: 'hysteria2', name: 'Hysteria 2' },
	{ id: 'tuic', name: 'TUIC' },
	{ id: 'wireguard', name: 'WireGuard' },
	{ id: 'masque', name: 'MASQUE' },
	{ id: 'openvpn', name: 'OpenVPN' },
	{ id: 'anytls', name: 'AnyTLS' },
	{ id: 'snell', name: 'Snell' },
	{ id: 'socks5', name: 'SOCKS5' },
	{ id: 'http', name: 'HTTP' }
];

function copyText(text) {
	if (navigator.clipboard && navigator.clipboard.writeText)
		return navigator.clipboard.writeText(text);

	return new Promise(function(resolve, reject) {
		var ta = document.createElement('textarea');
		ta.value = text;
		ta.style.position = 'fixed';
		ta.style.opacity = '0';
		document.body.appendChild(ta);
		ta.select();
		try {
			document.execCommand('copy');
			resolve();
		} catch (e) {
			reject(e);
		} finally {
			document.body.removeChild(ta);
		}
	});
}

function downloadFile(filename, content) {
	var blob = new Blob([ content ], { type: 'text/plain;charset=utf-8' });
	var url = URL.createObjectURL(blob);
	var a = document.createElement('a');
	a.href = url;
	a.download = filename;
	document.body.appendChild(a);
	a.click();
	document.body.removeChild(a);
	setTimeout(function() { URL.revokeObjectURL(url); }, 2000);
}

// ── 页头品牌条：logo 跟包一起装到 /luci-static/tower/ ──
var BRAND_CSS = '\
.tower-brand{display:flex;align-items:center;gap:11px;margin:0 0 14px;padding:0}\
.tower-brand-logo{width:40px;height:40px;flex:none;display:block}\
.tower-brand-name{font-size:17px;font-weight:650;line-height:1.15}\
.tower-brand-sub{display:block;font-size:11.5px;opacity:.55;margin-top:2px}\
@media(max-width:480px){.tower-brand-logo{width:32px;height:32px}.tower-brand-name{font-size:15px}}\
';

var brandCssReady = false;

function buildBrand(subtitle) {
	if (!brandCssReady) {
		brandCssReady = true;
		document.head.appendChild(E('style', {}, [ BRAND_CSS ]));
	}
	return E('div', { 'class': 'tower-brand' }, [
		E('img', {
			'class': 'tower-brand-logo',
			'src': L.resource('tower/logo.png'),
			'alt': '',
			'width': '40',
			'height': '40'
		}),
		E('div', {}, [
			E('span', { 'class': 'tower-brand-name' }, [ 'Tower' ]),
			E('span', { 'class': 'tower-brand-sub' }, [ subtitle || '' ])
		])
	]);
}

return baseclass.extend({
	copyText: copyText,
	downloadFile: downloadFile,
	buildBrand: buildBrand,
	rpcListSubs: function() {
		return L.resolveDefault(callListSubs(), { data: [] }).then(function(r) { return r.data; });
	},
	rpcListNodes: function() {
		return readChunkedStream(callNodesBegin()).then(function(text) {
			return JSON.parse(text || '[]');
		}).catch(function() {
			return L.resolveDefault(callListNodes(), { data: [] }).then(function(r) { return r.data; });
		});
	},
	rpcStageNodes: function(idsStr) {
		var chunkSize = 20000;
		var offset = 0;
		var token = '';
		function next() {
			var part = idsStr.slice(offset, offset + chunkSize);
			var isAppend = offset > 0;
			offset += part.length;
			return callNodesStage(token, part, isAppend).then(function(r) {
				var res = rpcError(r);
				if (!isAppend)
					token = res && res.id || '';
				if (!token)
					throw new Error(_('无法暂存节点选择列表。'));
				if (offset < idsStr.length)
					return next();
				return 'sel:' + token;
			});
		}
		return next();
	},
	rpcUpdateNode: function(node) {
		return L.resolveDefault(callUpdateNode(node), { success: false }).then(rpcError);
	},
	rpcRemoveNode: function(id) {
		return L.resolveDefault(callRemoveNode(id), { success: false }).then(rpcError);
	},
	rpcAddSub: function(name, url, ua) {
		return L.resolveDefault(callAddSub(name, url, ua), { data: null }).then(function(r) { return r.data; });
	},
	rpcRemoveSub: function(id) {
		return L.resolveDefault(callRemoveSub(id), { success: false });
	},
	rpcRefresh: function(id) {
		return L.resolveDefault(callRefresh(id), { data: [] }).then(function(r) { return rpcError(r).data; });
	},
	rpcScheduleGet: function() {
		return L.resolveDefault(callScheduleGet(), { data: { enabled: false, interval: '24' } }).then(function(r) { return rpcError(r).data; });
	},
	rpcScheduleSet: function(enabled, interval) {
		return callScheduleSet(enabled === true, String(interval || '24')).then(function(r) { return rpcError(r).data; });
	},
	rpcExportBegin: function(target, protocols, nodes, scheme, preferRuleSets, planDigest, acceptedDegradations, strict, serviceRegions) {
		return callExportBegin(target, protocols, nodes, scheme, preferRuleSets !== false, planDigest || '', (acceptedDegradations || []).join(','), strict === true, serviceRegions || '{}').then(function(r) { return rpcError(r).data; });
	},
	rpcExportRead: function(id, offset) {
		return callExportRead(id, offset).then(function(r) { return rpcError(r).data; });
	},
	rpcExportDiscard: function(id) {
		return callExportDiscard(id).then(rpcError);
	},
	rpcPreflightExport: function(target, protocols, nodes, scheme, preferRuleSets, strict, serviceRegions) {
		return callPreflightExport(target, protocols, nodes, scheme, preferRuleSets !== false, strict === true, serviceRegions || '{}').then(function(r) { return rpcError(r).data; });
	},
	rpcCapabilities: function() {
		return callCapabilities().then(function(r) { return rpcError(r).data; });
	},
	rpcLinks: function(protocols, nodes) {
		return callLinks(protocols, nodes).then(function(r) { return rpcError(r).data; });
	},
	rpcLinksChunked: function(protocols, nodes) {
		return readChunkedStream(callLinksBegin(protocols, nodes)).then(function(text) {
			return JSON.parse(text || '[]');
		});
	},
	rpcShareCreate: function(destination, nodes, scheme, preferRuleSets, planDigest, acceptedDegradations, strict, serviceRegions) {
		return L.resolveDefault(callShareCreate(destination, nodes, scheme, preferRuleSets !== false, planDigest || '', (acceptedDegradations || []).join(','), strict === true, serviceRegions || '{}'), { data: null }).then(function(r) { return rpcError(r).data; });
	},
	rpcShareRevoke: function() {
		return L.resolveDefault(callShareRevoke(), { success: false }).then(rpcError);
	},
	rpcSchemes: function() {
		return L.resolveDefault(callSchemes(), { data: [] }).then(function(r) { return rpcError(r).data; });
	},
	rpcSchemeDetail: function(id) {
		return L.resolveDefault(callSchemeDetail(id), { data: null }).then(function(r) { return rpcError(r).data; });
	},
	rpcAddScheme: function(name, config, url) {
		return L.resolveDefault(callAddScheme(name, config, url), { data: null }).then(function(r) { return rpcError(r).data; });
	},
	rpcRemoveScheme: function(id) {
		return L.resolveDefault(callRemoveScheme(id), { success: false }).then(rpcError);
	},
	rpcRenameScheme: function(id, name) {
		return L.resolveDefault(callRenameScheme(id, name), { success: false }).then(rpcError);
	},
	rpcRefreshScheme: function(id) {
		return L.resolveDefault(callRefreshScheme(id), { data: null }).then(function(r) { return rpcError(r).data; });
	},
	rpcImport: function(content) {
		return L.resolveDefault(callImport(content), { imported: 0 });
	},
	clients: clients,
	openwrtClients: openwrtClients,
	protocols: protocols,
	userAgents: userAgents
});
