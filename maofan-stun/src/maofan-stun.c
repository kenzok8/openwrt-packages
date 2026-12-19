/*
 * maofan-stun: Minimal static RFC 5780 / RFC 3489 STUN NAT detector for OpenWrt.
 * Zero external runtime dependencies, ~25 KB when statically linked with musl.
 *
 * Uses separate UDP sockets for Mapping (Socket A) and Filtering (Socket B)
 * per RFC 5780 so probing OTHER-ADDRESS never punches a pinhole that would
 * falsely classify Port-Restricted NAT (NAT3) as Full-Cone NAT (NAT1).
 */

#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define MAOFAN_STUN_VER "1.3.1"
#define STUN_MAGIC_COOKIE 0x2112A442u
#define STUN_BINDING_REQ  0x0001u
#define STUN_BINDING_RESP 0x0101u
#define ATTR_MAPPED_ADDR  0x0001u
#define ATTR_CHANGE_REQ   0x0003u
#define ATTR_CHANGED_ADDR 0x0005u
#define ATTR_XOR_MAPPED   0x0020u
#define ATTR_OTHER_ADDR   0x802Cu

typedef struct {
	uint32_t ip;   /* network byte order */
	uint16_t port; /* host byte order */
	int valid;
} addr4_t;

typedef struct {
	addr4_t mapped;
	addr4_t other;
} stun_resp_t;

static uint16_t rd16(const uint8_t *p) {
	return (uint16_t)(((uint16_t)p[0] << 8) | p[1]);
}

static uint32_t rd32(const uint8_t *p) {
	return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) |
	       ((uint32_t)p[2] << 8) | (uint32_t)p[3];
}

static void wr16(uint8_t *p, uint16_t v) {
	p[0] = (uint8_t)((v >> 8) & 0xFF);
	p[1] = (uint8_t)(v & 0xFF);
}

static void wr32(uint8_t *p, uint32_t v) {
	p[0] = (uint8_t)((v >> 24) & 0xFF);
	p[1] = (uint8_t)((v >> 16) & 0xFF);
	p[2] = (uint8_t)((v >> 8) & 0xFF);
	p[3] = (uint8_t)(v & 0xFF);
}

static int is_public4(uint32_t ip_net) {
	uint32_t h = ntohl(ip_net);
	uint8_t o0 = (uint8_t)((h >> 24) & 0xFF);
	uint8_t o1 = (uint8_t)((h >> 16) & 0xFF);
	uint8_t o2 = (uint8_t)((h >> 8) & 0xFF);
	if (o0 == 0 || o0 == 10 || o0 == 127 || o0 >= 224) return 0;
	if (o0 == 100 && o1 >= 64 && o1 <= 127) return 0;
	if (o0 == 169 && o1 == 254) return 0;
	if (o0 == 172 && o1 >= 16 && o1 <= 31) return 0;
	if (o0 == 192 && o1 == 0 && (o2 == 0 || o2 == 2)) return 0;
	if (o0 == 192 && o1 == 88 && o2 == 99) return 0;
	if (o0 == 192 && o1 == 168) return 0;
	/* 198.18.0.0/15: benchmark / proxy Fake-IP pool */
	if (o0 == 198 && (o1 == 18 || o1 == 19)) return 0;
	if (o0 == 198 && o1 == 51 && o2 == 100) return 0;
	if (o0 == 203 && o1 == 0 && o2 == 113) return 0;
	return 1;
}

static void fill_random(uint8_t *buf, size_t n) {
	int fd = open("/dev/urandom", O_RDONLY);
	if (fd >= 0) {
		size_t got = 0;
		while (got < n) {
			ssize_t r = read(fd, buf + got, n - got);
			if (r <= 0) break;
			got += (size_t)r;
		}
		close(fd);
		if (got == n) return;
	}
	uint32_t seed = (uint32_t)time(NULL) ^ (uint32_t)getpid();
	for (size_t i = 0; i < n; i++) {
		seed = seed * 1103515245u + 12345u;
		buf[i] = (uint8_t)((seed >> 16) & 0xFF);
	}
}

