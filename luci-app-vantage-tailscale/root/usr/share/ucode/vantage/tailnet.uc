// luci-app-vantage-tailscale: the Tailscale tile of the Vantage dashboard
// (#188), a provider tile (version 1 of docs/TILES.md, drawn by the
// dashboard as text), for the service vantage-tailnet
// (/usr/libexec/vantage/tailnet), which answers vantage.tile.tailnet
// status with tile(read()).
// SPDX-License-Identifier: GPL-3.0-or-later
//
//   read()    { status } or { error }: tailscaled's status, the JSON of
//             "tailscale status --json" (tailscale's ipnstate.Status),
//             asked once on its LocalAPI socket (SOCK) with the one
//             request REQUEST, without starting that program, a Go
//             binary of tens of megabytes. HTTP/1.0, so that the answer
//             is not chunked and ends when tailscaled closes; the Host
//             tailscale's own client sends, and no Origin or Referer
//             (tailscaled refuses a request with either). BUDGET_MS at
//             most for all of it (the connect, the send, the read) and
//             MAX_REPLY bytes. error: 'down' (no socket, no one at it),
//             'denied' (tailscaled does not let this account read it),
//             'time', 'big' or 'bad' (cut off, not a 200, not a JSON
//             object)
//   tile(r)   the tile's answer for what read() returned
//
// Of the status, tile() reads BackendState, the length of Health (never
// its text), Self's DNSName, HostName, TailscaleIPs, PrimaryRoutes,
// ExitNodeOption and Relay, ExitNodeStatus' ID and Online, and each
// peer's ShareeNode, ID, DNSName, HostName, TailscaleIPs, Online and
// PrimaryRoutes. A
// peer with ShareeNode is a device of someone outside the tailnet this
// router is shared to: tailscale status hides it, and so does the tile,
// before it counts, names or lists anything. Nothing else,
// so never the login link (AuthURL), a key, an endpoint, an owner or the
// tailnet's name. What it passes on has a form: a name is one DNS label
// (the first of the MagicDNS name, else a host name that is one), an
// address and a prefix are as ucode writes them, a region a short code,
// the rest counts and the words below: no text of another device's
// choosing reaches the dashboard.
//
// Sends that one GET and nothing else; reads and writes no file. The
// words are English: _ marks them for LuCI's scanner, which puts them in
// this package's catalogue, where the dashboard looks them up. Data is
// never marked.

'use strict';

import * as socket from 'socket';

// tailscaled's own default on Linux, which OpenWrt's package keeps
const SOCK = '/var/run/tailscale/tailscaled.sock';
const REQUEST = 'GET /localapi/v0/status HTTP/1.0\r\nHost: local-tailscaled.sock\r\n\r\n';
const BUDGET_MS = 1500;           // the dashboard waits 2 s for a tile
const MAX_REPLY = 1048576;        // bytes read: a peer takes 1 to 2 KiB of it
const MAX_HEAD = 4096;            // bytes of the status line and headers
const CHUNK = 65536;
// errno of a connect the socket's mode refuses; the same on every Linux
// architecture (asm-generic/errno-base.h), unlike ECONNREFUSED
const EPERM = 1;
const EACCES = 13;

const EVERY = 10;          // s: the dashboard asks no more often
const ROWS = 8;            // rows of a list (devices, this router first; routes): the most the dashboard shows
const MAX_ADDRS = 8;       // addresses looked at a node
const MAX_ROUTES = 16;     // prefixes kept of a node's; all of them are counted

// Patterns, compiled once (ucode compiles a literal each time it is reached)
const RE_OK = /^HTTP\/1\.[01] 200 /;
const RE_DENIED = /^HTTP\/1\.[01] 403 /;
const RE_LABEL = /^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/;
const RE_REGION = /^[a-z0-9-]{1,16}$/;
const RE_PREFIX = /^([0-9A-Fa-f.:]{2,45})\/([0-9]{1,3})$/;

function _(s) {
	return s;
}

// [ state, note ] where tailscaled is not running Tailscale (BackendState)
const STATES = {
	NeedsLogin: [ 'warn', _('Logged out') ],
	NeedsMachineAuth: [ 'warn', _('Waiting for approval in the admin console') ],
	Stopped: [ 'off', _('Stopped') ],
	Starting: [ 'off', _('Starting') ],
	NoState: [ 'off', _('Starting') ]
};
const UNKNOWN = [ 'warn', _('In a state this tile does not know') ];

