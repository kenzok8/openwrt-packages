'use strict';

// Canonicalize IPv4/IPv6 addresses for reliable table lookup across
// /proc/net/nf_conntrack (full 8-group expanded IPv6) and ip neigh / ubus (compressed IPv6).

function expand_ipv6(raw) {
	if (type(raw) != 'string')
		return null;
	let s = lc(trim(raw));
	if (!length(s) || index(s, ':') < 0)
		return null;
	// Strip optional %zone or /prefix
	let pct = index(s, '%');
	if (pct >= 0)
		s = substr(s, 0, pct);
	let slash = index(s, '/');
	if (slash >= 0)
		s = substr(s, 0, slash);

	// Convert trailing embedded IPv4 (e.g. ::ffff:192.168.1.1) into 2 hex groups
	let v4m = match(s, /^(.*:)(\d+)\.(\d+)\.(\d+)\.(\d+)$/);
	if (v4m) {
		let a = +v4m[2], b = +v4m[3], c = +v4m[4], d = +v4m[5];
		if (a > 255 || b > 255 || c > 255 || d > 255)
			return null;
		s = sprintf('%s%04x:%04x', v4m[1], (a << 8) | b, (c << 8) | d);
	}

	let parts = split(s, '::');
	if (length(parts) > 2)
		return null;

	let left = length(parts[0]) ? split(parts[0], ':') : [];
	let right = (length(parts) == 2 && length(parts[1])) ? split(parts[1], ':') : [];
	let groups = [];

	if (length(parts) == 1) {
		if (length(left) != 8)
			return null;
		groups = left;
	} else {
		let missing = 8 - length(left) - length(right);
		if (missing < 1)
			return null;
		for (let g in left) push(groups, g);
		for (let i = 0; i < missing; i++) push(groups, '0');
		for (let g in right) push(groups, g);
	}

	if (length(groups) != 8)
		return null;

	let out = [];
	for (let g in groups) {
		if (!match(g, /^[0-9a-f]{1,4}$/))
			return null;
		while (length(g) < 4)
			g = '0' + g;
		push(out, g);
	}
	return join(':', out);
}

function canon_ip(raw) {
	if (type(raw) != 'string')
		return '';
	let s = trim(raw);
	let slen = length(s);
	if (!slen)
		return '';
	if (index(s, ':') < 0)
		return s;
	// Fast path for already-canonical 39-char expanded lowercase IPv6 (e.g. /proc/net/nf_conntrack)
	if (slen == 39 &&
		substr(s, 4, 1) == ':' && substr(s, 9, 1) == ':' &&
		substr(s, 14, 1) == ':' && substr(s, 19, 1) == ':' &&
		substr(s, 24, 1) == ':' && substr(s, 29, 1) == ':' &&
		substr(s, 34, 1) == ':' &&
		match(s, /^[0-9a-f]{4}(:[0-9a-f]{4}){7}$/))
		return s;
	return expand_ipv6(s) ?? lc(s);
}

function compress_ipv6(raw) {
	let exp = expand_ipv6(raw);
	if (!exp)
		return type(raw) == 'string' ? trim(raw) : '';
	let nums = map(split(exp, ':'), g => sprintf('%x', hex(g)));

	// Find longest contiguous run of '0' of length >= 2 (RFC 5952)
	let best_start = -1, best_len = 0;
	let cur_start = -1, cur_len = 0;
	for (let i = 0; i < 8; i++) {
		if (nums[i] == '0') {
			if (cur_start < 0) cur_start = i;
			cur_len++;
			if (cur_len > best_len) {
				best_start = cur_start;
				best_len = cur_len;
			}
		} else {
			cur_start = -1;
			cur_len = 0;
		}
	}
	if (best_len < 2)
		return join(':', nums);

	let pre = join(':', slice(nums, 0, best_start));
	let post = join(':', slice(nums, best_start + best_len));
	return pre + '::' + post;
}

function format_display_ip(raw) {
	if (type(raw) != 'string')
		return '';
	let s = trim(raw);
	if (index(s, ':') >= 0)
		return compress_ipv6(s);
	return s;
}

export { expand_ipv6, canon_ip, compress_ipv6, format_display_ip };