static void json_escape(const char *s) {
	putchar('"');
	if (s) {
		for (; *s; s++) {
			unsigned char c = (unsigned char)*s;
			if (c == '"' || c == '\\') {
				putchar('\\');
				putchar(c);
			} else if (c >= 0x20) {
				putchar(c);
			}
		}
	}
	putchar('"');
}

static int create_bound_udp(const char *wan_ip, const char *wan_dev, uint16_t *out_local_port) {
	int fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd < 0) return -1;

#ifdef SO_BINDTODEVICE
	if (wan_dev && wan_dev[0]) {
		size_t len = strlen(wan_dev);
		if (len > 32) {
			close(fd);
			return -1;
		}
		if (setsockopt(fd, SOL_SOCKET, SO_BINDTODEVICE, wan_dev, (socklen_t)(len + 1)) < 0) {
			close(fd);
			return -1;
		}
	}
#else
	(void)wan_dev;
#endif

	struct sockaddr_in local;
	memset(&local, 0, sizeof(local));
	local.sin_family = AF_INET;
	local.sin_port = 0;
	if (wan_ip && wan_ip[0]) {
		if (inet_pton(AF_INET, wan_ip, &local.sin_addr) != 1) {
			close(fd);
			return -1;
		}
	} else {
		local.sin_addr.s_addr = htonl(INADDR_ANY);
	}
	if (bind(fd, (struct sockaddr *)&local, sizeof(local)) < 0) {
		close(fd);
		return -1;
	}
	if (out_local_port) {
		socklen_t alen = sizeof(local);
		if (getsockname(fd, (struct sockaddr *)&local, &alen) == 0)
			*out_local_port = ntohs(local.sin_port);
		else
			*out_local_port = 0;
	}
	return fd;
}

static int dns_skip_name(const uint8_t *buf, size_t len, size_t off) {
	int jumps = 0;
	while (off < len && jumps < 16) {
		uint8_t b = buf[off];
		if (b == 0) return (int)(off + 1);
		if ((b & 0xC0) == 0xC0) return (int)(off + 2);
		off += (size_t)b + 1;
		jumps++;
	}
	return -1;
}

static int query_dns_a_direct(const char *domain, const char *dns_ip,
                              const char *wan_ip, const char *wan_dev,
                              int timeout_ms, uint32_t *out_ip) {
	struct sockaddr_in dest;
	memset(&dest, 0, sizeof(dest));
	dest.sin_family = AF_INET;
	dest.sin_port = htons(53);
	if (inet_pton(AF_INET, dns_ip, &dest.sin_addr) != 1)
		return 0;

	int fd = create_bound_udp(wan_ip, wan_dev, NULL);
	if (fd < 0) return 0;

	uint8_t pkt[512];
	memset(pkt, 0, sizeof(pkt));
	fill_random(pkt, 2);
	pkt[2] = 0x01; /* RD */
	pkt[5] = 0x01; /* QDCOUNT = 1 */

	size_t pos = 12;
	const char *p = domain;
	while (*p) {
		const char *dot = strchr(p, '.');
		size_t llen = dot ? (size_t)(dot - p) : strlen(p);
		if (llen == 0 || llen > 63 || pos + 1 + llen + 5 >= sizeof(pkt)) {
			close(fd);
			return 0;
		}
		pkt[pos++] = (uint8_t)llen;
		memcpy(pkt + pos, p, llen);
		pos += llen;
		if (!dot) break;
		p = dot + 1;
	}
	pkt[pos++] = 0;
	wr16(pkt + pos, 1); pos += 2; /* QTYPE A */
	wr16(pkt + pos, 1); pos += 2; /* QCLASS IN */

	uint8_t rx[1500];
	ssize_t rxlen = -1;
	for (int attempt = 0; attempt < 2; attempt++) {
		(void)sendto(fd, pkt, pos, 0, (struct sockaddr *)&dest, sizeof(dest));
		struct pollfd pfd = { .fd = fd, .events = POLLIN };
		int pr = poll(&pfd, 1, timeout_ms > 1200 ? 1200 : timeout_ms);
		if (pr <= 0 || !(pfd.revents & POLLIN)) continue;
		struct sockaddr_in from;
		socklen_t flen = sizeof(from);
		ssize_t n = recvfrom(fd, rx, sizeof(rx), 0, (struct sockaddr *)&from, &flen);
		if (n < 12) continue;
		if (rx[0] != pkt[0] || rx[1] != pkt[1]) continue;
		if (from.sin_addr.s_addr != dest.sin_addr.s_addr || ntohs(from.sin_port) != 53)
			continue;
		rxlen = n;
		break;
	}
	close(fd);
	if (rxlen < 12) return 0;

	uint16_t qd = rd16(rx + 4);
	uint16_t an = rd16(rx + 6);
	int cur = 12;
	for (uint16_t i = 0; i < qd; i++) {
		cur = dns_skip_name(rx, (size_t)rxlen, (size_t)cur);
		if (cur < 0 || cur + 4 > rxlen) return 0;
		cur += 4;
	}
	for (uint16_t i = 0; i < an; i++) {
		cur = dns_skip_name(rx, (size_t)rxlen, (size_t)cur);
		if (cur < 0 || cur + 10 > rxlen) return 0;
		uint16_t rtype = rd16(rx + cur);
		uint16_t rclass = rd16(rx + cur + 2);
		uint16_t rdlen = rd16(rx + cur + 8);
		cur += 10;
		if (cur + rdlen > rxlen) return 0;
		if (rtype == 1 && rclass == 1 && rdlen == 4) {
			uint32_t ip;
			memcpy(&ip, rx + cur, 4);
			if (is_public4(ip)) {
				*out_ip = ip;
				return 1;
			}
		}
		cur += rdlen;
	}
	return 0;
}

