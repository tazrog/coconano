/* nanolink.c -- the NanoLink edition's Becker port, to a DriveWire server.
 *
 * On the board (coco2/src/io/becker_uart.v, docs/nanolink.md) the CoCo 2
 * core has a Becker port at $FF41-$FF42 on a 1,000,000-baud UART, and the
 * REV 7 board's ESP32, flashed with the NanoLink bridge, carries the bytes
 * over WiFi to a DriveWire server on a PC.  Here the port goes straight to
 * the server over TCP: pyDriveWire, or a DriveWire 4 server, listening as
 * it does for XRoar's and VCC's Becker port (65504).
 *
 *   $FF41  read: bit 1 set while a byte is waiting
 *   $FF42  read: the next byte; write: a byte for the server
 *
 * As on the board, a byte from the server is the CoCo's only once it has
 * come down the line: 10 us a byte, back to back, from when it reached the
 * PC.  The board's receive FIFO holds 256 bytes, and so does this one: a
 * byte that arrives with 256 unread is lost, and counted (shown with
 * COCONANO_NANOLINK_TRACE=1), so a CoCo too slow for the line shows here.
 *
 * While a reply is awaited, the CoCo's time is held to the wall clock, so a
 * server that takes a while looks the same to HDB-DOS in a --script that
 * otherwise runs flat out as in the window.
 */
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>
#include "emu.h"

#define HCYC_HZ (2.0 * 896900)             /* machine.c's half cycles a second */
#define BYTE_HC (HCYC_HZ * 10 / 1000000.0) /* a byte at 1,000,000 baud */
#define FIFO    256                        /* the board's receive FIFO */

int  nl_on;
char nl_host[256] = "localhost";
int  nl_port = 65504;
unsigned nl_lost;                          /* bytes the FIFO had no room for */

static int sock = -1, connecting, trace = -1;
static struct addrinfo *ai_list, *ai_next;
static double retry_at;
static char status[24] = "OFF";

static uint8_t outb[4096]; static int outn;
/* from the server: each byte with when it is in the FIFO, in half cycles */
static uint8_t q[65536]; static double q_at[65536];
static unsigned q_h, q_in, q_t;            /* read .. arrived .. queued */
static double line_free;                   /* when the line is next free */
static int awaiting; static unsigned long long await_hc; static double await_wall;

static double wall(void) {
	struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec + ts.tv_nsec / 1e9;
}
static void tr(const char *dir, uint8_t c, unsigned long long hc) {
	if (trace < 0) trace = getenv("COCONANO_NANOLINK_TRACE") != NULL;
	if (trace) fprintf(stderr, "nanolink %s %02x  @%.6f s\n", dir, c, hc / HCYC_HZ);
}

const char *nl_status(void) { return status; }

int nl_set_host(const char *hp) {
	char h[256]; int port = 65504;
	snprintf(h, sizeof h, "%s", hp);
	char *host = h, *c = NULL;
	if (h[0] == '[') {
		char *e = strchr(h, ']');
		if (!e) return 0;
		*e = 0; host = h + 1;
		if (e[1] == ':') c = e + 1; else if (e[1]) return 0;
	} else if ((c = strrchr(h, ':')) && strchr(h, ':') != c) c = NULL;
	else if (c) *c = 0;
	if (c) { char *end; long n = strtol(c + 1, &end, 10); if (*end || n <= 0 || n > 65535) return 0; port = (int)n; }
	if (!host[0]) return 0;
	snprintf(nl_host, sizeof nl_host, "%s", host);
	nl_port = port;
	if (nl_on) { nl_on = 0; nl_enable(1); }
	return 1;
}

/* ---- the connection --------------------------------------------------------- */
static void drop(const char *why) {
	if (sock >= 0) close(sock);
	sock = -1; connecting = 0; outn = 0;
	q_h = q_in = q_t = 0; awaiting = 0;
	retry_at = wall() + 2;
	snprintf(status, sizeof status, "%s", why);
}

