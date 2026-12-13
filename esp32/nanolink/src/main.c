/* NanoLink: the CoCo Nano's Becker port, over WiFi to a DriveWire server.
 *
 * The NanoLink edition of the CoCo Nano's firmware (docs/nanolink.md) puts a
 * Becker port at $FF41-$FF42 on a UART to the REV 7 board's ESP32-DevKitC:
 * 1,000,000 baud, 8N1, both lines inverted (low is mark), on the two pins
 * FujiNet uses for the bit-banger.  This firmware, flashed to the DevKitC in
 * FujiNet's place, carries those bytes to a DriveWire server on a PC:
 *
 *   WiFi (the default): a TCP connection to the server -- pyDriveWire with
 *       --accept --port 65504 --hdbdos, or DriveWire 4's TCP Becker port --
 *       made again by itself whenever it drops.
 *   USB: the DevKitC's own USB serial port (UART0) at 921,600 baud, for a
 *       server on the PC it is plugged into, with no WiFi at all.  The log
 *       is off in this mode, since it would land in DriveWire.
 *
 * Setup: with no network saved, or with the BOOT button held while it
 * starts, it is a WiFi access point, NanoLink-XXXX (password "nanolink"),
 * whose page at http://192.168.4.1 takes the network, the server's address
 * and the transport, saved in NVS.  The same page is served on the home
 * network once it has joined it, and if the network cannot be joined in 30 s
 * the access point comes up beside it, so a wrong password can be put right.
 *
 * Pins: the UART on GPIO 33 (in, from FPGA pin 71) and GPIO 21 (out, to FPGA
 * pin 72), as FujiNet's DevKitC pin map has them.  GPIO 15 (FujiNet's card
 * detect), the SD card's pins and GPIO 14 are left alone.  GPIO 0 is only
 * read, at start-up: the DevKitC's BOOT button.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "freertos/event_groups.h"
#include "esp_system.h"
#include "esp_event.h"
#include "esp_log.h"
#include "esp_mac.h"
#include "esp_netif.h"
#include "esp_wifi.h"
#include "esp_http_server.h"
#include "nvs_flash.h"
#include "nvs.h"
#include "driver/uart.h"
#include "driver/gpio.h"
#include "lwip/sockets.h"
#include "lwip/netdb.h"
#include <fcntl.h>
#include <errno.h>

static const char *TAG = "nanolink";

#define LINK_UART   UART_NUM_2
#define LINK_RX     GPIO_NUM_33        /* from FPGA pin 71: the CoCo's out */
#define LINK_TX     GPIO_NUM_21        /* to FPGA pin 72: the CoCo's in */
#define LINK_BAUD   1000000
#define USB_UART    UART_NUM_0
#define USB_BAUD    921600
#define BOOT_BTN    GPIO_NUM_0
#define AP_PASS     "nanolink"
#define JOIN_WAIT_MS 30000

enum { T_WIFI = 0, T_USB = 1 };

static struct {
	char ssid[33], pass[65], host[64];
	int  port, transport;
} cfg;

static volatile int sock = -1;         /* the server, over WiFi */
static volatile int link_state;        /* 0 none, 1 connecting, 2 connected */
static volatile uint32_t n_to_srv, n_from_srv, n_connects;
static volatile int flush_link;        /* coco_task empties the UART: it holds its lock */
static EventGroupHandle_t net_ev;
#define GOT_IP BIT0
static esp_netif_t *sta_netif, *ap_netif;
static int ap_on;

/* ---- settings, in NVS ------------------------------------------------------ */
static void cfg_load(void) {
	memset(&cfg, 0, sizeof cfg);
	cfg.port = 65504;
	nvs_handle_t h;
	if (nvs_open("nanolink", NVS_READONLY, &h) != ESP_OK) return;
	size_t l;
	l = sizeof cfg.ssid; nvs_get_str(h, "ssid", cfg.ssid, &l);
	l = sizeof cfg.pass; nvs_get_str(h, "pass", cfg.pass, &l);
	l = sizeof cfg.host; nvs_get_str(h, "host", cfg.host, &l);
	int32_t v;
	if (nvs_get_i32(h, "port", &v) == ESP_OK && v > 0 && v < 65536) cfg.port = v;
	if (nvs_get_i32(h, "transport", &v) == ESP_OK) cfg.transport = v == T_USB ? T_USB : T_WIFI;
	nvs_close(h);
}

