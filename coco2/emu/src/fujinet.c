/* fujinet.c -- the REV 7 board's FujiNet, on the emulator's bit-banger.
 *
 * On the board an ESP32-DevKitC running FujiNet's CoCo firmware sits on the
 * CoCo's serial port (docs/fujinet.md): the CPU sends on PIA1 PA1 and
 * receives on PIA1 PB0, timing every bit itself, and the two speak
 * DriveWire at 57,600 baud (the CoCo 2, JP1 at COCO2) or 115,200 (the
 * CoCo 3).  FujiDOS, the serial HDB-DOS with FujiNet's commands, does it.
 *
 * Here the same line is a UART in the CoCo's own time:
 *
 *   out  every write to PA1 is an edge at that half cycle; a start bit's
 *        edge times the frame, and each bit is read at its middle, so a
 *        byte is whatever the CPU's timing made it, as the ESP32 would see
 *        it.
 *   in   each byte FujiNet sends is a frame on PB0: start bit, eight bits
 *        LSB first, a stop bit, at the baud rate.  A frame starts at the
 *        first read of PB0 once the last one has ended, so a byte is never
 *        lost to a CPU that is not yet listening.
 *
 * The bytes go to FujiNet-PC, FujiNet's own firmware built for a PC, over
 * TCP: its CoCo build waits for a DriveWire stream on port 65504, as a
 * DriveWire 4 server or pyDriveWire does for XRoar's and VCC's Becker port.
 * The levels are the CoCo's own (1 is mark): the inversion the FPGA does at
 * the two pins is the board's business, not the program's.
 *
 * While a reply is awaited, the CoCo's time is held to the wall clock, so a
 * slow server (a TNFS mount takes a while) looks the same to FujiDOS in the
 * window and in a --script that otherwise runs flat out.
 */
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>
#include "emu.h"

#define HCYC_HZ (2.0 * 896900)             /* machine.c's half cycles a second */

int  fuji_on;
char fuji_host[256] = "localhost";
int  fuji_port = 65504;
int  fuji_baud;                            /* 0: by the machine, as JP1 sets it */

static int sock = -1, connecting;
static struct addrinfo *ai_list, *ai_next;
static double retry_at;                   /* wall clock, seconds */
static char status[24] = "OFF";

static uint8_t outb[4096]; static int outn;
static uint8_t inq[65536]; static unsigned in_h, in_t;   /* FujiNet to the CoCo */
static unsigned long long inq_at[65536];  /* when each byte reached the line, in half cycles */
static unsigned long long now_hc;         /* the CoCo's time at the last call in */
static double tx_last;                    /* when the CoCo's last byte ended */
/* FujiNet's turnaround: the ESP32's UART hands a short command on only after
   its receive timeout, so its reply starts at least this long after the
   CoCo's last stop bit.  ($COCONANO_FUJI_LATENCY_US, 500 unless set) */
static double latency_us = -1;
static unsigned long long rx_checked;

/* the line out: PA1 */
static int tx_line = 1, tx_bit = -1;
static double tx_t0;
static unsigned tx_sh;

/* the line in: PB0 */
static int rx_active;
static double rx_t0, rx_end;
static uint8_t rx_byte;

/* waiting on FujiNet: the CoCo's time held to the wall clock */
static int awaiting;
static double await_wall;
static unsigned long long await_hc;


static int trace = -1;                     /* $COCONANO_FUJI_TRACE: each byte to stderr */
static void tr(const char *dir, uint8_t c, unsigned long long hc) {
	if (trace < 0) trace = getenv("COCONANO_FUJI_TRACE") != NULL;
	if (trace) fprintf(stderr, "fujinet %s %02x  @%.6f s\n", dir, c, hc / HCYC_HZ);
}

static double wall(void) {
	struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec + ts.tv_nsec / 1e9;
}
static double bit_hc(void) {
	int b = fuji_baud ? fuji_baud : machine == M_COCO3 ? 115200 : 57600;
	return HCYC_HZ / b;
}

const char *fuji_status(void) { return status; }

