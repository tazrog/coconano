/* record.c -- Ctrl-R: the emulator's screen and sound, recorded to an MP4.
 *
 * One picture is taken for every field the CoCo draws, with the sound made in
 * that field, so the video keeps the CoCo's own time -- it stays in step with
 * its sound even if the PC falls behind.  The pictures go to ffmpeg as they
 * come (H.264); the sound goes to a file beside it; when the recording stops
 * the two are joined into one MP4 in the background, and the parts removed:
 *
 *   ~/Videos/CoCo Nano/coconano-YYYYMMDD-HHMMSS.mp4
 *
 * or in the folder given with --videos DIR (the CoCo Nano program's Emulator
 * tab passes the one chosen there), else $COCONANO_VIDEOS.
 *
 * The picture is what the window shows -- the menu too, if it is open -- drawn
 * at 720 lines in the display's shape (4:3, or 16:9 with that setting).
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <signal.h>
#include <sys/stat.h>
#include "emu.h"

static FILE *video, *audio;
static char out_path[1100], video_path[1200], audio_path[1200];
static int rec_x, rec_w, rec_h;
static long frames;

int rec_on(void) { return video != NULL; }

/* a path for the shell, in single quotes */
static void quote(char *out, size_t len, const char *s) {
	size_t k = 0;
	if (k < len - 1) out[k++] = '\'';
	for (; *s && k < len - 6; s++) {
		if (*s == '\'') { memcpy(out + k, "'\\''", 4); k += 4; }
		else out[k++] = *s;
	}
	out[k++] = '\'';
	out[k] = 0;
}

static int have_ffmpeg(void) {
	return system("command -v ffmpeg >/dev/null 2>&1") == 0;
}

static char chosen_dir[1024];
void rec_set_dir(const char *dir) { snprintf(chosen_dir, sizeof chosen_dir, "%s", dir ? dir : ""); }

/* a folder and the folders above it */
static void mkdirs(const char *path) {
	char p[1024];
	snprintf(p, sizeof p, "%s", path);
	for (char *s = p + 1; *s; s++)
		if (*s == '/') { *s = 0; mkdir(p, 0755); *s = '/'; }
	mkdir(p, 0755);
}

static void videos_dir(char *out, int len) {
	const char *e = getenv("COCONANO_VIDEOS"), *h = getenv("HOME");
	if (chosen_dir[0]) e = chosen_dir;
	if (e && *e) { snprintf(out, len, "%s", e); mkdirs(out); return; }
	char v[1000];
	snprintf(v, sizeof v, "%s/Videos", h ? h : ".");
	mkdir(v, 0755);
	snprintf(out, len, "%s/CoCo Nano", v);
	mkdir(out, 0755);
}

/* start recording; 0 if it could not (and why, in err) */
int rec_start(int dvi, int wide, char *err, int errlen) {
	if (video) return 1;
	if (!have_ffmpeg()) { snprintf(err, errlen, "RECORDING NEEDS FFMPEG"); return 0; }
	char dir[1024], stamp[32], q[2600];
	videos_dir(dir, sizeof dir);
	time_t t = time(NULL);
	strftime(stamp, sizeof stamp, "%Y%m%d-%H%M%S", localtime(&t));
	snprintf(out_path, sizeof out_path, "%s/coconano-%s.mp4", dir, stamp);
	snprintf(video_path, sizeof video_path, "%s/.coconano-%s.video.mp4", dir, stamp);
	snprintf(audio_path, sizeof audio_path, "%s/.coconano-%s.audio.raw", dir, stamp);
	audio = fopen(audio_path, "wb");
	if (!audio) { snprintf(err, errlen, "CANNOT WRITE IN %s", dir); return 0; }
	/* the part the window shows: PC MONITOR is the middle 640 */
	rec_x = dvi ? 40 : 0; rec_w = dvi ? 640 : FB_W; rec_h = fb_h;
	int oh = 720, ow = wide && !dvi ? 1280 : 960;
	int hz = m_field_hz_x100();
	quote(q, sizeof q / 2, video_path);
	char cmd[4096];
	snprintf(cmd, sizeof cmd,
	         "ffmpeg -loglevel error -y -f rawvideo -pix_fmt bgr0 -s %dx%d -framerate %d/100 -i - "
	         "-vf scale=%d:%d -c:v libx264 -preset ultrafast -crf 18 -pix_fmt yuv420p %s",
	         rec_w, rec_h, hz, ow, oh, q);
	video = popen(cmd, "w");
	if (!video) {
		fclose(audio); audio = NULL; remove(audio_path);
		snprintf(err, errlen, "FFMPEG WOULD NOT START");
		return 0;
	}
	signal(SIGPIPE, SIG_IGN);           /* ffmpeg gone: a failed write, not the end of the emulator */
	frames = 0;
	return 1;
}

/* one field: its picture and its sound */
void rec_field(const int16_t *samples, int n) {
	if (!video) return;
	int h = fb_h < rec_h ? fb_h : rec_h;
	for (int y = 0; y < rec_h; y++) {
		static uint32_t black[FB_W];
		const uint32_t *row = y < h ? fb + (size_t)y * FB_W + rec_x : black;
		if (fwrite(row, 4, rec_w, video) != (size_t)rec_w) { rec_stop(); return; }
	}
	if (n > 0) fwrite(samples, 2, n, audio);
	frames++;
}

/* stop: the picture finished, then the two joined into the MP4 in the background */
void rec_stop(void) {
	if (!video) return;
	int rc = pclose(video);
	video = NULL;
	fclose(audio);
	audio = NULL;
	if (rc != 0 || frames == 0) {
		fprintf(stderr, "coconano-emu: the recording failed (ffmpeg %d)\n", rc);
		remove(video_path); remove(audio_path);
		return;
	}
	char qv[2600], qa[2600], qo[2600], cmd[8400];
	quote(qv, sizeof qv, video_path);
	quote(qa, sizeof qa, audio_path);
	quote(qo, sizeof qo, out_path);
	snprintf(cmd, sizeof cmd,
	         "(ffmpeg -loglevel error -y -i %s -f s16le -ar %d -ac 1 -i %s -c:v copy -c:a aac -b:a 160k "
	         "-shortest -movflags +faststart %s && rm -f %s %s) </dev/null >/dev/null 2>&1 &",
	         qv, AUDIO_RATE, qa, qo, qv, qa);
	if (system(cmd) != 0) fprintf(stderr, "coconano-emu: could not join the recording's sound\n");
	fprintf(stderr, "coconano-emu: recorded %ld fields to %s\n", frames, out_path);
}
