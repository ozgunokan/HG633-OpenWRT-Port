/*
 * hg633-adblockd: small DNS filter for the HG633 ad blocker add-on
 * (hg633-addon-adblock). Copyright the HG633 port authors, EUPL-1.2.
 *
 * dnsmasq 2.55 on this router either matches only exact names (addn-hosts)
 * or scans every server=/domain/ entry for each query, so domain lists are
 * matched here instead: queries are answered NXDOMAIN when the name or one
 * of its parent domains is on a block list and none is on the allow list;
 * everything else is passed unchanged to the router's own DNS (dnsmasq,
 * DoH, NextDNS), which keeps caching and upstream selection.
 *
 * Domains live in one string arena with an open-addressing hash index:
 * about 30 bytes per domain, one hash lookup per label of the query name.
 *
 *   hg633-adblockd -c OUT FILE...      compile lists (hosts, plain, *.wild,
 *                                       ||adblock^, dnsmasq address=/d/)
 *                                       into OUT, one domain per line
 *   hg633-adblockd -l ADDR [-l ADDR] -p PORT -u ADDR:PORT -b FILE [-b FILE]
 *                  [-a FILE] [-s STATS] [-m MAX]
 *
 * SIGHUP reloads the lists, SIGUSR1 writes the statistics, SIGTERM stops.
 * The name health.hg633-adblock.invalid is answered NOERROR (health check).
 */
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#define MAXLISTEN 4
#define MAXFILES 8
#define SLOTS 1024
#define TIMEOUT 8
#define RECENT 20
#define HEALTH "health.hg633-adblock.invalid"

typedef struct {
	char *arena;
	size_t used, cap;
	uint32_t *tab;
	uint32_t mask, count;
} set_t;

static uint32_t fnv(const char *s, size_t n)
{
	uint32_t h = 2166136261u;
	for (size_t i = 0; i < n; i++) { h ^= (unsigned char)s[i]; h *= 16777619u; }
	return h;
}

static void set_free(set_t *s)
{
	free(s->arena);
	free(s->tab);
	memset(s, 0, sizeof(*s));
}

static int set_has(const set_t *s, const char *k, size_t n)
{
	if (!s->count) return 0;
	for (uint32_t i = fnv(k, n) & s->mask;; i = (i + 1) & s->mask) {
		uint32_t o = s->tab[i];
		if (!o) return 0;
		const char *v = s->arena + o - 1;
		if (!memcmp(v, k, n) && v[n] == 0) return 1;
	}
}

static int set_grow(set_t *s)
{
	uint32_t size = s->mask ? (s->mask + 1) * 2 : 65536;
	uint32_t *t = calloc(size, sizeof(uint32_t));
	if (!t) return -1;
	for (uint32_t i = 0; s->mask && i <= s->mask; i++) {
		uint32_t o = s->tab[i];
		if (!o) continue;
		const char *v = s->arena + o - 1;
		uint32_t j = fnv(v, strlen(v)) & (size - 1);
		while (t[j]) j = (j + 1) & (size - 1);
		t[j] = o;
	}
	free(s->tab);
	s->tab = t;
	s->mask = size - 1;
	return 0;
}

/* 1 added, 0 duplicate, -1 out of memory */
static int set_add(set_t *s, const char *k, size_t n)
{
	if (set_has(s, k, n)) return 0;
	if ((s->count + 1) * 2 > (s->mask ? s->mask + 1 : 0) && set_grow(s)) return -1;
	if (s->used + n + 1 > s->cap) {
		size_t cap = s->cap ? s->cap * 2 : 1 << 20;
		while (cap < s->used + n + 1) cap *= 2;
		char *a = realloc(s->arena, cap);
		if (!a) return -1;
		s->arena = a;
		s->cap = cap;
	}
	if (s->used + n + 1 >= 0xfffffff0u) return -1;
	memcpy(s->arena + s->used, k, n);
	s->arena[s->used + n] = 0;
	uint32_t i = fnv(k, n) & s->mask;
	while (s->tab[i]) i = (i + 1) & s->mask;
	s->tab[i] = (uint32_t)s->used + 1;
	s->used += n + 1;
	s->count++;
	return 1;
}

static void set_trim(set_t *s)
{
	if (s->used && s->used < s->cap) {
		char *a = realloc(s->arena, s->used);
		if (a) { s->arena = a; s->cap = s->used; }
	}
}

