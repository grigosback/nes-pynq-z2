// SPDX-License-Identifier: GPL-3.0-or-later
// Verilator bench for nes_system: loads an NROM .nes, optionally replays a .r08, writes frames and RAM.
//   Vnes_system rom.nes [--r08 file] [--frames N] [--out dir] [--every K] [--ram] [--audio] [--align A] [--point P]
//               [--nes 0|1] [--still N] [--press frame:pad1hex ...]
#include "Vnes_system.h"
#include "Vnes_system__Dpi.h"
#include "svdpi.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <string>
#include <vector>
#include <algorithm>
#include <chrono>
static std::vector<uint8_t> slurp(const char *p) {
	FILE *f = fopen(p, "rb"); if (!f) { perror(p); exit(1); }
	std::vector<uint8_t> v; uint8_t b[65536]; size_t n;
	while ((n = fread(b, 1, sizeof b, f)) > 0) v.insert(v.end(), b, b + n);
	fclose(f); return v;
}
int main(int argc, char **argv) {
	std::string r08, out; long frames = 60, every = 1; bool ram = false, aud = false; int align = 3, point = 4, nes = 0; long still = 0;
	std::map<long, int> press;
	for (int i = 2; i < argc; i++) {
		std::string a = argv[i];
		if (a == "--r08") r08 = argv[++i]; else if (a == "--frames") frames = atol(argv[++i]);
		else if (a == "--out") out = argv[++i]; else if (a == "--every") every = atol(argv[++i]);
		else if (a == "--ram") ram = true; else if (a == "--audio") aud = true;
		else if (a == "--align") align = atoi(argv[++i]); else if (a == "--point") point = atoi(argv[++i]);
		else if (a == "--nes") nes = atoi(argv[++i]); else if (a == "--still") still = atol(argv[++i]);
		else if (a == "--press") { long f; int v; sscanf(argv[++i], "%ld:%x", &f, &v); press[f] = v; }
	}
	auto rom = slurp(argv[1]);
	if (rom.size() < 16 || memcmp(rom.data(), "NES\x1a", 4)) { fprintf(stderr, "not an iNES file\n"); return 1; }
	int prg = rom[4] * 16384, chr = rom[5] * 8192, off = 16 + ((rom[6] & 4) ? 512 : 0), map = (rom[6] >> 4) | (rom[7] & 0xF0);
	if (map != 0 || chr != 8192 || (prg != 16384 && prg != 32768)) { fprintf(stderr, "only NROM is supported (mapper %d)\n", map); return 1; }
	std::vector<uint8_t> rec; if (!r08.empty()) rec = slurp(r08.c_str());
	auto *t = new Vnes_system;
	t->eval();
	svSetScope(svGetScopeFromName("TOP.nes_system.mem"));
	for (int i = 0; i < 32768; i++) rom_poke(0, i, rom[off + i % prg]);
	for (int i = 0; i < 8192; i++) rom_poke(1, i, rom[off + prg + i]);
	t->vmirror = rom[6] & 1; t->align = align; t->res_point = point; t->nes_wiring = nes; t->oam_corrupt = 1; t->ram_fill = 0;
	t->replay = !rec.empty(); t->cold = 1; t->host_clk = 0; t->host_prg_we = 0; t->host_chr_we = 0; t->pause_frame = 0;
	size_t pos = 0; auto feed = [&] { t->rec_valid = pos + 1 < rec.size(); t->rec_data = t->rec_valid ? rec[pos] | rec[pos + 1] << 8 : 0; };
	feed();
	std::vector<uint8_t> fb(61440, 0x0F); long done = 0, same = 0; uint64_t clk = 0; std::vector<uint8_t> prev(fb);
	FILE *fr = ram && !out.empty() ? fopen((out + "/ram.bin").c_str(), "wb") : nullptr;
	FILE *fa = aud && !out.empty() ? fopen((out + "/audio.s16").c_str(), "wb") : nullptr;
	FILE *fv = !out.empty() ? fopen((out + "/frames.bin").c_str(), "wb") : nullptr;
	auto t0 = std::chrono::steady_clock::now();
	while (done < frames) {
		if (clk == 5000) t->cold = 0;
		t->clk = 0; t->eval();
		bool pop = t->rec_pop;
		t->clk = 1; t->eval();
		if (pop) { pos += 2; feed(); }
		if (t->px_we) fb[t->px_y * 256 + t->px_x] = t->px & 0x3F;
		if (fa && clk % 448 == 0) { int16_t s = t->audio; fwrite(&s, 2, 1, fa); }
		if (t->frame_end) {
			done++;
			if (still) {   // stop once the picture has not changed for that many frames
				bool blank = std::count(fb.begin(), fb.end(), fb[0]) == (long)fb.size();
				same = (done > 30 && !blank && fb == prev) ? same + 1 : 0; prev = fb;
				if (same >= still) frames = done;
			}
			if (press.count(done)) t->live1 = press[done];
			if (fv && (done % every == 0 || done == frames)) fwrite(fb.data(), 1, fb.size(), fv);
			if (fr) for (int i = 0; i < 2048; i++) fputc(ram_peek(i), fr);
		}
		clk++;
	}
	double s = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
	printf("frames %ld strobes %u starved %d consumed %zu/%zu  %.1f s, %.1f frames/s\n", done, t->strobes, t->starved, pos, rec.size(), s, done / s);
	if (fr) fclose(fr); if (fa) fclose(fa); if (fv) fclose(fv);
	return 0;
}