// ... and where read() could not have what it says
const ERRORS = {
	down: [ 'off', _('tailscaled is not running') ],
	denied: [ 'err', _('tailscaled does not let this tile read its status') ],
	time: [ 'err', _('tailscaled did not answer in time') ],
	big: [ 'err', _('tailscaled sent more than this tile reads') ],
	bad: [ 'err', _('tailscaled sent an answer that could not be read') ]
};

// ms on the monotonic clock
function now_ms() {
	let t = clock(true);
	return t[0] * 1000 + int(t[1] / 1000000);
}

// how long the next connect, send or receive may block: what is left
function wait(s, ms) {
	let tv = { sec: int(ms / 1000), usec: (ms % 1000) * 1000 };

	return s.setopt(socket.SOL_SOCKET, socket.SO_SNDTIMEO, tv) === true && s.setopt(socket.SOL_SOCKET, socket.SO_RCVTIMEO, tv) === true;
}

// A step that fails once the budget is spent (to the ms this clock may
// lag the kernel's) is a timeout, whatever its errno
function read() {
	let t0 = now_ms(), s = socket.create(socket.AF_UNIX, socket.SOCK_STREAM);
	let left = () => BUDGET_MS - (now_ms() - t0);
	let fail = (e) => { s.close(); return { error: (left() <= 1) ? 'time' : e }; };

	if (!s)
		return { error: 'down' };

	if (!wait(s, BUDGET_MS))
		return fail('bad');

	if (s.connect(SOCK) !== true) {
		let e = socket.error(true);
		return fail((e === EACCES || e === EPERM) ? 'denied' : 'down');
	}

	if (s.send(REQUEST) !== length(REQUEST))
		return fail('bad');

	let text = '';

	for (;;) {
		let ms = left(), part = (ms > 0 && wait(s, ms)) ? s.recv(CHUNK) : null;

		if (part == null)
			return fail('bad');

		if (part === '')
			break;

		text += part;

		if (length(text) > MAX_REPLY)
			return fail('big');
	}

	s.close();

	let end = index(text, '\r\n\r\n'), st = null;

	if (end < 0 || end > MAX_HEAD)
		return { error: 'bad' };

	if (match(text, RE_DENIED))
		return { error: 'denied' };

	if (!match(text, RE_OK))
		return { error: 'bad' };

	try { st = json(substr(text, end + 4)); } catch (err) { st = null; }

	return (type(st) == 'object') ? { status: st } : { error: 'bad' };
}

// A string that has the form from end to end: match() stops at a NUL,
// which JSON can write, and what follows it would pass unseen
function formed(s, re) {
	return type(s) == 'string' && index(s, '\x00') < 0 && !!match(s, re);
}

// a node's name: the first label of its MagicDNS name, else its host
// name where that is such a label; null for none
function name(n) {
	let d = (type(n.DNSName) == 'string') ? split(n.DNSName, '.')[0] : null;

	if (formed(d, RE_LABEL))
		return d;

	return formed(n.HostName, RE_LABEL) ? n.HostName : null;
}

// [ first IPv4, first IPv6 ] of a node's addresses, null for none
function addrs(l) {
	let v4 = null, v6 = null;

	for (let a in (type(l) == 'array') ? slice(l, 0, MAX_ADDRS) : []) {
		let b = (type(a) == 'string') ? iptoarr(a) : null;

		if (length(b) == 4)
			v4 ??= arrtoip(b);
		else if (length(b) == 16)
			v6 ??= arrtoip(b);
	}

	return [ v4, v6 ];
}

// the subnet routes a node serves: its primary routes, as ucode writes
// a prefix, without the exit routes (0.0.0.0/0, ::/0). list: the first
// MAX_ROUTES of them; total: how many there are, wherever they are in
// the list (a seventeenth is a route too: the reply is MAX_REPLY at most)
function routes(l) {
	let list = [], total = 0;

	for (let r in (type(l) == 'array') ? l : []) {
		let m = (type(r) == 'string') ? match(r, RE_PREFIX) : null, b = m ? iptoarr(m[1]) : null, bits = m ? int(m[2]) : 0;

		if (!b || bits <= 0 || bits > length(b) * 8)
			continue;

		if (total++ < MAX_ROUTES)
			push(list, arrtoip(b) + '/' + bits);
	}

	return { list, total };
}