static int resolve_host(const char *host, const char *forced_ip,
                        const char *wan_ip, const char *wan_dev,
                        const char **dns_list, int dns_cnt,
                        int timeout_ms, uint32_t *out_ip) {
	struct in_addr in;
	if (forced_ip && forced_ip[0] && inet_pton(AF_INET, forced_ip, &in) == 1) {
		*out_ip = in.s_addr;
		return 1;
	}
	if (inet_pton(AF_INET, host, &in) == 1) {
		*out_ip = in.s_addr;
		return 1;
	}

	/* 1. Try system resolver first; accept if real public IPv4 */
	struct addrinfo hints, *res = NULL;
	memset(&hints, 0, sizeof(hints));
	hints.ai_family = AF_INET;
	hints.ai_socktype = SOCK_DGRAM;
	uint32_t non_fake_fallback = 0;
	if (getaddrinfo(host, NULL, &hints, &res) == 0 && res) {
		for (struct addrinfo *p = res; p; p = p->ai_next) {
			struct sockaddr_in *sin = (struct sockaddr_in *)p->ai_addr;
			uint32_t ip = sin->sin_addr.s_addr;
			if (is_public4(ip)) {
				*out_ip = ip;
				freeaddrinfo(res);
				return 1;
			}
			uint32_t h = ntohl(ip);
			uint8_t o0 = (uint8_t)((h >> 24) & 0xFF);
			uint8_t o1 = (uint8_t)((h >> 16) & 0xFF);
			if (!non_fake_fallback && !(o0 == 198 && (o1 == 18 || o1 == 19)))
				non_fake_fallback = ip;
		}
		freeaddrinfo(res);
	}

	/* 2. Bypass Fake-IP via direct WAN UDP DNS queries */
	const char *defaults[2] = { "223.5.5.5", "119.29.29.29" };
	for (int i = 0; i < dns_cnt; i++) {
		if (query_dns_a_direct(host, dns_list[i], wan_ip, wan_dev, timeout_ms, out_ip))
			return 1;
	}
	for (int i = 0; i < 2; i++) {
		if (query_dns_a_direct(host, defaults[i], wan_ip, wan_dev, timeout_ms, out_ip))
			return 1;
	}

	if (non_fake_fallback) {
		*out_ip = non_fake_fallback;
		return 1;
	}
	return 0;
}

static int parse_addr_attr(const uint8_t *v, uint16_t len, int is_xor, addr4_t *out) {
	if (len != 8 || v[1] != 1) return 0;
	uint16_t port = rd16(v + 2);
	uint32_t ip_h = rd32(v + 4);
	if (is_xor) {
		port ^= (uint16_t)(STUN_MAGIC_COOKIE >> 16);
		ip_h ^= STUN_MAGIC_COOKIE;
	}
	out->ip = htonl(ip_h);
	out->port = port;
	out->valid = 1;
	return 1;
}

