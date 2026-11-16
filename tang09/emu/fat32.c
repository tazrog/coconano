/* fat32.c -- a folder as a FAT32 card image, and the image's changes back.
 *
 * Nano09's OS reads the card as a raw FAT32 volume (its os/fat.asm), so its
 * card folder is laid out as one, in memory: a bare volume (no partition
 * table), 512-byte sectors, files and folders as 8.3 entries -- a name that
 * does not fit gets a PC-style alias (BASE~1.EXT), which the folder keeps as
 * it was.
 *
 * fat_sync() walks the image and brings what the OS did back into the folder:
 * files written or made, folders made, files deleted.  It only writes a file
 * the OS changed since the image was built, and only deletes one the folder
 * still holds as it was then -- so nothing changed in the folder meanwhile is
 * overwritten.
 */
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <ctype.h>
#include <dirent.h>
#include <unistd.h>
#include <sys/stat.h>
#include "fat32.h"

struct fent {                              /* one file or folder put in the image */
	char shortp[512], hostp[1024];         /* GAMES/PACMAN.BIN, games/pacman.bin */
	int  dir, seen;
	uint64_t hash;                         /* the content when last in step */
};
static struct fent *ents; static int nents, cents;
static uint8_t *img; static long img_size;
static uint32_t spc, rsv, fatsz, nclus, next_clus, data0;
static char root_dir[1024];

static uint64_t fnv(const uint8_t *p, long n) {
	uint64_t h = 1469598103934665603ULL;
	for (long i = 0; i < n; i++) { h ^= p[i]; h *= 1099511628211ULL; }
	return h;
}
static void put16(uint8_t *p, unsigned v) { p[0] = v; p[1] = v >> 8; }
static void put32(uint8_t *p, uint32_t v) { p[0] = v; p[1] = v >> 8; p[2] = v >> 16; p[3] = v >> 24; }
static uint32_t get32(const uint8_t *p) { return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }
static unsigned get16(const uint8_t *p) { return p[0] | p[1] << 8; }

static uint8_t *fat_at(uint32_t c) { return img + rsv * 512 + 4 * c; }
static uint32_t fat_get(uint32_t c) { return get32(fat_at(c)) & 0x0fffffff; }
static void fat_set(uint32_t c, uint32_t v) {
	put32(fat_at(c), v);
	put32(img + (rsv + fatsz) * 512 + 4 * c, v);   /* the second FAT */
}
static uint8_t *clus(uint32_t c) { return img + ((long)data0 + (long)(c - 2) * spc) * 512; }
static long csize(void) { return (long)spc * 512; }

static uint32_t alloc(long bytes) {        /* a chain for this many bytes; 0 for none */
	long n = (bytes + csize() - 1) / csize();
	if (n == 0) return 0;
	if (next_clus + n >= nclus + 2) return 0;
	uint32_t first = next_clus;
	for (long i = 0; i < n; i++) fat_set(next_clus + i, i + 1 < n ? next_clus + i + 1 : 0x0fffffff);
	next_clus += n;
	return first;
}
static void write_chain(uint32_t c, const uint8_t *data, long n) {
	for (long off = 0; c >= 2 && c < 0x0ffffff8 && off < n; off += csize(), c = fat_get(c))
		memcpy(clus(c), data + off, n - off < csize() ? n - off : csize());
}