int fuji_set_host(const char *hp) {
	char h[256]; int port = 65504;
	snprintf(h, sizeof h, "%s", hp);
	char *host = h, *c = NULL;
	if (h[0] == '[') {                         /* [::1] or [::1]:65504 */
		char *e = strchr(h, ']');
		if (!e) return 0;
		*e = 0; host = h + 1;
		if (e[1] == ':') c = e + 1; else if (e[1]) return 0;
	} else if ((c = strrchr(h, ':')) && strchr(h, ':') != c) c = NULL;   /* a bare IPv6 address */
	else if (c) *c = 0;
	if (c) { char *end; long n = strtol(c + 1, &end, 10); if (*end || n <= 0 || n > 65535) return 0; port = (int)n; }
	if (!host[0]) return 0;
	snprintf(fuji_host, sizeof fuji_host, "%s", host);
	fuji_port = port;
	if (fuji_on) { fuji_on = 0; fuji_enable(1); }   /* reconnect */
	return 1;
}

/* ---- the connection --------------------------------------------------------- */
static void drop(const char *why) {
	if (sock >= 0) close(sock);
	sock = -1; connecting = 0; outn = 0;
	in_h = in_t = 0; rx_active = 0; awaiting = 0;
	retry_at = wall() + 2;
	snprintf(status, sizeof status, "%s", why);
}

