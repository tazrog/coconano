/*
 * fujinet.h - minimal declarations for the CoCo build of fujinet-lib
 * (lib/libfujinet-coco.a). Only the calls this program uses are declared.
 * Prototypes match FujiNetWIFI/fujinet-lib fujinet-network.h.
 */
#ifndef FUJINET_H
#define FUJINET_H

#include <cmoc.h>

/* network_open() modes (aux1) */
#define OPEN_MODE_HTTP_GET     0x04
#define OPEN_MODE_HTTP_POST    0x0D

/* network_open() translation (aux2) */
#define OPEN_TRANS_NONE        0x00

/* network_http_set_channel_mode() */
#define HTTP_CHAN_BODY         0
#define HTTP_CHAN_SET_HEADERS  3
#define HTTP_CHAN_POST_DATA    4

/* FujiNet N: status / error codes (lib/network-protocol/status_error_codes.h) */
#define FN_ERR_EOF             136
#define FN_ERR_TIMEOUT         138
#define FN_ERR_GENERAL         144
#define FN_ERR_NOT_FOUND       170
#define FN_ERR_NOT_CONNECTED   207
#define FN_ERR_AUTH            212   /* HTTP 401/402/403 */
#define FN_ERR_CLIENT          214   /* HTTP 400/429 ... */
#define FN_ERR_SERVER          215   /* HTTP 5xx */

/* Status filled in by network_status()/network_read*() */
extern byte fn_device_error;
extern byte fn_network_error;
extern word fn_network_bw;
extern byte fn_network_conn;

/* Raw DriveWire read through the disk ROM's DWRead vector ($D93F).
   Returns 1 when all bytes arrived, 0 on timeout (about 1/4 s). */
byte dwread(byte *buf, word len);
/* Raw DriveWire write through the disk ROM's DWWrite vector ($D941). */
byte dwwrite(const byte *buf, word len);

byte network_init(void);
byte network_open(const char *devicespec, byte mode, byte trans);
byte network_close(const char *devicespec);
byte network_status(const char *devicespec, word *bw, byte *c, byte *err);
int  network_read(const char *devicespec, byte *buf, word len);
int  network_read_nb(const char *devicespec, byte *buf, word len);
byte network_write(const char *devicespec, const byte *buf, word len);
byte network_http_set_channel_mode(const char *devicespec, byte mode);
byte network_http_start_add_headers(const char *devicespec);
byte network_http_add_header(const char *devicespec, const char *header);
byte network_http_end_add_headers(const char *devicespec);

#endif