// a device's row in the list: its name, then its addresses; by its
// first address where it has no name; null with neither
function row(n) {
	let a = addrs(n.TailscaleIPs), r = filter([ name(n), a[0], a[1] ], (x) => x != null);

	return length(r) ? r : null;
}

function tile(r) {
	let head = { v: 1, title: _('Tailscale'), icon: 'lock', every: EVERY };
	let st = (type(r?.status) == 'object') ? r.status : null;

	if (!st) {
		let e = ERRORS[r?.error] ?? ERRORS.bad;
		return { ...head, state: e[0], note: e[1], items: [] };
	}

	if (st.BackendState !== 'Running') {
		let s = ((type(st.BackendState) == 'string') ? STATES[st.BackendState] : null) ?? UNKNOWN;
		return { ...head, state: s[0], note: s[1], items: [] };
	}

	let self = (type(st.Self) == 'object') ? st.Self : {};
	let exit = (type(st.ExitNodeStatus) == 'object' && type(st.ExitNodeStatus.ID) == 'string') ? st.ExitNodeStatus : null;
	let peers = [], routers = [], all = 0, online = 0, via = null;

	for (let k, p in (type(st.Peer) == 'object') ? st.Peer : {}) {
		if (type(p) != 'object' || p.ShareeNode === true)
			continue;

		all++;

		if (exit && p.ID === exit.ID)
			via = row(p)?.[0];

		if (p.Online !== true)
			continue;

		online++;

		let x = row(p);

		if (x)
			push(peers, x);

		// the subnets it routes for the tailnet (#194)
		let pr = routes(p.PrimaryRoutes);

		if (pr.total)
			push(routers, { name: x?.[0], routes: pr.list, total: pr.total });
	}

	let by = (a, b) => (a < b) ? -1 : (a > b) ? 1 : 0;

	// by name, as tailscale status lists them, after this router
	sort(peers, (a, b) => by(lc(a[0]), lc(b[0])));
	sort(routers, (a, b) => by(lc(a.name ?? ''), lc(b.name ?? '')));

	// each of their routes over its device's name, as the device lists
	// them; routed: all of them, those past a device's MAX_ROUTES too
	let others = [], routed = 0;

	for (let r in routers) {
		routed += r.total;

		for (let pfx in r.routes)
			push(others, r.name ? [ pfx, r.name ] : [ pfx ]);
	}

	let me = row(self), rows = me ? [ me, ...slice(peers, 0, ROWS - 1) ] : slice(peers, 0, ROWS);
	let warnings = (type(st.Health) == 'array') ? length(st.Health) : 0;
	let relay = formed(self.Relay, RE_REGION) ? self.Relay : null;
	let served = routes(self.PrimaryRoutes);
	let items = [
		{ label: _('Peers online'), value: online },
		{ label: _('Warnings'), value: warnings },
		// none while this router has no home relay (no DERP connection): can't tell
		{ label: _('DERP region'), text: relay ?? '—' },
		{ label: _('Subnet routes') }
	];

	if (all)
		items[0].max = all;

	if (warnings)
		items[1].level = 'warn';

	if (length(served.list))
		items[3].text = join(', ', served.list);
	else
		items[3].value = 0;

	// the exit node this router sends its traffic through, by its name
	if (exit) {
		push(items, { label: _('Exit node'), text: via ?? '—' });

		if (exit.Online !== true)
			items[4].level = 'warn';
	}

	if (length(rows))
		push(items, { label: _('Devices online'), rows, total: online + (me ? 1 : 0) });

	// a second list, after the first: a dashboard before 1.3.1 shows one
	if (length(others))
		push(items, { label: _('Routes from other devices'), rows: slice(others, 0, ROWS), total: routed });

	let out = { ...head, state: (warnings || (exit && exit.Online !== true)) ? 'warn' : 'ok', items };

	if (exit && exit.Online !== true)
		out.note = _('The exit node is offline');
	else if (self.ExitNodeOption === true)
		out.note = _('Offered as an exit node');

	return out;
}

export { read, tile };