/* ---- 8.3 names ----------------------------------------------------------------- */
static int ok83(int c) { return isalnum(c) || strchr("$%'-_@~`!(){}^#&", c); }
static void name83(const char *n, char out[11], char used[][11], int nused) {
	const char *dot = strrchr(n, '.');
	int bl = dot && dot != n ? (int)(dot - n) : (int)strlen(n);
	int el = dot && dot != n ? (int)strlen(dot + 1) : 0;
	int fits = bl >= 1 && bl <= 8 && el <= 3;
	for (int i = 0; i < bl && fits; i++) if (!ok83((unsigned char)n[i])) fits = 0;
	for (int i = 0; i < el && fits; i++) if (!ok83((unsigned char)dot[1 + i])) fits = 0;
	memset(out, ' ', 11);
	if (fits) {
		for (int i = 0; i < bl; i++) out[i] = toupper((unsigned char)n[i]);
		for (int i = 0; i < el; i++) out[8 + i] = toupper((unsigned char)dot[1 + i]);
	} else {                               /* BASE~N.EXT */
		char b[9] = {0}, e[4] = {0}; int k = 0;
		for (int i = 0; i < bl && k < 6; i++) if (ok83((unsigned char)n[i])) b[k++] = toupper((unsigned char)n[i]);
		if (!k) b[k++] = '_';
		k = 0;
		for (int i = 0; i < el && k < 3; i++) if (ok83((unsigned char)dot[1 + i])) e[k++] = toupper((unsigned char)dot[1 + i]);
		for (int t = 1; t < 100; t++) {
			char a[16]; snprintf(a, sizeof a, "%s~%d", b, t);
			memset(out, ' ', 11);
			memcpy(out, a, strlen(a) > 8 ? 8 : strlen(a));
			memcpy(out + 8, e, strlen(e));
			int clash = 0;
			for (int u = 0; u < nused; u++) if (!memcmp(used[u], out, 11)) clash = 1;
			if (!clash) break;
		}
	}
}
static void short_str(const char n11[11], char *out) {   /* "PACMAN  BIN" -> "PACMAN.BIN" */
	int k = 0;
	for (int i = 0; i < 8 && n11[i] != ' '; i++) out[k++] = n11[i];
	if (n11[8] != ' ') { out[k++] = '.'; for (int i = 8; i < 11 && n11[i] != ' '; i++) out[k++] = n11[i]; }
	out[k] = 0;
}

static struct fent *ent_add(void) {
	if (nents == cents) { cents = cents ? cents * 2 : 256; ents = realloc(ents, cents * sizeof *ents); }
	memset(&ents[nents], 0, sizeof *ents);
	return &ents[nents++];
}

static void dirent_put(uint8_t *e, const char n11[11], int attr, uint32_t c, uint32_t size) {
	memset(e, 0, 32);
	memcpy(e, n11, 11);
	e[11] = attr;
	put16(e + 14, 0x0000); put16(e + 16, 0x5b59);       /* 2025-10-25, the date the card was made */
	put16(e + 18, 0x5b59); put16(e + 22, 0); put16(e + 24, 0x5b59);
	put16(e + 20, c >> 16); put16(e + 26, c & 0xffff);
	put32(e + 28, size);
}

static int name_cmp(const void *a, const void *b) { return strcasecmp(*(char *const *)a, *(char *const *)b); }

/* one folder into the image; its cluster `self` is given, its entries returned */
static uint32_t build_dir(const char *host, const char *shortp, const char *hostrel, uint32_t self, uint32_t parent, int root) {
	DIR *d = opendir(host);
	char **names = NULL; int nn = 0, cn = 0;
	struct dirent *de;
	while (d && (de = readdir(d))) {
		if (de->d_name[0] == '.') continue;
		if (nn == cn) { cn = cn ? cn * 2 : 64; names = realloc(names, cn * sizeof *names); }
		names[nn++] = strdup(de->d_name);
	}
	if (d) closedir(d);
	qsort(names, nn, sizeof *names, name_cmp);
	long cap = (nn + 3) * 32;
	uint8_t *buf = calloc(1, cap + csize());
	char (*used)[11] = calloc(nn + 1, 11);
	int ne = 0, nused = 0;
	if (root) { char lab[11]; memcpy(lab, "TANG09     ", 11); dirent_put(buf, lab, 0x08, 0, 0); ne = 1; }
	else {
		char dot[11], dd[11]; memset(dot, ' ', 11); memset(dd, ' ', 11); dot[0] = '.'; dd[0] = dd[1] = '.';
		dirent_put(buf, dot, 0x10, self, 0);
		dirent_put(buf + 32, dd, 0x10, parent == 2 ? 0 : parent, 0);
		ne = 2;
	}
	for (int i = 0; i < nn; i++) {
		char hp[2048]; snprintf(hp, sizeof hp, "%s/%s", host, names[i]);
		struct stat st;
		if (stat(hp, &st) != 0 || (!S_ISDIR(st.st_mode) && !S_ISREG(st.st_mode))) continue;
		char n11[11]; name83(names[i], n11, used, nused);
		memcpy(used[nused++], n11, 11);
		char sn[13]; short_str(n11, sn);
		struct fent *f = ent_add();
		snprintf(f->shortp, sizeof f->shortp, "%s%s%s", shortp, *shortp ? "/" : "", sn);
		snprintf(f->hostp, sizeof f->hostp, "%s%s%s", hostrel, *hostrel ? "/" : "", names[i]);
		int fi = nents - 1;
		if (S_ISDIR(st.st_mode)) {
			ents[fi].dir = 1;
			uint32_t c = alloc(csize());   /* its first cluster now; more if it needs them */
			if (!c) continue;
			char sp[512], hr[1024];
			snprintf(sp, sizeof sp, "%s", ents[fi].shortp); snprintf(hr, sizeof hr, "%s", ents[fi].hostp);
			build_dir(hp, sp, hr, c, self, 0);
			dirent_put(buf + ne * 32, n11, 0x10, c, 0);
		} else {
			uint8_t *data = malloc(st.st_size ? st.st_size : 1);
			FILE *fp = fopen(hp, "rb");
			long n = fp ? (long)fread(data, 1, st.st_size, fp) : 0;
			if (fp) fclose(fp);
			uint32_t c = alloc(n);
			if (n && !c) { free(data); continue; }   /* the image is full */
			write_chain(c, data, n);
			ents[fi].hash = fnv(data, n);
			free(data);
			dirent_put(buf + ne * 32, n11, 0x20, c, (uint32_t)n);
		}
		ne++;
	}
	/* the directory's own clusters: the first is `self`, more chained on */
	long need = ((long)(ne + 1) * 32 + csize() - 1) / csize();
	uint32_t c = self, last = self;
	for (long k = 1; k < need; k++) { uint32_t n2 = alloc(csize()); fat_set(last, n2); last = n2; }
	fat_set(last, 0x0fffffff);
	write_chain(c, buf, (long)(ne + 1) * 32);
	for (int i = 0; i < nn; i++) free(names[i]);
	free(names); free(buf); free(used);
	return self;
}

