'use strict';
'require view';
'require rpc';
'require ui';
'require maofan.dashboard as dashboard';

var snapshot = rpc.declare({
	object: 'maofan',
	method: 'snapshot',
	params: ['history'],
	expect: {}
});

var connections = rpc.declare({
	object: 'maofan',
	method: 'connections',
	params: ['ip', 'proto', 'state', 'q', 'limit', 'group_by', 'scope', 'weight', 'view'],
	expect: {}
});

var deviceSave = rpc.declare({
	object: 'maofan',
	method: 'device_save',
	params: ['mac', 'name', 'icon', 'access'],
	expect: {}
});

var staticIpGet = rpc.declare({
	object: 'maofan',
	method: 'static_ip_get',
	params: ['mac'],
	expect: {}
});

var staticIpSave = rpc.declare({
	object: 'maofan',
	method: 'static_ip_save',
	params: ['mac', 'action', 'ip', 'name', 'gateway_mode', 'dns_mode', 'dns'],
	expect: {}
});

var settingsSave = rpc.declare({
	object: 'maofan',
	method: 'settings_save',
	params: ['wan', 'nav_layout', 'temp_layout', 'brand_title', 'wallpaper_mode', 'update_check',
		'screen_enabled', 'screen_brightness', 'screen_sleep_sec', 'screen_default_page', 'screen_wifi_qr'],
	expect: {}
});

var configExport = rpc.declare({
	object: 'maofan',
	method: 'config_export',
	expect: {}
});

var configImport = rpc.declare({
	object: 'maofan',
	method: 'config_import',
	params: ['payload'],
	expect: {}
});

var upgradeStart = rpc.declare({
	object: 'maofan',
	method: 'upgrade_start',
	params: ['use_mirror', 'target', 'screen_only'],
	expect: {}
});

var upgradeStatus = rpc.declare({
	object: 'maofan',
	method: 'upgrade_status',
	expect: {}
});

var nat = rpc.declare({
	object: 'maofan',
	method: 'nat_start',
	expect: {}
});

var reboot = rpc.declare({
	object: 'system',
	method: 'reboot',
	expect: {}
});

function hasMenuPath(tree, path) {
	if (!tree || typeof tree !== 'object' || !path)
		return false;
	var parts = String(path).split('/');
	var node = tree;
	for (var i = 0; i < parts.length; i++) {
		if (!node || !node.children || !node.children[parts[i]])
			return false;
		node = node.children[parts[i]];
	}
	return true;
}

function resolveMenuUrl(tree, candidates, fallback) {
	var picked = fallback;
	if (tree && Array.isArray(candidates)) {
		for (var i = 0; i < candidates.length; i++) {
			if (hasMenuPath(tree, candidates[i])) {
				picked = candidates[i];
				break;
			}
		}
	}
	return (typeof L !== 'undefined' && L.url) ? L.url(picked) : ('/cgi-bin/luci/' + picked);
}

return view.extend({
	load: function() {
		if (ui && ui.menu && typeof ui.menu.load === 'function') {
			return ui.menu.load().catch(function() { return null; });
		}
		return Promise.resolve(null);
	},
	render: function(menuTree) {
		var root = E('div', { 'id': 'maofan-root' });
		dashboard.mount(root, {
			snapshot: function(includeHistory) {
				return snapshot(!!includeHistory);
			},
			connections: function(opts) {
				opts = opts || {};
				return connections(
					opts.ip || '',
					opts.proto || '',
					opts.state || '',
					opts.q || '',
					opts.limit || 200,
					opts.group_by || 'ip',
					opts.scope || 'external',
					opts.weight || 'rate',
					opts.view || ''
				);
			},
			deviceSave: function(mac, name, icon, access) {
				return deviceSave(mac || '', name || '', icon || 'auto', access || 'auto');
			},
			staticIpGet: function(mac) {
				return staticIpGet(mac || '');
			},
			staticIpSave: function(opts) {
				opts = opts || {};
				return staticIpSave(
					opts.mac || '',
					opts.action || 'save',
					opts.ip || '',
					opts.name || '',
					opts.gateway_mode || 'inherit',
					opts.dns_mode || 'inherit',
					opts.dns || ''
				);
			},
			settingsSave: function(opts) {
				opts = opts || {};
				var args = [
					opts.wan != null ? String(opts.wan) : 'auto',
					opts.nav_layout === 'top' ? 'top' : 'side',
					opts.temp_layout === 'stack' ? 'stack' : 'grid',
					opts.brand_title != null ? String(opts.brand_title) : '',
					opts.wallpaper_mode != null ? String(opts.wallpaper_mode) : 'bing',
					opts.update_check !== false
				];
				if (opts.screen_enabled !== undefined) {
					args.push(!!opts.screen_enabled);
					args.push(opts.screen_brightness != null ? Number(opts.screen_brightness) : 120);
					args.push(opts.screen_sleep_sec != null ? Number(opts.screen_sleep_sec) : 0);
					args.push(opts.screen_default_page != null ? Number(opts.screen_default_page) : 0);
					args.push(opts.screen_wifi_qr !== false);
				}
				return settingsSave.apply(null, args);
			},
			configExport: function() {
				return configExport();
			},
			configImport: function(payload) {
				return configImport(typeof payload === 'string' ? payload : JSON.stringify(payload || {}));
			},
			dhcpUrl: resolveMenuUrl(menuTree, ['admin/network/dhcp'], 'admin/network/dhcp'),
			deviceGatewayUrl: resolveMenuUrl(menuTree, ['admin/network/device-gateway'], 'admin/network/device-gateway'),
			urls: {
				wireless: resolveMenuUrl(menuTree, ['admin/network/wireless'], 'admin/network/wireless'),
				network: resolveMenuUrl(menuTree, ['admin/network/network'], 'admin/network/network'),
				firewall: resolveMenuUrl(menuTree, ['admin/network/firewall'], 'admin/network/firewall'),
				syslog: resolveMenuUrl(menuTree, ['admin/status/logs/syslog', 'admin/status/logs', 'admin/status/syslog'], 'admin/status/syslog'),
				software: resolveMenuUrl(menuTree, ['admin/system/package-manager', 'admin/system/opkg'], 'admin/system/package-manager')
			},
			upgradeStart: function(opts) {
				opts = opts || {};
				return upgradeStart(
					opts.use_mirror !== false,
					opts.target ? String(opts.target) : '',
					!!opts.screen_only
				);
			},
			upgradeStatus: function() {
				return upgradeStatus();
			},
			nat: nat,
			reboot: function() {
				return new Promise(function(resolve, reject) {
					ui.showModal('重启路由器', [
						E('p', {}, '重启期间网络会暂时断开，确定继续吗？'),
						E('div', { 'class': 'right' }, [
							E('button', {
								'class': 'btn',
								'click': function() {
									ui.hideModal();
									resolve(false);
								}
							}, '取消'),
							E('button', {
								'class': 'btn cbi-button-negative',
								'click': function() {
									ui.hideModal();
									reboot().then(function() {
										ui.awaitReconnect();
										resolve(true);
									}, reject);
								}
							}, '确定重启')
						])
					]);
				});
			}
		});
		return root;
	},
	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