static esp_err_t cfg_save(void) {
	nvs_handle_t h;
	esp_err_t e = nvs_open("nanolink", NVS_READWRITE, &h);
	if (e != ESP_OK) return e;
	nvs_set_str(h, "ssid", cfg.ssid);
	nvs_set_str(h, "pass", cfg.pass);
	nvs_set_str(h, "host", cfg.host);
	nvs_set_i32(h, "port", cfg.port);
	nvs_set_i32(h, "transport", cfg.transport);
	e = nvs_commit(h);
	nvs_close(h);
	return e;
}

/* ---- the UARTs --------------------------------------------------------------- */
static void link_uart_init(void) {
	uart_config_t c = {
		.baud_rate = LINK_BAUD, .data_bits = UART_DATA_8_BITS,
		.parity = UART_PARITY_DISABLE, .stop_bits = UART_STOP_BITS_1,
		.flow_ctrl = UART_HW_FLOWCTRL_DISABLE, .source_clk = UART_SCLK_DEFAULT,
	};
	ESP_ERROR_CHECK(uart_driver_install(LINK_UART, 4096, 4096, 0, NULL, 0));
	ESP_ERROR_CHECK(uart_param_config(LINK_UART, &c));
	ESP_ERROR_CHECK(uart_set_pin(LINK_UART, LINK_TX, LINK_RX, UART_PIN_NO_CHANGE, UART_PIN_NO_CHANGE));
	/* the FPGA's pins are inverted, as for FujiNet: low is mark */
	ESP_ERROR_CHECK(uart_set_line_inverse(LINK_UART, UART_SIGNAL_TXD_INV | UART_SIGNAL_RXD_INV));
	/* a DriveWire command is a few bytes: hand them on 2 bit-times after the
	   last, not when the FIFO's default 120 have come */
	uart_set_rx_full_threshold(LINK_UART, 16);
	uart_set_rx_timeout(LINK_UART, 2);
}

static void usb_uart_init(void) {
	uart_config_t c = {
		.baud_rate = USB_BAUD, .data_bits = UART_DATA_8_BITS,
		.parity = UART_PARITY_DISABLE, .stop_bits = UART_STOP_BITS_1,
		.flow_ctrl = UART_HW_FLOWCTRL_DISABLE, .source_clk = UART_SCLK_DEFAULT,
	};
	uart_driver_install(USB_UART, 4096, 4096, 0, NULL, 0);
	uart_param_config(USB_UART, &c);
	uart_set_rx_full_threshold(USB_UART, 16);
	uart_set_rx_timeout(USB_UART, 2);
}

/* read what has come in: wait for one byte, then take what else is there */
static int uart_take(uart_port_t u, uint8_t *b, int max, TickType_t wait) {
	int n = uart_read_bytes(u, b, 1, wait);
	if (n <= 0) return 0;
	size_t more = 0;
	uart_get_buffered_data_len(u, &more);
	if (more > (size_t)(max - 1)) more = max - 1;
	if (more) {
		int m = uart_read_bytes(u, b + 1, more, 0);
		if (m > 0) n += m;
	}
	return n;
}

/* ---- the bridge ------------------------------------------------------------- */
/* the CoCo to the server */
static void coco_task(void *arg) {
	uint8_t b[512];
	for (;;) {
		if (flush_link) { uart_flush_input(LINK_UART); flush_link = 0; }
		int n = uart_take(LINK_UART, b, sizeof b, pdMS_TO_TICKS(100));
		if (n <= 0) continue;
		if (cfg.transport == T_USB) {
			uart_write_bytes(USB_UART, b, n);
			n_to_srv += n;
			continue;
		}
		int s = sock;
		if (s < 0) continue;                   /* no server: DriveWire will ask again */
		int off = 0;
		while (off < n) {
			int w = send(s, b + off, n - off, 0);
			if (w <= 0) { shutdown(s, SHUT_RDWR); break; }
			off += w;
		}
		n_to_srv += off;
	}
}