static void try_next(void) {
	while (ai_next) {
		struct addrinfo *a = ai_next; ai_next = a->ai_next;
		int s = socket(a->ai_family, a->ai_socktype | SOCK_NONBLOCK | SOCK_CLOEXEC, a->ai_protocol);
		if (s < 0) continue;
		int one = 1; setsockopt(s, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
		if (connect(s, a->ai_addr, a->ai_addrlen) == 0) { sock = s; connecting = 0; strcpy(status, "CONNECTED"); return; }
		if (errno == EINPROGRESS) { sock = s; connecting = 1; strcpy(status, "CONNECTING"); return; }
		close(s);
	}
	if (ai_list) { freeaddrinfo(ai_list); ai_list = NULL; }
	drop("NO SERVER");
}

static void start_connect(void) {
	char port[8]; snprintf(port, sizeof port, "%d", nl_port);
	struct addrinfo hint = {0};
	hint.ai_family = AF_UNSPEC; hint.ai_socktype = SOCK_STREAM;
	if (ai_list) { freeaddrinfo(ai_list); ai_list = NULL; }
	if (getaddrinfo(nl_host, port, &hint, &ai_list) != 0) { drop("NO SUCH HOST"); return; }
	struct addrinfo *v4 = NULL, **t4 = &v4, *v6 = NULL, **t6 = &v6;   /* IPv4 first */
	for (struct addrinfo *a = ai_list; a; a = a->ai_next)
		if (a->ai_family == AF_INET) { *t4 = a; t4 = &a->ai_next; }
		else { *t6 = a; t6 = &a->ai_next; }
	*t4 = v6; *t6 = NULL;
	ai_list = v4; ai_next = ai_list;
	try_next();
}

static void pump(unsigned long long hc) {
	if (sock < 0) return;
	if (connecting) {
		struct pollfd p = {sock, POLLOUT, 0};
		if (poll(&p, 1, 0) <= 0) return;
		int err = 0; socklen_t l = sizeof err;
		getsockopt(sock, SOL_SOCKET, SO_ERROR, &err, &l);
		if (err) { close(sock); sock = -1; try_next(); return; }
		connecting = 0; strcpy(status, "CONNECTED");
		if (ai_list) { freeaddrinfo(ai_list); ai_list = NULL; ai_next = NULL; }
	}
	if (outn) {
		ssize_t n = send(sock, outb, outn, MSG_NOSIGNAL | MSG_DONTWAIT);
		if (n < 0) { if (errno != EAGAIN) drop("NO SERVER"); return; }
		memmove(outb, outb + n, outn - n); outn -= (int)n;
	}
	uint8_t b[4096];
	for (;;) {
		unsigned room = sizeof q - (q_t - q_h);
		if (!room) break;
		ssize_t n = recv(sock, b, room < sizeof b ? room : sizeof b, MSG_DONTWAIT);
		if (n == 0) { drop("NO SERVER"); return; }
		if (n < 0) { if (errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR) drop("NO SERVER"); return; }
		for (ssize_t i = 0; i < n; i++) {
			double at = (double)hc > line_free ? (double)hc : line_free;
			line_free = at + BYTE_HC;
			q_at[q_t & 0xffff] = line_free;        /* in the FIFO once its stop bit is in */
			q[q_t++ & 0xffff] = b[i];
		}
		awaiting = 0;
	}
}

/* bytes whose time has come go into the FIFO, or are lost if it is full */
static void arrive(unsigned long long hc) {
	while (q_in != q_t && q_at[q_in & 0xffff] <= (double)hc) {
		if (q_in - q_h >= FIFO) {
			nl_lost++; tr("LOST", q[q_in & 0xffff], hc);
			/* take it out of the queue: the bytes behind move up one */
			for (unsigned i = q_in; i + 1 != q_t; i++) { q[i & 0xffff] = q[(i + 1) & 0xffff]; q_at[i & 0xffff] = q_at[(i + 1) & 0xffff]; }
			q_t--;
		} else q_in++;
	}
}

/* Waiting on the server: the CoCo's time held to the wall's */
static void hold(unsigned long long hc) {
	if (!await_hc) { await_hc = hc; await_wall = wall(); }
	if (wall() - await_wall > 3) { awaiting = 0; return; }     /* no answer: let time run */
	double ahead = (double)(hc - await_hc) / HCYC_HZ - (wall() - await_wall);
	if (ahead > 0) {
		struct pollfd p = {sock, POLLIN, 0};
		poll(&p, 1, ahead > 0.02 ? 20 : (int)(ahead * 1000) + 1);
	}
	pump(hc);
}

void nl_enable(int on) {
	if (on == nl_on) return;
	nl_on = on;
	if (on) { retry_at = 0; strcpy(status, "CONNECTING"); start_connect(); }
	else { drop("OFF"); retry_at = 0; strcpy(status, "OFF"); }
}

uint8_t nl_read(uint16_t a, unsigned long long hc) {
	if (!nl_on) return 0xff;
	pump(hc);
	arrive(hc);
	if (q_in == q_h && awaiting && sock >= 0 && !connecting) { hold(hc); arrive(hc); }
	if (a == 0xff41) return q_in != q_h ? 0x02 : 0x00;
	if (q_in == q_h) return 0x00;
	uint8_t v = q[q_h++ & 0xffff];
	tr("<Srv ", v, hc);
	return v;
}

void nl_write(uint8_t v, unsigned long long hc) {
	if (!nl_on) return;
	tr("CoCo>", v, hc);
	if (outn < (int)sizeof outb) outb[outn++] = v;
	if (!awaiting) { awaiting = 1; await_hc = 0; }
	if ((double)hc > line_free) line_free = (double)hc;   /* the reply comes after */
	pump(hc);
}

/* once a field: the connection kept up */
void nl_field(unsigned long long hc) {
	if (!nl_on) return;
	if (sock < 0) { if (wall() >= retry_at) start_connect(); return; }
	pump(hc);
}