static int parse_stun_resp(const uint8_t *buf, size_t len, const uint8_t tid[12], stun_resp_t *out) {
	memset(out, 0, sizeof(*out));
	if (len < 20) return 0;
	if (rd16(buf) != STUN_BINDING_RESP) return 0;
	if (rd32(buf + 4) != STUN_MAGIC_COOKIE) return 0;
	if (memcmp(buf + 8, tid, 12) != 0) return 0;
	size_t msg_len = rd16(buf + 2);
	size_t end = 20 + msg_len;
	if (end > len) return 0;

	for (size_t i = 20; i + 4 <= end;) {
		uint16_t t = rd16(buf + i);
		uint16_t n = rd16(buf + i + 2);
		i += 4;
		if (i + n > end) return 0;
		addr4_t a;
		memset(&a, 0, sizeof(a));
		if (t == ATTR_XOR_MAPPED) {
			if (parse_addr_attr(buf + i, n, 1, &a)) out->mapped = a;
		} else if (t == ATTR_MAPPED_ADDR && !out->mapped.valid) {
			if (parse_addr_attr(buf + i, n, 0, &a)) out->mapped = a;
		} else if (t == ATTR_OTHER_ADDR || t == ATTR_CHANGED_ADDR) {
			if (parse_addr_attr(buf + i, n, 0, &a)) out->other = a;
		}
		i += n + ((4 - (n % 4)) % 4);
	}
	return out->mapped.valid;
}

/*
 * match_mode:
 *   0: exact match from_ip == expect_ip && from_port == expect_port
 *   1: changed IP & port (from_ip != expect_ip && from_port != expect_port)
 *   2: same IP, different port (from_ip == expect_ip && from_port != expect_port)
 */
static int stun_request(int fd, uint32_t dest_ip, uint16_t dest_port,
                        uint8_t change_flags, int match_mode,
                        uint32_t expect_ip, uint16_t expect_port,
                        int timeout_ms, stun_resp_t *out) {
	uint8_t pkt[32];
	uint8_t tid[12];
	fill_random(tid, sizeof(tid));

	size_t attr_len = change_flags ? 8 : 0;
	wr16(pkt + 0, STUN_BINDING_REQ);
	wr16(pkt + 2, (uint16_t)attr_len);
	wr32(pkt + 4, STUN_MAGIC_COOKIE);
	memcpy(pkt + 8, tid, 12);
	if (change_flags) {
		wr16(pkt + 20, ATTR_CHANGE_REQ);
		wr16(pkt + 22, 4);
		pkt[24] = 0;
		pkt[25] = 0;
		pkt[26] = 0;
		pkt[27] = change_flags;
	}

	struct sockaddr_in dest;
	memset(&dest, 0, sizeof(dest));
	dest.sin_family = AF_INET;
	dest.sin_addr.s_addr = dest_ip;
	dest.sin_port = htons(dest_port);

	uint8_t rx[2048];
	for (int attempt = 0; attempt < 2; attempt++) {
		(void)sendto(fd, pkt, 20 + attr_len, 0, (struct sockaddr *)&dest, sizeof(dest));
		for (int k = 0; k < 4; k++) {
			struct pollfd pfd = { .fd = fd, .events = POLLIN };
			int pr = poll(&pfd, 1, timeout_ms);
			if (pr <= 0 || !(pfd.revents & POLLIN)) break;
			struct sockaddr_in from;
			socklen_t flen = sizeof(from);
			ssize_t n = recvfrom(fd, rx, sizeof(rx), 0, (struct sockaddr *)&from, &flen);
			if (n < 20) continue;

			uint32_t fip = from.sin_addr.s_addr;
			uint16_t fport = ntohs(from.sin_port);
			if (match_mode == 0 && (fip != expect_ip || fport != expect_port)) continue;
			if (match_mode == 1 && (fip == expect_ip || fport == expect_port)) continue;
			if (match_mode == 2 && (fip != expect_ip || fport == expect_port)) continue;

			if (parse_stun_resp(rx, (size_t)n, tid, out))
				return 1;
		}
	}
	return 0;
}