/* One list line to a normalized domain; returns its length or 0. */
static size_t parse_line(char *l, char **out)
{
	while (*l == ' ' || *l == '\t') l++;
	if (!*l || *l == '#' || *l == '!' || *l == '[' || (l[0] == '@' && l[1] == '@')) return 0;
	char *d = l, *e;
	if (l[0] == '|' && l[1] == '|') {
		d = l + 2;
		e = d + strcspn(d, "^$/|\r\n \t");
		if (*e && *e != '^' && *e != '\r' && *e != '\n') return 0;
	} else if (!strncmp(l, "address=/", 9) || !strncmp(l, "local=/", 7) || !strncmp(l, "server=/", 8)) {
		d = strchr(l, '/') + 1;
		e = strchr(d, '/');
		if (!e) return 0;
	} else {
		e = d + strcspn(d, " \t\r\n#");
		char *n = e + strspn(e, " \t");
		/* hosts format: address then name */
		size_t tl = (size_t)(e - d);
		int ip4 = strspn(d, "0123456789.") >= tl && memchr(d, '.', tl) != NULL;
		int ip6 = memchr(d, ':', tl) != NULL && strspn(d, "0123456789abcdefABCDEF:.") >= tl;
		if (ip4 || ip6) {
			if (!*n || *n == '#' || *n == '\r' || *n == '\n') return 0;
			d = n;
			e = d + strcspn(d, " \t\r\n#");
		}
	}
	if (e - d >= 2 && d[0] == '*' && d[1] == '.') d += 2;
	while (d < e && *d == '.') d++;
	while (e > d && e[-1] == '.') e--;
	size_t n = (size_t)(e - d);
	if (n < 3 || n > 253) return 0;
	int dot = 0, alpha = 0;
	for (size_t i = 0; i < n; i++) {
		char c = d[i];
		if (c >= 'A' && c <= 'Z') d[i] = c = (char)(c + 32);
		if (c == '.') { if (i && d[i - 1] == '.') return 0; dot = 1; continue; }
		if ((c >= 'a' && c <= 'z') || c == '-' || c == '_') { alpha = 1; continue; }
		if (c >= '0' && c <= '9') continue;
		return 0;
	}
	if (!dot || !alpha) return 0;
	if (n == 21 && !memcmp(d, "localhost.localdomain", 21)) return 0;
	*out = d;
	return n;
}

static long load(set_t *s, const char *path, uint32_t max, int *truncated)
{
	FILE *f = fopen(path, "r");
	if (!f) return -1;
	char line[1024];
	long added = 0;
	while (fgets(line, sizeof(line), f)) {
		size_t len = strlen(line);
		if (len == sizeof(line) - 1 && line[len - 1] != '\n') {
			int c;
			while ((c = fgetc(f)) != EOF && c != '\n') {}
			continue;
		}
		char *d;
		size_t n = parse_line(line, &d);
		if (!n) continue;
		if (s->count >= max) { *truncated = 1; break; }
		int r = set_add(s, d, n);
		if (r < 0) { *truncated = 1; break; }
		added += r;
	}
	fclose(f);
	return added;
}

/* ---- filter ---- */

static set_t block, allow;
static const char *bfiles[MAXFILES], *afile, *statsfile;
static int nbfiles;
static uint32_t maxdomains = 300000;
static int truncated;
static unsigned long queries, blocked, forwarded, failed;
static time_t started, loaded;
static char recent[RECENT][254];
static int recent_pos;
static volatile sig_atomic_t want_reload, want_stats, want_exit;

static void on_signal(int sig)
{
	if (sig == SIGHUP) want_reload = 1;
	else if (sig == SIGUSR1) want_stats = 1;
	else want_exit = 1;
}

static void reload(void)
{
	set_t b = {0}, a = {0};
	int t = 0;
	for (int i = 0; i < nbfiles; i++) load(&b, bfiles[i], maxdomains, &t);
	if (afile) load(&a, afile, 100000, &t);
	set_trim(&b);
	set_trim(&a);
	set_free(&block);
	set_free(&allow);
	block = b;
	allow = a;
	truncated = t;
	loaded = time(NULL);
}

static void write_stats(void)
{
	if (!statsfile) return;
	char tmp[512];
	snprintf(tmp, sizeof(tmp), "%s.tmp", statsfile);
	FILE *f = fopen(tmp, "w");
	if (!f) return;
	fprintf(f, "domains %u\nallow %u\nqueries %lu\nblocked %lu\nforwarded %lu\nfailed %lu\nstarted %ld\nloaded %ld\ntruncated %d\n",
		block.count, allow.count, queries, blocked, forwarded, failed, (long)started, (long)loaded, truncated);
	for (int i = 1; i <= RECENT; i++) {
		const char *r = recent[(recent_pos - i + RECENT) % RECENT];
		if (*r) fprintf(f, "recent %s\n", r);
	}
	if (fclose(f) == 0) rename(tmp, statsfile);
	else unlink(tmp);
}