static long tree_bytes(const char *host) {
	DIR *d = opendir(host);
	long t = 0; struct dirent *de;
	while (d && (de = readdir(d))) {
		if (de->d_name[0] == '.') continue;
		char hp[2048]; snprintf(hp, sizeof hp, "%s/%s", host, de->d_name);
		struct stat st;
		if (stat(hp, &st)) continue;
		if (S_ISDIR(st.st_mode)) t += tree_bytes(hp) + 4096;
		else if (S_ISREG(st.st_mode)) t += st.st_size + 4096;
	}
	if (d) closedir(d);
	return t;
}

uint8_t *fat_build(const char *root, long *size_out) {
	free(img); img = NULL; nents = 0;
	snprintf(root_dir, sizeof root_dir, "%s", root);
	long want = tree_bytes(root) * 5 / 4 + (32L << 20);
	long mb = want >> 20;
	if (mb < 64) mb = 64;
	if (mb > 2048) mb = 2048;
	img_size = mb << 20;
	img = calloc(1, img_size);
	if (!img) return NULL;
	long sectors = img_size / 512;
	spc = mb <= 256 ? 1 : 8;
	if (getenv("FAT_SPC")) spc = (uint32_t)atoi(getenv("FAT_SPC"));   /* tests: other cluster sizes */
	rsv = 32;
	nclus = (uint32_t)(sectors / spc);
	fatsz = (uint32_t)((nclus + 2) * 4 + 511) / 512;
	data0 = rsv + 2 * fatsz;
	nclus = (uint32_t)((sectors - data0) / spc);
	/* the boot sector */
	uint8_t *b = img;
	b[0] = 0xeb; b[1] = 0x58; b[2] = 0x90; memcpy(b + 3, "MSWIN4.1", 8);
	put16(b + 11, 512); b[13] = spc; put16(b + 14, rsv); b[16] = 2;
	put16(b + 17, 0); put16(b + 19, 0); b[21] = 0xf8; put16(b + 22, 0);
	put16(b + 24, 63); put16(b + 26, 255); put32(b + 28, 0); put32(b + 32, (uint32_t)sectors);
	put32(b + 36, fatsz); put16(b + 40, 0); put16(b + 42, 0); put32(b + 44, 2);
	put16(b + 48, 1); put16(b + 50, 6); b[64] = 0x80; b[66] = 0x29; put32(b + 67, 0x0c0c0a09);
	memcpy(b + 71, "TANG09     ", 11); memcpy(b + 82, "FAT32   ", 8);
	b[510] = 0x55; b[511] = 0xaa;
	memcpy(img + 6 * 512, img, 512);           /* the backup boot sector */
	uint8_t *fi = img + 512;                   /* FSInfo: the counts left as unknown */
	put32(fi, 0x41615252); put32(fi + 484, 0x61417272); put32(fi + 488, 0xffffffff); put32(fi + 492, 0xffffffff);
	fi[510] = 0x55; fi[511] = 0xaa;
	fat_set(0, 0x0ffffff8); fat_set(1, 0x0fffffff);
	next_clus = 3;
	fat_set(2, 0x0fffffff);
	build_dir(root, "", "", 2, 2, 1);
	*size_out = img_size;
	return img;
}

