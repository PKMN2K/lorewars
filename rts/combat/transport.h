// SPDX-License-Identifier: MIT
#pragma once
#include "combat.h"

namespace lw {
struct Transport {
	enum { KIND, ROOM, USED, SACS, PASSENGER, COST, DISTANCE, FLAGS, LANDING, COMMAND, COUNT };
	enum { CHECK, BOARD, UNLOAD, DESTROY };
	enum { BLOCKED, APPROACH, EMBARK, DEPLOY, LOST };
	static bool carrier(int k) { return k == 11 || k == 42 || k == 69 || k == 125; }
	static bool accepts(int k, int unit, int space, int available) {
		if (!carrier(k) || unit < 0 || unit >= 228 || unit == 30 || unit == 25 ||
				space < 1 || space > 8 || space > available || carrier(unit)) return false;
		if (k != 125) return true;
		// Infantry and their campaign equivalents. Workers cannot garrison.
		switch (unit) {
			case 0: case 1: case 10: case 15: case 16: case 20: case 32: case 34:
			case 99: case 100: case 104: return space == 1;
			default: return false;
		}
	}
	// The caller resolves a free landing tile in the live pathing grid.
	// Only a successful transition changes the number of occupied slots.
	static void run(Word *v) {
		int op = v[COMMAND], kind = v[KIND], cost = v[COST];
		v[COMMAND] = BLOCKED;
		int cap = clamp(v[ROOM],0,kind == 125 ? 4 : 8);
		if (!carrier(kind) || v[USED] < 0 || v[USED] > cap || cost < 1 || cost > 8) return;
		if (op == UNLOAD || op == DESTROY) {
			if (v[USED] < cost) return;
			if (op == UNLOAD && (v[LANDING] < 0 || v[FLAGS])) return;
			v[COMMAND] = v[LANDING] < 0 || (op == DESTROY && kind != 125) ? LOST : DEPLOY;
			v[USED] -= cost;
		} else if ((op == CHECK || op == BOARD) && !v[FLAGS] && (kind != 42 || v[SACS]) &&
				accepts(kind,v[PASSENGER],cost,cap-v[USED])) {
			v[COMMAND] = APPROACH;
			if (op == BOARD && v[DISTANCE] >= 0 && v[DISTANCE] <= 1) {
				v[COMMAND] = EMBARK;
				v[USED] += cost;
			}
		}
	}
};
} // namespace lw