static int match(const set_t *s, const char *name, size_t n)
{
	const char *p = name;
	while (p) {
		size_t len = n - (size_t)(p - name);
		if (!memchr(p, '.', len)) break; /* never match a bare top-level domain */
		if (set_has(s, p, len)) return 1;
		p = memchr(p, '.', len);
		if (p) p++;
	}
	return 0;
}

/* Question name in lower case; returns the offset after the question or -1. */
static int question(const unsigned char *q, int n, char *name, size_t *nlen)
{
	if (n < 17 || (q[2] & 0x80) || (q[2] & 0x78) || q[4] || q[5] != 1) return -1;
	int i = 12;
	size_t o = 0;
	for (;;) {
		if (i >= n) return -1;
		int l = q[i++];
		if (!l) break;
		if (l > 63 || i + l > n || o + (size_t)l + 1 > 253) return -1;
		if (o) name[o++] = '.';
		for (int j = 0; j < l; j++) {
			unsigned char c = q[i + j];
			name[o++] = (char)((c >= 'A' && c <= 'Z') ? c + 32 : c);
		}
		i += l;
	}
	name[o] = 0;
	*nlen = o;
	return i + 4 <= n ? i + 4 : -1;
}

static void reply(int fd, const unsigned char *q, int qend, int rcode, const struct sockaddr_in *to)
{
	unsigned char r[512 + 16];
	if (qend > 512) return;
	memcpy(r, q, (size_t)qend);
	r[2] = (unsigned char)(0x80 | (q[2] & 0x79));
	r[3] = (unsigned char)(0x80 | rcode);
	r[6] = r[7] = r[8] = r[9] = r[10] = r[11] = 0;
	sendto(fd, r, (size_t)qend, 0, (const struct sockaddr *)to, sizeof(*to));
}

struct slot { int used, ls; uint16_t cid, nid; time_t t; struct sockaddr_in from; };
static struct slot slots[SLOTS];

static int parse_addr(const char *s, struct sockaddr_in *a, int port)
{
	char buf[64];
	snprintf(buf, sizeof(buf), "%s", s);
	char *c = strchr(buf, ':');
	if (c) { *c = 0; port = atoi(c + 1); }
	memset(a, 0, sizeof(*a));
	a->sin_family = AF_INET;
	a->sin_port = htons((uint16_t)port);
	return (port > 0 && port < 65536 && inet_pton(AF_INET, buf, &a->sin_addr) == 1) ? 0 : -1;
}

static int compile(const char *out, char **files, int n)
{
	set_t s = {0};
	int t = 0;
	for (int i = 0; i < n; i++)
		if (load(&s, files[i], maxdomains, &t) < 0) { fprintf(stderr, "cannot read %s\n", files[i]); return 1; }
	char tmp[512];
	snprintf(tmp, sizeof(tmp), "%s.tmp", out);
	FILE *f = fopen(tmp, "w");
	if (!f) return 1;
	for (size_t o = 0; o < s.used; o += strlen(s.arena + o) + 1) fprintf(f, "%s\n", s.arena + o);
	if (fclose(f) || rename(tmp, out)) { unlink(tmp); return 1; }
	printf("domains %u truncated %d\n", s.count, t);
	return 0;
}