static void try_next(void) {
	while (ai_next) {
		struct addrinfo *a = ai_next; ai_next = a->ai_next;
		int s = socket(a->ai_family, a->ai_socktype | SOCK_NONBLOCK | SOCK_CLOEXEC, a->ai_protocol);
		if (s < 0) continue;
		int one = 1; setsockopt(s, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
		if (connect(s, a->ai_addr, a->ai_addrlen) == 0) {
			sock = s; connecting = 0; strcpy(status, "CONNECTED"); return;
		}
		if (errno == EINPROGRESS) { sock = s; connecting = 1; strcpy(status, "CONNECTING"); return; }
		close(s);
	}
	if (ai_list) { freeaddrinfo(ai_list); ai_list = NULL; }
	drop("NO SERVER");
}

static void start_connect(void) {
	char port[8]; snprintf(port, sizeof port, "%d", fuji_port);
	struct addrinfo hint = {0};
	hint.ai_family = AF_UNSPEC; hint.ai_socktype = SOCK_STREAM;
	if (ai_list) { freeaddrinfo(ai_list); ai_list = NULL; }
	if (getaddrinfo(fuji_host, port, &hint, &ai_list) != 0) { drop("NO SUCH HOST"); return; }
	/* IPv4 first: FujiNet-PC (and many a tnfsd's host) listens only there */
	struct addrinfo *v4 = NULL, **t4 = &v4, *v6 = NULL, **t6 = &v6;
	for (struct addrinfo *a = ai_list; a; a = a->ai_next)
		if (a->ai_family == AF_INET) { *t4 = a; t4 = &a->ai_next; }
		else { *t6 = a; t6 = &a->ai_next; }
	*t4 = v6; *t6 = NULL;
	ai_list = v4;
	ai_next = ai_list;
	try_next();
}

static void flush_out(void) {
	if (sock < 0 || connecting || !outn) return;
	ssize_t n = send(sock, outb, outn, MSG_NOSIGNAL | MSG_DONTWAIT);
	if (n < 0) { if (errno != EAGAIN) drop("NO SERVER"); return; }
	memmove(outb, outb + n, outn - n); outn -= (int)n;
}

static void pump(void) {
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
	flush_out();
	uint8_t b[4096];
	for (;;) {
		unsigned room = sizeof inq - (in_t - in_h);
		if (!room) break;
		ssize_t n = recv(sock, b, room < sizeof b ? room : sizeof b, MSG_DONTWAIT);
		if (n == 0) { drop("NO SERVER"); return; }
		if (n < 0) { if (errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR) drop("NO SERVER"); return; }
		for (ssize_t i = 0; i < n; i++) { inq_at[in_t & 0xffff] = now_hc; inq[in_t++ & 0xffff] = b[i]; }
		awaiting = 0;
	}
}

void fuji_enable(int on) {
	if (on == fuji_on) return;
	fuji_on = on;
	tx_line = 1; tx_bit = -1; rx_active = 0; rx_end = 0;
	if (on) { retry_at = 0; strcpy(status, "CONNECTING"); start_connect(); }
	else { drop("OFF"); retry_at = 0; strcpy(status, "OFF"); }
}

/* Waiting on FujiNet: the CoCo's time held to the wall's, so that a reply
   reaches the line when it would on the board, whatever the CoCo is doing
   meanwhile, and bytes it is not watching for are missed, as they are there. */
static void hold(unsigned long long hc) {
	if (!await_hc) { await_hc = hc; await_wall = wall(); }
	double ahead = (double)(hc - await_hc) / HCYC_HZ - (wall() - await_wall);
	if (ahead > 0) {
		struct pollfd p = {sock, POLLIN, 0};
		poll(&p, 1, ahead > 0.02 ? 20 : (int)(ahead * 1000) + 1);
	}
	pump();
}

/* once a scan line: while a reply is due, time kept and the socket read */
void fuji_line(unsigned long long hc) {
	if (!fuji_on || sock < 0 || connecting || !awaiting) return;
	now_hc = hc;
	fuji_tx(tx_line, hc);
	pump();
	if (awaiting && in_h == in_t) hold(hc);
}

/* once a field: the connection kept up, bytes moved */
void fuji_field(unsigned long long hc) {
	if (!fuji_on) return;
	now_hc = hc;
	fuji_tx(tx_line, hc);                      /* a last stop bit, read */
	if (sock < 0) { if (wall() >= retry_at) start_connect(); return; }
	pump();
	if (awaiting && wall() - await_wall > 3) awaiting = 0;   /* no answer: let time run */
}

/* ---- the line out ---------------------------------------------------------- */
static void tx_byte(uint8_t c, unsigned long long hc) {
	tr("CoCo>", c, hc);
	tx_last = tx_t0 + 10 * bit_hc();
	if (sock < 0 || connecting) return;        /* nothing on the other end */
	if (outn < (int)sizeof outb) outb[outn++] = c;
	awaiting = 1; await_hc = 0;                 /* the clock starts at the first wait */
	await_wall = wall();
}


void fuji_tx(int level, unsigned long long hc) {
	if (!fuji_on) return;
	double T = bit_hc();
	while (tx_bit >= 0) {                      /* the bits whose middles have passed */
		double at = tx_t0 + (tx_bit + 0.5) * T;
		if (at > (double)hc) break;
		if (tx_bit == 0) {
			if (tx_line) { tx_bit = -1; break; }   /* a glitch, not a start bit */
		} else if (tx_bit <= 8) tx_sh = (tx_sh >> 1) | (tx_line << 7);
		else {
			if (tx_line) tx_byte(tx_sh & 0xff, hc);    /* a stop bit: a byte */
			tx_bit = -1; break;                     /* (no stop bit: a framing error) */
		}
		tx_bit++;
	}
	if (tx_bit < 0 && tx_line && !level) { tx_bit = 0; tx_t0 = (double)hc; }
	tx_line = level;
}

/* ---- the line in ----------------------------------------------------------- */
int fuji_rx(unsigned long long hc) {
	if (!fuji_on) return 1;
	double T = bit_hc(), t = (double)hc;
	for (;;) {
		if (!rx_active) {
			if (in_h == in_t) {
				if (hc - rx_checked < 64 && !awaiting) return 1;
				rx_checked = hc;
				now_hc = hc;
				fuji_tx(tx_line, hc);
				pump();
				if (in_h == in_t && awaiting && sock >= 0) hold(hc);
				if (in_h == in_t) return 1;
			}
			/* FujiNet sends as soon as it has a byte, back to back: the
			   frame starts then, not when the CoCo looks */
			if (latency_us < 0) {
				const char *e = getenv("COCONANO_FUJI_LATENCY_US");
				latency_us = e ? atof(e) : 500;
			}
			double at = (double)inq_at[in_h & 0xffff], soonest = tx_last + latency_us * 1e-6 * HCYC_HZ;
			if (at < soonest) at = soonest;
			rx_byte = inq[in_h++ & 0xffff];
			tr("<Fuji", rx_byte, hc);
			rx_t0 = at > rx_end ? at : rx_end;
			rx_active = 1;
		}
		double k = (t - rx_t0) / T;
		if (k < 0) return 1;
		int bit = (int)k;
		if (bit == 0) return 0;                    /* the start bit */
		if (bit <= 8) return (rx_byte >> (bit - 1)) & 1;
		if (bit == 9) return 1;                    /* the stop bit */
		rx_active = 0; rx_end = rx_t0 + 10 * T;    /* and the next, if there is one */
	}
}
