// y4m (4:2:0) on stdin -> Ogg Theora on stdout: theora-enc QUALITY(0-63) KEYFRAME_EVERY
// Homebrew's ffmpeg has no Theora encoder; built by whats-new-films.sh from libtheora's static libraries.
#include <ogg/ogg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <theora/theoraenc.h>

static void write_page(ogg_page *page) {
	fwrite(page->header, 1, page->header_len, stdout);
	fwrite(page->body, 1, page->body_len, stdout);
}

int main(int argc, char **argv) {
	char line[512];
	int w = 0, h = 0, fn = 30, fd = 1;
	if (argc < 3 || !fgets(line, sizeof line, stdin) || strncmp(line, "YUV4MPEG2", 9)) return fprintf(stderr, "no y4m\n"), 1;
	for (char *t = strtok(line, " \n"); t; t = strtok(NULL, " \n")) {
		if (*t == 'W') w = atoi(t + 1);
		if (*t == 'H') h = atoi(t + 1);
		if (*t == 'F') sscanf(t + 1, "%d:%d", &fn, &fd);
	}
	if (w < 2 || h < 2 || w % 2 || h % 2) return fprintf(stderr, "bad size %dx%d\n", w, h), 1;
	th_info ti;
	th_info_init(&ti);
	ti.frame_width = (w + 15) & ~15;
	ti.frame_height = (h + 15) & ~15;
	ti.pic_width = w;
	ti.pic_height = h;
	ti.fps_numerator = fn;
	ti.fps_denominator = fd;
	ti.aspect_numerator = ti.aspect_denominator = 1;
	ti.pixel_fmt = TH_PF_420;
	ti.quality = atoi(argv[1]);
	ti.keyframe_granule_shift = 6;
	th_enc_ctx *enc = th_encode_alloc(&ti);
	if (!enc) return fprintf(stderr, "encoder refused the settings\n"), 1;
	ogg_uint32_t every = atoi(argv[2]);
	th_encode_ctl(enc, TH_ENCCTL_SET_KEYFRAME_FREQUENCY_FORCE, &every, sizeof every);
	ogg_stream_state os;
	ogg_stream_init(&os, 1);
	ogg_packet op;
	ogg_page og;
	th_comment tc;
	th_comment_init(&tc);
	int first = 1;
	while (th_encode_flushheader(enc, &tc, &op) > 0) {
		ogg_stream_packetin(&os, &op);
		if (first) while (ogg_stream_flush(&os, &og)) write_page(&og);
		first = 0;
	}
	while (ogg_stream_flush(&os, &og)) write_page(&og);
	int cw = w / 2, ch = h / 2, pw = ti.frame_width, ph = ti.frame_height;
	size_t size = (size_t)w * h + 2 * (size_t)cw * ch;
	unsigned char *now = malloc(size), *next = malloc(size), *pad = malloc((size_t)pw * ph * 3 / 2);
	int have = fgets(line, sizeof line, stdin) && fread(now, 1, size, stdin) == size;
	while (have) {
		int more = fgets(line, sizeof line, stdin) && fread(next, 1, size, stdin) == size;
		th_ycbcr_buffer buf;
		unsigned char *src = now, *dst = pad;
		for (int p = 0; p < 3; p++) {
			int sw = p ? cw : w, sh = p ? ch : h, dw = p ? pw / 2 : pw, dh = p ? ph / 2 : ph;
			for (int y = 0; y < dh; y++) {
				unsigned char *row = src + (size_t)(y < sh ? y : sh - 1) * sw;
				memcpy(dst + (size_t)y * dw, row, sw);
				memset(dst + (size_t)y * dw + sw, row[sw - 1], dw - sw);
			}
			buf[p] = (th_img_plane){ dw, dh, dw, dst };
			src += (size_t)sw * sh;
			dst += (size_t)dw * dh;
		}
		if (th_encode_ycbcr_in(enc, buf)) return fprintf(stderr, "frame refused\n"), 1;
		while (th_encode_packetout(enc, !more, &op) > 0) {
			ogg_stream_packetin(&os, &op);
			while (ogg_stream_pageout(&os, &og)) write_page(&og);
		}
		unsigned char *swap = now;
		now = next;
		next = swap;
		have = more;
	}
	while (ogg_stream_flush(&os, &og)) write_page(&og);
	return 0;
}
