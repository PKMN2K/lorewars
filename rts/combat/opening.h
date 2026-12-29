// SPDX-License-Identifier: MIT
#pragma once
#include "combat.h"

namespace lw {
// Evaluate the opening resource and briefing actions of a campaign CHK.
// The first 48 words are per-player inputs/outputs. Unit counters follow,
// then complete little-endian 2400-byte TRIG records. No persistent state.
struct Opening {
	enum Field {
		OWNER = 0, FORCE = 8, ORE = 16, GAS = 24, OBJECTIVE = 32,
		ALLIANCES = 40, UNITS = 48, KINDS = 232, HEADER = UNITS + 8 * KINDS, RECORD = 600
	};
	Word *v;
	uint8_t switches[256]{}; // 0 clear, 1 set, 2 indeterminate
	bool unit_counts_valid = true;

	static bool valid(int64_t size) {
		return size > HEADER && size <= HEADER + 512 * RECORD && (size - HEADER) % RECORD == 0;
	}
	static uint32_t read(const uint8_t *p) {
		return p[0] | (uint32_t(p[1]) << 8) | (uint32_t(p[2]) << 16) | (uint32_t(p[3]) << 24);
	}
	bool active(int team) const {
		const auto type = v[OWNER + team];
		return type == 1 || type == 2 || type == 5 || type == 6;
	}
	bool includes(uint32_t group, int player, int owner) const {
		if (group < 8) {
			return group == uint32_t(player);
		}
		if (group == 13) {
			return player == owner;
		}
		return active(player) && (group == 17 || (group >= 18 && group < 22 &&
				v[FORCE + player] == int(group - 18)));
	}
	static bool compare(Wide value, uint8_t mode, uint32_t limit) {
		switch (mode) {
			case 0: return value >= limit;
			case 1: return value <= limit;
			case 10: return value == limit;
			default: return false;
		}
	}
	bool matches(const uint8_t *c, int owner) const {
		const auto group = read(c + 4), amount = read(c + 8);
		const Word kind = c[12] | (c[13] << 8);
		const auto test = c[14], type = c[15], extra = c[16];
		if (type == 22) {
			return true; // Always
		}
		if (type == 12) {
			return compare(0, test, amount); // Elapsed time at startup
		}
		if (type == 11) {
			return (test == 2 && switches[extra] == 1) || (test == 3 && switches[extra] == 0);
		}
		if ((type != 2 && type != 4) || (type == 2 && (!unit_counts_valid || kind >= KINDS || kind == 228)) ||
				(type == 4 && extra > 2)) {
			return false;
		}
		Wide total = 0;
		bool resolved = false;
		for (int i = 0; i < 8; ++i) {
			if (includes(group, i, owner)) {
				resolved = true;
				if (type == 2) {
					total += v[UNITS + i * KINDS + kind];
				} else {
					if (extra != 1) total += v[ORE + i];
					if (extra != 0) total += v[GAS + i];
				}
			}
		}
		return resolved && compare(total, test, amount);
	}
	static void adjust(Word &value, uint8_t mode, uint32_t amount) {
		Wide next = value;
		if (mode == 7) next = amount;
		if (mode == 8) next += amount;
		if (mode == 9) next -= amount;
		value = next < 0 ? 0 : next > 0x7fffffff ? 0x7fffffff : Word(next);
	}
	void evaluate(const uint8_t *record, int player) {
		const auto *mask = record + 2372;
		const auto force = v[FORCE + player];
		if ((record[2368] & 8) || (!mask[player] && !mask[17] && !(force >= 0 && force < 4 && mask[18 + force]))) {
			return;
		}
		for (int offset = 0; offset < 320; offset += 20) {
			auto *c = record + offset;
			if (!c[15]) break;
			if (!(c[17] & 2) && !matches(c, player)) return;
		}
		for (int offset = 320; offset < 2368; offset += 32) {
			auto *a = record + offset;
			if (a[28] & 2) continue;
			const auto target = read(a + 16), amount = read(a + 20);
			const Word resource = a[24] | (a[25] << 8);
			switch (a[26]) {
				case 0: case 1: case 2: case 4: case 7: case 56:
					return; // Never jump past a wait, transmission or terminal action.
				case 12:
					v[OBJECTIVE + player] = Word(read(a + 4));
					break;
				case 13:
					if (amount < 256) {
						auto &sw = switches[amount];
						if (a[27] == 4) sw = 1;
						else if (a[27] == 5) sw = 0;
						else if (a[27] == 6 && sw < 2) sw ^= 1;
						else sw = 2;
					}
					break;
				case 26:
					for (int i = 0; i < 8; ++i) {
						if (!includes(target, i, player)) continue;
						if (resource == 0 || resource == 2) adjust(v[ORE + i], a[27], amount);
						if (resource == 1 || resource == 2) adjust(v[GAS + i], a[27], amount);
					}
					break;
				case 57:
					// Each relationship is directional. Zero preserves FORC.
					if (resource <= 2) {
						for (int i = 0; i < 8; ++i) {
							if (player == i || !includes(target, i, player)) continue;
							Word &relations = v[ALLIANCES + player];
							int shift = 2 * i;
							relations = (relations & ~(3 << shift)) | ((resource + 1) << shift);
						}
					}
					break;
				case 11: case 22: case 23: case 24: case 25: case 44: case 48:
					unit_counts_valid = false;
					break;
			}
		}
	}
	static void run(Word *state, int64_t size) {
		if (!valid(size)) return;
		Opening opening{state};
		for (int i = 0; i < 8; ++i) {
			if (!opening.active(i)) continue;
			for (int j = HEADER; j < size; j += RECORD) {
				opening.evaluate(reinterpret_cast<const uint8_t *>(state + j), i);
			}
		}
	}
};
} // namespace lw