/* the server to the CoCo, over USB */
static void usb_task(void *arg) {
	uint8_t b[512];
	for (;;) {
		int n = uart_take(USB_UART, b, sizeof b, pdMS_TO_TICKS(100));
		if (n > 0) { uart_write_bytes(LINK_UART, b, n); n_from_srv += n; }
	}
}

static int server_connect(void) {
	char port[8];
	snprintf(port, sizeof port, "%d", cfg.port);
	struct addrinfo hint = { .ai_family = AF_INET, .ai_socktype = SOCK_STREAM }, *ai = NULL;
	if (getaddrinfo(cfg.host, port, &hint, &ai) != 0 || !ai) return -1;
	int s = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
	if (s < 0) { freeaddrinfo(ai); return -1; }
	struct timeval tv = { .tv_sec = 5 };
	setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv);
	/* connect with a 5 s limit, so a server that never answers is tried again */
	int fl = fcntl(s, F_GETFL, 0);
	fcntl(s, F_SETFL, fl | O_NONBLOCK);
	int r = connect(s, ai->ai_addr, ai->ai_addrlen);
	freeaddrinfo(ai);
	if (r != 0 && errno == EINPROGRESS) {
		fd_set w; FD_ZERO(&w); FD_SET(s, &w);
		struct timeval ct = { .tv_sec = 5 };
		int err = 0; socklen_t el = sizeof err;
		if (select(s + 1, NULL, &w, NULL, &ct) == 1 &&
		    getsockopt(s, SOL_SOCKET, SO_ERROR, &err, &el) == 0 && err == 0) r = 0;
	}
	if (r != 0) { close(s); return -1; }
	fcntl(s, F_SETFL, fl);
	int one = 1;
	setsockopt(s, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
	setsockopt(s, SOL_SOCKET, SO_KEEPALIVE, &one, sizeof one);
	int idle = 10, intvl = 5, cnt = 3;
	setsockopt(s, IPPROTO_TCP, TCP_KEEPIDLE, &idle, sizeof idle);
	setsockopt(s, IPPROTO_TCP, TCP_KEEPINTVL, &intvl, sizeof intvl);
	setsockopt(s, IPPROTO_TCP, TCP_KEEPCNT, &cnt, sizeof cnt);
	return s;
}

/* the server to the CoCo, over WiFi: the connection kept up */
static void server_task(void *arg) {
	uint8_t b[1024];
	for (;;) {
		if (!cfg.host[0]) { vTaskDelay(pdMS_TO_TICKS(1000)); continue; }
		xEventGroupWaitBits(net_ev, GOT_IP, pdFALSE, pdTRUE, portMAX_DELAY);
		link_state = 1;
		int s = server_connect();
		if (s < 0) {
			link_state = 0;
			vTaskDelay(pdMS_TO_TICKS(2000));
			continue;
		}
		ESP_LOGI(TAG, "connected to %s:%d", cfg.host, cfg.port);
		/* nothing half-sent from before. Not uart_flush_input() here: coco_task,
		   higher in priority on this core, holds the UART's lock almost all the
		   time, so this task would wait for it for ever, connected but silent. */
		flush_link = 1;
		n_connects++;
		sock = s; link_state = 2;
		for (;;) {
			int n = recv(s, b, sizeof b, 0);
			if (n <= 0) break;
			uart_write_bytes(LINK_UART, b, n);
			n_from_srv += n;
		}
		sock = -1; link_state = 0;
		close(s);
		ESP_LOGW(TAG, "the server went away; again in 2 s");
		vTaskDelay(pdMS_TO_TICKS(2000));
	}
}

