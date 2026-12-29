// SPDX-License-Identifier: MIT
#pragma once
#include "combat.h"

namespace lw {
// Compile one CHK mission briefing into an ordered, bounded timeline. The
// output never overtakes the unread 32-byte action records in the same array.
struct Briefing {
	enum { EVENTS, DURATION, OBJECTIVES, HEADER, STRIDE = 7, COUNT = 600 };
	static uint32_t read(const uint8_t *p) {
		return p[0] | uint32_t(p[1])<<8 | uint32_t(p[2])<<16 | uint32_t(p[3])<<24;
	}
	static Word duration(uint32_t time, uint32_t amount, int mode) {
		Wide ms = time;
		if (mode == 7) ms = amount;
		if (mode == 8) ms += amount;
		if (mode == 9) ms -= amount;
		if (!amount && !time) ms = 3000;
		return ms <= 0 ? 1 : ms > 86400000 ? 86400000 : int(ms);
	}
	static void run(Word *v) {
		const auto *bytes = reinterpret_cast<const uint8_t *>(v);
		v[EVENTS] = v[DURATION] = v[OBJECTIVES] = 0;
		if ((bytes[2368]&8) || bytes[15] != 13) return;
		int now = 0, end = 0;
		for (int i = 0; i < 64 && now < 3600000; ++i) {
			const auto *a = bytes+320+i*32;
			int op = a[26];
			if (!op) break;
			if ((a[28]&2) || op > 9) continue;
			// Enable Skip Tutorial offers a choice. Continue compiling the briefing.
			int slot = int(read(a+16)), unit = a[24] | (a[25]<<8);
			if (op >= 5 && op <= 8 && (slot < 0 || slot >= 4)) continue;
			uint32_t time = read(a+12);
			int ms = op == 8 ? duration(time,read(a+20),a[27]) : int(time);
			ms = clamp(ms,0,3600000-now);
			if (op == 1) { now += ms; continue; }
			auto *out = v+HEADER+STRIDE*v[EVENTS]++;
			out[0] = now; out[1] = op; out[2] = Word(read(a+4)); out[3] = Word(read(a+8));
			out[4] = slot; out[5] = unit; out[6] = ms;
			if (op == 4) v[OBJECTIVES] = out[2];
			if (op == 8) now += ms;
			if (op == 2 || op == 3 || op == 7) {
				if (now+ms > end) end = now+ms;
			}
		}
		v[DURATION] = end > now ? end : now;
	}
};
} // namespace lw
