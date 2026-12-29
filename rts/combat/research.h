// SPDX-License-Identifier: MIT
#pragma once
#include "combat.h"

namespace lw {
// Native IDs are indices in the two DAT tables. Keep the technology offset
// stable across disc versions, even when only 46 upgrade records are present.
struct Research {
	enum { QUOTE = 9, TECH = 61, SLOTS = 105, DAT = 4, LIMITS = DAT+321, PRICES = LIMITS+580,
		ROWS = PRICES+199, STRIDE = 26, COUNT = ROWS+61*STRIDE };
	// Each row contains lab, standard max, six price coefficients, energy,
	// reserved, eight map caps and eight starting levels.
	static int lab(int id) {
		static constexpr int stations[] = {
			122,123,123,139,141,166,164,122,123,123,139,139,141,166,164,166,
			112,120,-1,116,117,117,115,118,132,132,132,142,142,135,135,138,
			136,164,163,171,171,171,159,159,165,169,169,169,170,-1,-1,169,
			-1,165,-1,112,140,140,120,-1,-1,-1,-1,-1,-1,
			112,117,116,120,-1,120,-1,116,118,115,117,131,-1,138,-1,136,
			136,138,-1,165,165,170,170,-1,112,169,-1,165,-1,-1,112,165,135
		};
		return id >= 0 && id < int(sizeof(stations)/sizeof(*stations)) ? stations[id] : -1;
	}
	static int read(const uint8_t *p, int i) { return p[2*i] | int(p[2*i+1])<<8; }
	// Header: technology flag, DAT bytes, restriction bytes, price bytes.
	// Accept a base-game CHK with BW tables without changing column strides.
	static void run(Word *v) {
		bool tech = v[0] != 0;
		int base = tech ? 24 : 46, bw = tech ? 44 : 61;
		int n = v[1] == base*(tech ? 18 : 20) ? base : v[1] == bw*(tech ? 19 : 21) ? bw : 0;
		int limit = v[2] == 38*base ? base : v[2] == 38*bw ? bw : 0;
		int price = v[3] == (tech ? 216 : 598) ? base : v[3] == (tech ? 396 : 794) ? bw : 0;
		v[0] = n;
		auto *dat = reinterpret_cast<const uint8_t *>(v+DAT);
		auto *rules = reinterpret_cast<const uint8_t *>(v+LIMITS);
		auto *cost = reinterpret_cast<const uint8_t *>(v+PRICES);
		for (int i = 0; i < n; ++i) {
			auto *row = v+ROWS+i*STRIDE;
			row[0] = lab(i+(tech ? TECH : 0));
			row[1] = tech ? 1 : dat[19*n+i];
			bool custom = i < price && !cost[i];
			auto *table = custom ? cost+price+(price&1) : dat;
			int width = custom ? price : n;
			for (int j = 0; j < 6; ++j)
				row[j+2] = tech && j%2 ? 0 : read(table,i+width*(tech ? j/2 : j));
			row[8] = tech ? read(table,i+3*width) : 0;
			for (int p = 0; p < 8; ++p) {
				int cap = row[1], level = tech ? int(dat[17*n+i]&1) : 0;
				if (i < limit) {
					bool global = rules[(26+p)*limit+i] != 0;
					cap = rules[(global ? 24 : p)*limit+i];
					level = rules[(global ? 25 : 12+p)*limit+i];
				} else if (limit) cap = level = 0;
				row[10+p] = tech ? !!cap : cap;
				row[18+p] = tech ? !!level : level;
			}
		}
	}
	static int requirement(int id, int level) {
		if (id == 28) return 133;
		if (id == TECH+32) return 132;
		if (!level) return -1;
		switch (id) {
			case 0: case 1: case 2: case 7: case 8: case 9: return 116;
			case 3: case 4: case 10: case 11: case 12: return level == 1 ? 132 : 133;
			case 5: case 13: case 15: return 165;
			case 6: case 14: return 169;
			default: return -1;
		}
	}
	// id, current level, cap, base/factor pairs -> M, G, ticks, requirement.
	static void quote(Word *v) {
		int id = v[0], level = clamp(v[1],0,255);
		bool valid = lab(id) >= 0 && level < v[2] && (id < TECH || !level);
		for (int i = 0; i < 3; ++i)
			v[i] = clamp(v[3+2*i],0,65535)+level*clamp(v[4+2*i],0,65535);
		if (!v[2]) v[2] = 1;
		v[3] = requirement(id,level);
		v[4] = valid;
	}
};

// Apply a team's completed levels to the unmodified unit and weapon columns.
// Ground and air are independent even when they share an upgrade.
struct Improvements {
	enum { TYPE, ARMOR, SHIELD, SPEED, SIGHT, ENERGY, GROUND, AIR = GROUND+5,
		LEVEL = AIR+5, COUNT = LEVEL+Research::TECH };
	static void run(Word *v) {
		const Word *levels = v+LEVEL;
		auto level = [&](int i) { return i >= 0 && i < Research::TECH ? clamp(levels[i],0,255) : 0; };
		int k = v[TYPE];
		v[ARMOR] = level(v[ARMOR]) + (k == 39 && level(52) ? 2 : 0);
		v[SHIELD] = v[SHIELD] ? level(15) : 0;
		int speed = clamp(v[SPEED],0,32);
		if ((k == 2 && level(17)) || (k == 37 && level(27)) || (k == 38 && level(29)) ||
				(k == 39 && level(53)) || (k == 65 && level(34)) || (k == 69 && level(37)) ||
				(k == 84 && level(39)) || (k == 70 && level(42))) speed = (3*speed+1)/2;
		if (k == 42 && level(26)) speed = 4;
		v[SPEED] = clamp(speed,0,32);
		if ((k == 1 && level(20)) || (k == 42 && level(25)) || (k == 84 && level(38)) ||
				(k == 70 && level(41))) v[SIGHT] = 11;
		int reactor = k == 9 ? 19 : k == 1 ? 21 : k == 8 ? 22 : k == 12 ? 23 :
			k == 45 ? 31 : k == 46 ? 32 : k == 67 ? 40 : k == 71 ? 44 :
			k == 60 ? 47 : k == 63 ? 49 : k == 34 ? 51 : -1;
		v[ENERGY] = level(reactor) ? 50 : 0;
		for (int slot = GROUND; slot <= AIR; slot += 5) {
			auto *gun = v+slot;
			gun[0] = level(gun[0])*clamp(gun[1],0,65535);
			int extra = 0;
			if ((k == 0 && level(16)) || (k == 38 && level(30))) extra = 32;
			if (k == 66 && level(33)) extra = 64;
			if (k == 3 && slot == AIR && level(54)) extra = 96;
			gun[2] = clamp(gun[2],0,8192)+extra;
			if (k == 37 && level(28)) gun[3] = (clamp(gun[3],1,65535)+1)/2;
		}
	}
};
// A command must match both the unit and its team's completed technology.
// The host owns the actor record, graphics and movement state.
struct Tactics {
	enum { UNIT, TECH, LEARNED, HP, ENERGY, PRICE, ON, DURATION, RESULT, COUNT };
	enum { REJECT, STIM, CHANGE_MODE, CLOAK, BURROW };
	// Energy is tracked in 1/256 units, independently of custom project spells.
	static void recharge(Word *v) {
		int charge = clamp(v[0],0,65535*ONE);
		if (v[3] && (v[2] == 1 || v[2] == 8)) {
			int drain = v[2] == 1 ? 10 : 13;
			if (charge < drain) v[3] = 0;
			else charge -= drain;
		} else charge = clamp(charge+8,0,clamp(v[1],0,65535)*ONE);
		v[0] = charge;
	}
	static void run(Word *v) {
		int unit = v[UNIT], tech = v[TECH];
		v[RESULT] = REJECT;
		if (!v[LEARNED] && !(unit == 103 && tech == 11) && !(unit == 30 && tech == 5)) return;
		if (tech == 0 && (unit == 0 || unit == 32 || unit == 10 || unit == 20) && v[HP] > 10*ONE) {
			v[HP] -= 10*ONE;
			v[DURATION] = 37*8;
			v[RESULT] = STIM;
		} else if (tech == 5 && (unit == 5 || unit == 30)) {
			v[UNIT] = unit == 5 ? 30 : 5;
			v[RESULT] = CHANGE_MODE;
		} else if ((tech == 9 && unit == 8) || (tech == 10 && unit == 1)) {
			int cost = clamp(v[PRICE],0,65535);
			if (!v[ON] && v[ENERGY] < cost) return;
			if (!v[ON]) v[ENERGY] -= cost;
			v[ON] = !v[ON];
			v[RESULT] = CLOAK;
		} else if (tech == 11 && (unit == 37 || unit == 38 || unit == 41 || unit == 46 ||
				unit == 50 || unit == 103)) {
			v[ON] = !v[ON];
			v[RESULT] = BURROW;
		}
	}
};
} // namespace lw