/* ---- WiFi --------------------------------------------------------------------- */
static void start_ap(void) {
	if (ap_on) return;
	uint8_t mac[6];
	esp_read_mac(mac, ESP_MAC_WIFI_SOFTAP);
	wifi_config_t ap = { 0 };
	int l = snprintf((char *)ap.ap.ssid, sizeof ap.ap.ssid, "NanoLink-%02X%02X", mac[4], mac[5]);
	ap.ap.ssid_len = l;
	strcpy((char *)ap.ap.password, AP_PASS);
	ap.ap.authmode = WIFI_AUTH_WPA2_PSK;
	ap.ap.max_connection = 2;
	ap.ap.channel = 1;
	esp_wifi_set_mode(cfg.ssid[0] ? WIFI_MODE_APSTA : WIFI_MODE_AP);
	esp_wifi_set_config(WIFI_IF_AP, &ap);
	ap_on = 1;
	ESP_LOGI(TAG, "setup: join %s (password %s), then http://192.168.4.1", ap.ap.ssid, AP_PASS);
}

static void on_wifi(void *arg, esp_event_base_t base, int32_t id, void *data) {
	if (base == WIFI_EVENT && id == WIFI_EVENT_STA_START) {
		esp_wifi_connect();
	} else if (base == WIFI_EVENT && id == WIFI_EVENT_STA_DISCONNECTED) {
		xEventGroupClearBits(net_ev, GOT_IP);
		esp_wifi_connect();                    /* and again, for as long as it takes */
	} else if (base == IP_EVENT && id == IP_EVENT_STA_GOT_IP) {
		ip_event_got_ip_t *e = data;
		ESP_LOGI(TAG, "on the network as " IPSTR, IP2STR(&e->ip_info.ip));
		xEventGroupSetBits(net_ev, GOT_IP);
	}
}

static void wifi_start(int setup) {
	ESP_ERROR_CHECK(esp_netif_init());
	ESP_ERROR_CHECK(esp_event_loop_create_default());
	sta_netif = esp_netif_create_default_wifi_sta();
	ap_netif = esp_netif_create_default_wifi_ap();
	esp_netif_set_hostname(sta_netif, "nanolink");
	wifi_init_config_t wc = WIFI_INIT_CONFIG_DEFAULT();
	ESP_ERROR_CHECK(esp_wifi_init(&wc));
	esp_wifi_set_storage(WIFI_STORAGE_RAM);
	esp_event_handler_instance_register(WIFI_EVENT, ESP_EVENT_ANY_ID, on_wifi, NULL, NULL);
	esp_event_handler_instance_register(IP_EVENT, IP_EVENT_STA_GOT_IP, on_wifi, NULL, NULL);
	if (cfg.ssid[0]) {
		wifi_config_t sta = { 0 };
		strncpy((char *)sta.sta.ssid, cfg.ssid, sizeof sta.sta.ssid);
		strncpy((char *)sta.sta.password, cfg.pass, sizeof sta.sta.password);
		sta.sta.threshold.authmode = cfg.pass[0] ? WIFI_AUTH_WEP : WIFI_AUTH_OPEN;
		esp_wifi_set_mode(WIFI_MODE_STA);
		esp_wifi_set_config(WIFI_IF_STA, &sta);
	}
	if (setup || !cfg.ssid[0]) start_ap();
	ESP_ERROR_CHECK(esp_wifi_start());
	esp_wifi_set_ps(WIFI_PS_NONE);              /* power saving costs each reply ~100 ms */
}

/* ---- the setup page ----------------------------------------------------------- */
static void html_esc(char *out, size_t n, const char *in) {
	size_t o = 0;
	for (; *in && o + 7 < n; in++) {
		const char *r = NULL;
		switch (*in) {
		case '<': r = "&lt;"; break; case '>': r = "&gt;"; break;
		case '&': r = "&amp;"; break; case '"': r = "&quot;"; break;
		case '\'': r = "&#39;"; break;
		}
		if (r) { strcpy(out + o, r); o += strlen(r); } else out[o++] = *in;
	}
	out[o] = 0;
}