/* ---- back into the folder ---------------------------------------------------------- */
static struct fent *find_short(const char *sp) {
	for (int i = 0; i < nents; i++) if (!strcasecmp(ents[i].shortp, sp)) return &ents[i];
	return NULL;
}
static uint8_t *read_chain(uint32_t c, long n) {
	uint8_t *d = malloc(n ? n : 1);
	long off = 0;
	for (; c >= 2 && c < 0x0ffffff8 && c < nclus + 2 && off < n; c = fat_get(c)) {
		long k = n - off < csize() ? n - off : csize();
		memcpy(d + off, clus(c), k); off += k;
	}
	if (off < n) memset(d + off, 0, n - off);
	return d;
}
static int host_matches(const char *path, uint64_t h) {    /* does the folder still hold this? */
	FILE *f = fopen(path, "rb");
	if (!f) return 0;
	fseek(f, 0, SEEK_END); long n = ftell(f); rewind(f);
	uint8_t *d = malloc(n ? n : 1);
	long r = (long)fread(d, 1, n, f); fclose(f);
	int ok = r == n && fnv(d, n) == h;
	free(d);
	return ok;
}
static int sync_dir(uint32_t c, const char *shortp, const char *hostrel, int depth) {
	int changed = 0;
	if (depth > 8) return 0;
	for (; c >= 2 && c < 0x0ffffff8 && c < nclus + 2; c = fat_get(c)) {
		uint8_t *e = clus(c);
		for (long k = 0; k < csize(); k += 32, e += 32) {
			if (e[0] == 0) return changed;
			if (e[0] == 0xe5 || e[11] == 0x0f || (e[11] & 0x08) || e[0] == '.') continue;
			char sn[13]; short_str((const char *)e, sn);
			char sp[512]; snprintf(sp, sizeof sp, "%s%s%s", shortp, *shortp ? "/" : "", sn);
			uint32_t fc = ((uint32_t)get16(e + 20) << 16) | get16(e + 26);
			struct fent *f = find_short(sp);
			char hr[1024];
			if (f) snprintf(hr, sizeof hr, "%s", f->hostp);
			else snprintf(hr, sizeof hr, "%s%s%s", hostrel, *hostrel ? "/" : "", sn);
			char hp[2100]; snprintf(hp, sizeof hp, "%s/%s", root_dir, hr);
			if (!f) { f = ent_add(); snprintf(f->shortp, sizeof f->shortp, "%s", sp); snprintf(f->hostp, sizeof f->hostp, "%s", hr); }
			f->seen = 1;
			if (e[11] & 0x10) {
				f->dir = 1;
				mkdir(hp, 0755);
				char sp2[512], hr2[1024]; snprintf(sp2, sizeof sp2, "%s", sp); snprintf(hr2, sizeof hr2, "%s", hr);
				changed |= sync_dir(fc, sp2, hr2, depth + 1);
			} else {
				long n = (long)get32(e + 28);
				uint8_t *d = read_chain(fc, n);
				uint64_t h = fnv(d, n);
				if (h != f->hash) {            /* the OS changed it: to the folder */
					FILE *fp = fopen(hp, "wb");
					if (fp) { fwrite(d, 1, n, fp); fclose(fp); f->hash = h; changed = 1; }
				}
				free(d);
			}
		}
	}
	return changed;
}

int fat_sync(void) {
	if (!img) return 0;
	for (int i = 0; i < nents; i++) ents[i].seen = 0;
	int changed = sync_dir(2, "", "", 0);
	for (int i = nents - 1; i >= 0; i--) {    /* deleted on the card: deleted here */
		if (ents[i].seen) continue;
		char hp[2100]; snprintf(hp, sizeof hp, "%s/%s", root_dir, ents[i].hostp);
		if (ents[i].dir) { if (rmdir(hp) == 0) changed = 1; }
		else if (host_matches(hp, ents[i].hash)) { unlink(hp); changed = 1; }
		ents[i] = ents[--nents];
	}
	return changed;
}