int main(int argc, char **argv)
{
	const char *laddr[MAXLISTEN];
	int nl = 0, port = 5391, opt;
	struct sockaddr_in up;
	char *cout = NULL;
	parse_addr("127.0.0.1", &up, 53);
	while ((opt = getopt(argc, argv, "c:l:p:u:b:a:s:m:")) != -1) {
		switch (opt) {
		case 'c': cout = optarg; break;
		case 'l': if (nl < MAXLISTEN) laddr[nl++] = optarg; break;
		case 'p': port = atoi(optarg); break;
		case 'u': if (parse_addr(optarg, &up, 53)) { fprintf(stderr, "bad -u\n"); return 2; } break;
		case 'b': if (nbfiles < MAXFILES) bfiles[nbfiles++] = optarg; break;
		case 'a': afile = optarg; break;
		case 's': statsfile = optarg; break;
		case 'm': maxdomains = (uint32_t)strtoul(optarg, NULL, 10); break;
		default: return 2;
		}
	}
	if (maxdomains < 1000 || maxdomains > 2000000) maxdomains = 300000;
	if (cout) return compile(cout, argv + optind, argc - optind);
	if (!nl || port <= 0 || port > 65535) { fprintf(stderr, "usage: see source\n"); return 2; }

	int ls[MAXLISTEN];
	for (int i = 0; i < nl; i++) {
		struct sockaddr_in a;
		if (parse_addr(laddr[i], &a, port)) { fprintf(stderr, "bad -l %s\n", laddr[i]); return 2; }
		ls[i] = socket(AF_INET, SOCK_DGRAM, 0);
		int one = 1;
		setsockopt(ls[i], SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
		if (ls[i] < 0 || bind(ls[i], (struct sockaddr *)&a, sizeof(a))) { perror("bind"); return 1; }
	}
	int us = socket(AF_INET, SOCK_DGRAM, 0);
	if (us < 0 || connect(us, (struct sockaddr *)&up, sizeof(up))) { perror("upstream"); return 1; }

	struct sigaction sa;
	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = on_signal;
	sigaction(SIGHUP, &sa, NULL);
	sigaction(SIGUSR1, &sa, NULL);
	sigaction(SIGTERM, &sa, NULL);
	sigaction(SIGINT, &sa, NULL);
	signal(SIGPIPE, SIG_IGN);

	started = time(NULL);
	reload();
	write_stats();
	unsigned next = 0, gen = 0;
	time_t last_stats = time(NULL);
	unsigned long last_q = 0;
	unsigned char buf[4096];
	char name[256];

	while (!want_exit) {
		if (want_reload) { want_reload = 0; reload(); want_stats = 1; }
		time_t now = time(NULL);
		if (want_stats || (now - last_stats >= 10 && queries != last_q)) {
			want_stats = 0; last_stats = now; last_q = queries; write_stats();
		}
		fd_set rf;
		FD_ZERO(&rf);
		int mx = us;
		FD_SET(us, &rf);
		for (int i = 0; i < nl; i++) { FD_SET(ls[i], &rf); if (ls[i] > mx) mx = ls[i]; }
		struct timeval tv = { 1, 0 };
		int r = select(mx + 1, &rf, NULL, NULL, &tv);
		if (r <= 0) continue;
		now = time(NULL);
		for (int i = 0; i < nl; i++) {
			if (!FD_ISSET(ls[i], &rf)) continue;
			struct sockaddr_in from;
			socklen_t fl = sizeof(from);
			int n = (int)recvfrom(ls[i], buf, sizeof(buf), 0, (struct sockaddr *)&from, &fl);
			if (n < 12) continue;
			queries++;
			size_t nlen = 0;
			int qend = question(buf, n, name, &nlen);
			if (qend > 0) {
				if (nlen == sizeof(HEALTH) - 1 && !memcmp(name, HEALTH, nlen)) { queries--; reply(ls[i], buf, qend, 0, &from); continue; }
				if (!match(&allow, name, nlen) && match(&block, name, nlen)) {
					blocked++;
					memcpy(recent[recent_pos], name, nlen + 1);
					recent_pos = (recent_pos + 1) % RECENT;
					reply(ls[i], buf, qend, 3, &from);
					continue;
				}
			}
			/* forward unchanged under a new id */
			unsigned k = next, found = SLOTS;
			for (unsigned j = 0; j < SLOTS; j++) {
				unsigned c = (next + j) % SLOTS;
				if (!slots[c].used || now - slots[c].t > TIMEOUT) { found = c; break; }
			}
			if (found == SLOTS) { found = k; failed++; }
			next = (found + 1) % SLOTS;
			struct slot *s = &slots[found];
			s->used = 1; s->ls = ls[i]; s->t = now; s->from = from;
			s->cid = (uint16_t)((buf[0] << 8) | buf[1]);
			s->nid = (uint16_t)(found | ((gen++ & 0x3f) << 10));
			buf[0] = (unsigned char)(s->nid >> 8);
			buf[1] = (unsigned char)(s->nid & 0xff);
			if (send(us, buf, (size_t)n, 0) == n) forwarded++;
			else { s->used = 0; failed++; buf[0] = (unsigned char)(s->cid >> 8); buf[1] = (unsigned char)s->cid; if (qend > 0) reply(ls[i], buf, qend, 2, &from); }
		}
		if (FD_ISSET(us, &rf)) {
			int n = (int)recv(us, buf, sizeof(buf), 0);
			if (n < 12) continue;
			uint16_t id = (uint16_t)((buf[0] << 8) | buf[1]);
			struct slot *s = &slots[id & (SLOTS - 1)];
			if (!s->used || s->nid != id) continue;
			buf[0] = (unsigned char)(s->cid >> 8);
			buf[1] = (unsigned char)(s->cid & 0xff);
			sendto(s->ls, buf, (size_t)n, 0, (struct sockaddr *)&s->from, sizeof(s->from));
			s->used = 0;
		}
	}
	write_stats();
	return 0;
}