static void url_dec(char *s) {
	char *o = s;
	for (; *s; s++) {
		if (*s == '+') *o++ = ' ';
		else if (*s == '%' && isxdigit((unsigned char)s[1]) && isxdigit((unsigned char)s[2])) {
			char h[3] = { s[1], s[2], 0 };
			*o++ = (char)strtol(h, NULL, 16);
			s += 2;
		} else *o++ = *s;
	}
	*o = 0;
}

static esp_err_t page_get(httpd_req_t *r) {
	static const char *st[] = { "not connected", "connecting", "connected" };
	char ssid[200], host[400], ip[20] = "-";
	html_esc(ssid, sizeof ssid, cfg.ssid);
	html_esc(host, sizeof host, cfg.host);
	esp_netif_ip_info_t ii;
	if ((xEventGroupGetBits(net_ev) & GOT_IP) && esp_netif_get_ip_info(sta_netif, &ii) == ESP_OK)
		snprintf(ip, sizeof ip, IPSTR, IP2STR(&ii.ip));
	char *p = malloc(4096);
	if (!p) return ESP_FAIL;
	snprintf(p, 4096,
		"<!DOCTYPE html><html><head><meta charset=utf-8>"
		"<meta name=viewport content='width=device-width,initial-scale=1'>"
		"<title>NanoLink</title><style>body{font-family:sans-serif;max-width:30em;margin:1em auto;padding:0 1em}"
		"label{display:block;margin-top:.8em}input,select{width:100%%;font-size:1em;padding:.3em}"
		"button{margin-top:1em;font-size:1em;padding:.4em 1.2em}td{padding-right:1em}</style></head><body>"
		"<h1>NanoLink</h1><p>The CoCo Nano's Becker port, to a DriveWire server.</p>"
		"<table><tr><td>Network</td><td>%s</td></tr><tr><td>Address</td><td>%s</td></tr>"
		"<tr><td>Server</td><td>%s</td></tr><tr><td>Bytes</td><td>%lu to the server, %lu from it</td></tr></table>"
		"<form method=post action=/save>"
		"<label>WiFi network<input name=ssid maxlength=32 value=\"%s\"></label>"
		"<label>Password (blank: keep the saved one)<input name=pass type=password maxlength=64></label>"
		"<label>DriveWire server: the PC's name or address<input name=host maxlength=63 value=\"%s\"></label>"
		"<label>Port<input name=port type=number min=1 max=65535 value=%d></label>"
		"<label>Transport<select name=transport>"
		"<option value=0%s>WiFi: TCP to the server</option>"
		"<option value=1%s>USB: the DevKitC's USB port, 921,600 baud</option></select></label>"
		"<button>Save and restart</button></form></body></html>",
		cfg.ssid[0] ? ssid : "(none saved)", ip,
		cfg.transport == T_USB ? "USB" : st[link_state],
		(unsigned long)n_to_srv, (unsigned long)n_from_srv,
		ssid, host, cfg.port,
		cfg.transport == T_WIFI ? " selected" : "", cfg.transport == T_USB ? " selected" : "");
	httpd_resp_set_type(r, "text/html");
	esp_err_t e = httpd_resp_sendstr(r, p);
	free(p);
	return e;
}

static void restart_task(void *arg) {
	vTaskDelay(pdMS_TO_TICKS(1000));
	esp_restart();
}