static int is_safe_ifname(const char *s) {
	if (!s || !s[0]) return 0;
	size_t n = 0;
	for (const char *p = s; *p; p++, n++) {
		unsigned char c = (unsigned char)*p;
		int ok = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
		         (c >= '0' && c <= '9') || c == '_' || c == '.' || c == ':' || c == '-';
		if (!ok || n >= 32) return 0;
	}
	return n > 0;
}

typedef struct {
	volatile sig_atomic_t active; /* 0=none, 1=nft, 2=iptables input_wan_rule, 3=iptables INPUT */
	char handle[32];
	char wan_dev[36];
	char wan_ip[INET_ADDRSTRLEN];
	char port_str[8];
} pinhole_t;

static pinhole_t g_pinhole;

static int run_prog_capture(char *const argv[], char *out, size_t out_sz) {
	int pfd[2] = { -1, -1 };
	if (out && out_sz > 0) {
		out[0] = '\0';
		if (pipe(pfd) < 0) return -1;
	}
	pid_t pid = fork();
	if (pid < 0) {
		if (pfd[0] >= 0) close(pfd[0]);
		if (pfd[1] >= 0) close(pfd[1]);
		return -1;
	}
	if (pid == 0) {
		int devnull = open("/dev/null", O_RDWR);
		if (devnull >= 0) {
			dup2(devnull, STDIN_FILENO);
			dup2(devnull, STDERR_FILENO);
			if (pfd[1] < 0) dup2(devnull, STDOUT_FILENO);
			if (devnull > 2) close(devnull);
		}
		if (pfd[1] >= 0) {
			close(pfd[0]);
			dup2(pfd[1], STDOUT_FILENO);
			close(pfd[1]);
		}
		execvp(argv[0], argv);
		_exit(127);
	}
	if (pfd[1] >= 0) close(pfd[1]);
	if (pfd[0] >= 0) {
		size_t used = 0;
		while (used + 1 < out_sz) {
			ssize_t r = read(pfd[0], out + used, out_sz - 1 - used);
			if (r < 0) {
				if (errno == EINTR) continue;
				break;
			}
			if (r == 0) break;
			used += (size_t)r;
		}
		out[used] = '\0';
		close(pfd[0]);
	}
	int status = 0;
	while (waitpid(pid, &status, 0) < 0) {
		if (errno != EINTR) return -1;
	}
	return (WIFEXITED(status) && WEXITSTATUS(status) == 0) ? 0 : -1;
}

static void pinhole_close(void) {
	int mode = (int)g_pinhole.active;
	if (!mode) return;
	g_pinhole.active = 0;

	if (mode == 1 && g_pinhole.handle[0]) {
		char *argv[] = {
			"nft", "delete", "rule", "inet", "fw4", "input",
			"handle", g_pinhole.handle, NULL
		};
		(void)run_prog_capture(argv, NULL, 0);
	} else if (mode == 2 || mode == 3) {
		char *argv[16];
		int n = 0;
		argv[n++] = "iptables";
		argv[n++] = "-w";
		argv[n++] = "2";
		argv[n++] = "-D";
		argv[n++] = (mode == 2) ? "input_wan_rule" : "INPUT";
		if (g_pinhole.wan_dev[0]) {
			argv[n++] = "-i";
			argv[n++] = g_pinhole.wan_dev;
		}
		if (g_pinhole.wan_ip[0]) {
			argv[n++] = "-d";
			argv[n++] = g_pinhole.wan_ip;
		}
		argv[n++] = "-p";
		argv[n++] = "udp";
		argv[n++] = "--dport";
		argv[n++] = g_pinhole.port_str;
		argv[n++] = "-j";
		argv[n++] = "ACCEPT";
		argv[n] = NULL;
		(void)run_prog_capture(argv, NULL, 0);
	}
}

static void pinhole_on_signal(int sig) {
	pinhole_close();
	_exit(128 + sig);
}