static esp_err_t page_save(httpd_req_t *r) {
	char body[512];
	int len = r->content_len < (int)sizeof body - 1 ? r->content_len : (int)sizeof body - 1, got = 0;
	while (got < len) {
		int n = httpd_req_recv(r, body + got, len - got);
		if (n <= 0) return ESP_FAIL;
		got += n;
	}
	body[got] = 0;
	char v[200];
	if (httpd_query_key_value(body, "ssid", v, sizeof v) == ESP_OK) { url_dec(v); strlcpy(cfg.ssid, v, sizeof cfg.ssid); }
	if (httpd_query_key_value(body, "pass", v, sizeof v) == ESP_OK) { url_dec(v); if (v[0]) strlcpy(cfg.pass, v, sizeof cfg.pass); }
	if (httpd_query_key_value(body, "host", v, sizeof v) == ESP_OK) { url_dec(v); strlcpy(cfg.host, v, sizeof cfg.host); }
	if (httpd_query_key_value(body, "port", v, sizeof v) == ESP_OK) { int p = atoi(v); if (p > 0 && p < 65536) cfg.port = p; }
	if (httpd_query_key_value(body, "transport", v, sizeof v) == ESP_OK) cfg.transport = atoi(v) == T_USB ? T_USB : T_WIFI;
	esp_err_t e = cfg_save();
	httpd_resp_set_type(r, "text/html");
	httpd_resp_sendstr(r, e == ESP_OK
		? "<!DOCTYPE html><meta charset=utf-8><p>Saved. NanoLink is restarting with the new settings.</p>"
		: "<!DOCTYPE html><meta charset=utf-8><p>Could not save the settings.</p>");
	if (e == ESP_OK) xTaskCreate(restart_task, "restart", 2048, NULL, 5, NULL);
	return ESP_OK;
}

static void web_start(void) {
	httpd_config_t c = HTTPD_DEFAULT_CONFIG();
	httpd_handle_t h;
	if (httpd_start(&h, &c) != ESP_OK) return;
	httpd_uri_t g = { .uri = "/", .method = HTTP_GET, .handler = page_get };
	httpd_uri_t s = { .uri = "/save", .method = HTTP_POST, .handler = page_save };
	httpd_register_uri_handler(h, &g);
	httpd_register_uri_handler(h, &s);
}

/* ---- start ------------------------------------------------------------------- */
void app_main(void) {
	esp_err_t e = nvs_flash_init();
	if (e == ESP_ERR_NVS_NO_FREE_PAGES || e == ESP_ERR_NVS_NEW_VERSION_FOUND) {
		nvs_flash_erase();
		nvs_flash_init();
	}
	cfg_load();
	net_ev = xEventGroupCreate();

	/* the BOOT button held as it starts: the setup access point */
	gpio_config_t b = { .pin_bit_mask = 1ULL << BOOT_BTN, .mode = GPIO_MODE_INPUT, .pull_up_en = 1 };
	gpio_config(&b);
	vTaskDelay(pdMS_TO_TICKS(50));
	int setup = gpio_get_level(BOOT_BTN) == 0;

	ESP_LOGI(TAG, "NanoLink: %s, server %s:%d%s", cfg.transport == T_USB ? "USB" : "WiFi",
	         cfg.host[0] ? cfg.host : "(none)", cfg.port, setup ? ", setup (BOOT held)" : "");
	link_uart_init();
	if (cfg.transport == T_USB) {
		/* UART0 is DriveWire's now: no more log on it */
		ESP_LOGI(TAG, "USB transport: the log stops here");
		vTaskDelay(pdMS_TO_TICKS(20));
		esp_log_level_set("*", ESP_LOG_NONE);
		usb_uart_init();
		xTaskCreatePinnedToCore(usb_task, "usb", 4096, NULL, 10, NULL, 1);
	}
	xTaskCreatePinnedToCore(coco_task, "coco", 4096, NULL, 10, NULL, 1);
	wifi_start(setup);
	web_start();
	if (cfg.transport == T_WIFI)
		xTaskCreatePinnedToCore(server_task, "server", 4096, NULL, 9, NULL, 1);

	/* the network not joined in 30 s: the access point as well, to fix it */
	if (cfg.ssid[0] && !ap_on &&
	    !(xEventGroupWaitBits(net_ev, GOT_IP, pdFALSE, pdTRUE, pdMS_TO_TICKS(JOIN_WAIT_MS)) & GOT_IP)) {
		ESP_LOGW(TAG, "could not join %s", cfg.ssid);
		start_ap();
	}
}