/*
 * Open a single ephemeral UDP port in OpenWrt's fw4 input chain (or iptables
 * fallback) solely for Socket B's 1-3s RFC 5780 filtering test (#62), so
 * changed-IP / changed-port replies from the STUN server are not rejected by
 * default wan input=REJECT under CGNAT or double-NAT setups.
 */
static void pinhole_open(const char *wan_dev, const char *wan_ip, uint16_t local_port) {
	if (!local_port || g_pinhole.active) return;

	g_pinhole.handle[0] = '\0';
	g_pinhole.wan_dev[0] = '\0';
	g_pinhole.wan_ip[0] = '\0';
	snprintf(g_pinhole.port_str, sizeof(g_pinhole.port_str), "%u", (unsigned)local_port);

	char dev_quoted[40];
	int has_dev = is_safe_ifname(wan_dev);
	if (has_dev) {
		snprintf(g_pinhole.wan_dev, sizeof(g_pinhole.wan_dev), "%s", wan_dev);
		snprintf(dev_quoted, sizeof(dev_quoted), "\"%s\"", wan_dev);
	}
	struct in_addr tmp_in;
	int has_ip = (wan_ip && wan_ip[0] && inet_pton(AF_INET, wan_ip, &tmp_in) == 1);
	if (has_ip) {
		snprintf(g_pinhole.wan_ip, sizeof(g_pinhole.wan_ip), "%s", wan_ip);
	}

	/* 1. Try OpenWrt fw4 (nftables) */
	char *nft_argv[20];
	int n = 0;
	nft_argv[n++] = "nft";
	nft_argv[n++] = "-e";
	nft_argv[n++] = "-a";
	nft_argv[n++] = "insert";
	nft_argv[n++] = "rule";
	nft_argv[n++] = "inet";
	nft_argv[n++] = "fw4";
	nft_argv[n++] = "input";
	if (has_dev) {
		nft_argv[n++] = "iifname";
		nft_argv[n++] = dev_quoted;
	}
	if (has_ip) {
		nft_argv[n++] = "ip";
		nft_argv[n++] = "daddr";
		nft_argv[n++] = g_pinhole.wan_ip;
	}
	nft_argv[n++] = "udp";
	nft_argv[n++] = "dport";
	nft_argv[n++] = g_pinhole.port_str;
	nft_argv[n++] = "accept";
	nft_argv[n++] = "comment";
	nft_argv[n++] = "\"maofan-stun-tmp\"";
	nft_argv[n] = NULL;

	char out[512];
	if (run_prog_capture(nft_argv, out, sizeof(out)) == 0) {
		const char *hp = strstr(out, "handle ");
		if (hp) {
			hp += 7;
			size_t k = 0;
			while (*hp >= '0' && *hp <= '9' && k + 1 < sizeof(g_pinhole.handle)) {
				g_pinhole.handle[k++] = *hp++;
			}
			g_pinhole.handle[k] = '\0';
			if (k > 0) {
				g_pinhole.active = 1;
				return;
			}
		}
	}

	/* 2. Fallback for legacy fw3 (iptables) */
	for (int try_mode = 2; try_mode <= 3; try_mode++) {
		char *ipt_argv[18];
		int m = 0;
		ipt_argv[m++] = "iptables";
		ipt_argv[m++] = "-w";
		ipt_argv[m++] = "2";
		ipt_argv[m++] = "-I";
		ipt_argv[m++] = (try_mode == 2) ? "input_wan_rule" : "INPUT";
		ipt_argv[m++] = "1";
		if (has_dev) {
			ipt_argv[m++] = "-i";
			ipt_argv[m++] = g_pinhole.wan_dev;
		}
		if (has_ip) {
			ipt_argv[m++] = "-d";
			ipt_argv[m++] = g_pinhole.wan_ip;
		}
		ipt_argv[m++] = "-p";
		ipt_argv[m++] = "udp";
		ipt_argv[m++] = "--dport";
		ipt_argv[m++] = g_pinhole.port_str;
		ipt_argv[m++] = "-j";
		ipt_argv[m++] = "ACCEPT";
		ipt_argv[m] = NULL;
		if (run_prog_capture(ipt_argv, NULL, 0) == 0) {
			g_pinhole.active = try_mode;
			return;
		}
	}
}

static void print_result(int ok, const char *server, uint16_t port,
                         const char *resolved_ip, const char *public_ip, uint16_t public_port,
                         const char *nat_type, const char *code,
                         const char *note, const char *error) {
	printf("{\"ok\":%s,\"server\":", ok ? "true" : "false");
	json_escape(server);
	printf(",\"port\":%u", (unsigned)port);
	if (resolved_ip && resolved_ip[0]) {
		printf(",\"resolved_ip\":");
		json_escape(resolved_ip);
	}
	if (public_ip && public_ip[0]) {
		printf(",\"public_ip\":");
		json_escape(public_ip);
		printf(",\"public_port\":%u", (unsigned)public_port);
	}
	printf(",\"type\":");
	json_escape(nat_type);
	if (code && code[0]) {
		printf(",\"code\":");
		json_escape(code);
	}
	if (note && note[0]) {
		printf(",\"note\":");
		json_escape(note);
	}
	if (error && error[0]) {
		printf(",\"error\":");
		json_escape(error);
	}
	printf("}\n");
}

int main(int argc, char **argv) {
	const char *host = "stun6.gou.fan";
	uint16_t port = 3478;
	const char *forced_ip = NULL;
	const char *wan_ip = NULL;
	const char *wan_dev = NULL;
	const char *dns_list[4];
	int dns_cnt = 0;
	int timeout_ms = 1500;

	int opt;
	while ((opt = getopt(argc, argv, "h:p:a:b:i:d:t:V")) != -1) {
		switch (opt) {
			case 'h': host = optarg; break;
			case 'p': port = (uint16_t)atoi(optarg); break;
			case 'a': forced_ip = optarg; break;
			case 'b': wan_ip = optarg; break;
			case 'i': wan_dev = optarg; break;
			case 'd':
				if (dns_cnt < 4) dns_list[dns_cnt++] = optarg;
				break;
			case 't':
				timeout_ms = atoi(optarg);
				if (timeout_ms < 300) timeout_ms = 300;
				if (timeout_ms > 5000) timeout_ms = 5000;
				break;
			case 'V':
				printf("maofan-stun %s\n", MAOFAN_STUN_VER);
				return 0;
			default:
				return 2;
		}
	}
	if (!port) port = 3478;

	uint32_t ip1 = 0;
	if (!resolve_host(host, forced_ip, wan_ip, wan_dev, dns_list, dns_cnt, timeout_ms, &ip1)) {
		print_result(0, host, port, NULL, NULL, 0, "unknown", "dns_failed",
		             "STUN 服务器无可用 IPv4 解析", "STUN 服务器无可用 IPv4 解析");
		return 1;
	}
	char ip1_str[INET_ADDRSTRLEN];
	inet_ntop(AF_INET, &ip1, ip1_str, sizeof(ip1_str));

	/* Socket A: Mapping Behavior Test (RFC 5780 Test I + II) */
	uint16_t local_port_a = 0;
	int fd_a = create_bound_udp(wan_ip, wan_dev, &local_port_a);
	if (fd_a < 0) {
		print_result(0, host, port, ip1_str, NULL, 0, "unknown", "bind_failed",
		             "无法绑定 WAN 出口 UDP 套接字", "无法绑定 WAN 出口 UDP 套接字");
		return 1;
	}

	stun_resp_t r1;
	if (!stun_request(fd_a, ip1, port, 0, 0, ip1, port, timeout_ms, &r1)) {
		close(fd_a);
		print_result(0, host, port, ip1_str, NULL, 0, "unknown", "timeout",
		             "STUN 服务器无响应或返回不兼容", "STUN 服务器无响应或返回不兼容");
		return 1;
	}

	char pub_str[INET_ADDRSTRLEN];
	inet_ntop(AF_INET, &r1.mapped.ip, pub_str, sizeof(pub_str));

	/* Direct public IP check */
	struct in_addr wan_in;
	if (wan_ip && wan_ip[0] && inet_pton(AF_INET, wan_ip, &wan_in) == 1 &&
	    r1.mapped.ip == wan_in.s_addr && r1.mapped.port == local_port_a) {
		close(fd_a);
		print_result(1, host, port, ip1_str, pub_str, r1.mapped.port, "open", "ok",
		             "本次 UDP 探测未观察到地址或端口转换", NULL);
		return 0;
	}

	if (!r1.other.valid || r1.other.ip == ip1 || r1.other.port == port) {
		close(fd_a);
		print_result(0, host, port, ip1_str, pub_str, r1.mapped.port, "unknown", "no_other",
		             "已获取公网 IPv4；服务器未返回完整探测所需的替代地址",
		             "服务器未返回 OTHER-ADDRESS/CHANGED-ADDRESS");
		return 0;
	}

	/* Mapping Test II: probe OTHER-ADDRESS using same Socket A */
	stun_resp_t r2;
	int got_r2 = stun_request(fd_a, r1.other.ip, r1.other.port, 0, 0,
	                          r1.other.ip, r1.other.port, timeout_ms, &r2);
	close(fd_a);

	if (!got_r2) {
		print_result(0, host, port, ip1_str, pub_str, r1.mapped.port, "unknown", "other_timeout",
		             "已获取公网 IPv4；服务器备用地址无响应，无法完成 NAT 细分",
		             "STUN 备用地址无响应");
		return 0;
	}

	if (r2.mapped.ip != r1.mapped.ip || r2.mapped.port != r1.mapped.port) {
		print_result(1, host, port, ip1_str, pub_str, r1.mapped.port, "symmetric", "ok",
		             "NAT4（对称形）：访问不同目标的 UDP 公网映射不同", NULL);
		return 0;
	}

	/* Socket B: Fresh UDP port for Filtering Test (never touched OTHER-ADDRESS!) */
	uint16_t local_port_b = 0;
	int fd_b = create_bound_udp(wan_ip, wan_dev, &local_port_b);
	if (fd_b < 0) {
		print_result(0, host, port, ip1_str, pub_str, r1.mapped.port, "unknown", "bind_failed",
		             "无法创建过滤行为探测套接字", "无法创建过滤行为探测套接字");
		return 1;
	}

	/* Establish mapping strictly to (ip1, port) only */
	stun_resp_t rb;
	if (!stun_request(fd_b, ip1, port, 0, 0, ip1, port, timeout_ms, &rb)) {
		close(fd_b);
		print_result(0, host, port, ip1_str, pub_str, r1.mapped.port, "unknown", "timeout",
		             "过滤探测握手失败", "过滤探测握手失败");
		return 1;
	}

	/* Open temporary single-port fw4/iptables pinhole only for filtering replies (#62) */
	atexit(pinhole_close);
	struct sigaction sa;
	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = pinhole_on_signal;
	sigaction(SIGINT, &sa, NULL);
	sigaction(SIGTERM, &sa, NULL);
	pinhole_open(wan_dev, wan_ip, local_port_b);

	/* Filtering Test 1: CHANGE-REQUEST IP + Port (0x06) -> NAT1 Full Cone */
	stun_resp_t rc;
	if (stun_request(fd_b, ip1, port, 0x06, 1, ip1, port, timeout_ms, &rc)) {
		pinhole_close();
		close(fd_b);
		print_result(1, host, port, ip1_str, pub_str, r1.mapped.port, "full-cone", "ok",
		             "NAT1（全锥形）：映射一致，允许任意外部主机主动回连", NULL);
		return 0;
	}

	/* Filtering Test 2: CHANGE-REQUEST Port only (0x02) -> NAT2 Restricted vs NAT3 Port-Restricted */
	if (stun_request(fd_b, ip1, port, 0x02, 2, ip1, port, timeout_ms, &rc)) {
		pinhole_close();
		close(fd_b);
		print_result(1, host, port, ip1_str, pub_str, r1.mapped.port, "restricted", "ok",
		             "NAT2（受限锥形）：映射一致，同 IP 换端口可回连", NULL);
		return 0;
	}

	pinhole_close();
	close(fd_b);
	print_result(1, host, port, ip1_str, pub_str, r1.mapped.port, "port-restricted", "ok",
	             "NAT3（端口受限锥形）：映射一致，仅原 IP 与原端口可回连", NULL);
	return 0;
}
