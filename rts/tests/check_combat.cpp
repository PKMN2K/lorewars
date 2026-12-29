// SPDX-License-Identifier: MIT
// g++ -std=c++17 -Wall -Wextra rts/tests/check_combat.cpp -o /tmp/lw-check && /tmp/lw-check
#include "../combat/opening.h"
#include <cassert>
#include <cstdio>
#include <cstring>
#include <initializer_list>
using namespace lw;

static void motion() {
	using S = Shot;
	Word state[S::COUNT + 4] = {};
	state[S::TICKS] = 3;
	state[S::LIFE] = 255;
	state[S::MODE] = AT_UNIT;
	state[S::DELAY] = 2;
	for (int i = 0; i < 6; ++i) {
		S::advance(state, 92 * ONE, 41 * ONE, true, true);
		assert(state[S::PHASE] == (i < 3 ? WINDUP : i < 5 ? IMPACT : HIT));
	}
	assert(state[S::X] == 92 * ONE && state[S::Y] == 41 * ONE);
	S::advance(state, 0, 0, false, false);
	assert(state[S::PHASE] == DONE);
	state[S::PHASE] = WINDUP;
	S::advance(state, 100, 0, true, false);
	assert(state[S::PHASE] == DONE);

	for (int mode : {FLY, FOLLOW, BOUNCE, LINE}) {
		std::memset(state, 0, sizeof(state));
		state[S::MODE] = mode;
		state[S::RANGE] = 80;
		state[S::ACCELERATION] = ONE;
		state[S::LIMIT] = 4 * ONE;
		state[S::FORWARD] = 6;
		S::advance(state, 64 * ONE, 0, true, true);
		assert(state[S::X] == 6 * ONE && state[S::PHASE] == TRAVEL);
		S::advance(state, 64 * ONE, 40 * ONE, true, false);
		assert(state[S::SPEED] == ONE);
		for (int i = 0; i < 24 && state[S::PHASE] == TRAVEL; ++i) {
			S::advance(state, 64 * ONE, 40 * ONE, true, false);
		}
		assert(state[S::PHASE] == HIT);
		assert(state[S::X] == (mode == LINE ? 80 : 64) * ONE);
		assert(state[S::Y] == (mode == FOLLOW || mode == BOUNCE ? 40 : 0) * ONE);
	}
	std::memset(state, 0, sizeof(state));
	state[S::LIFE] = 1;
	state[S::LIMIT] = ONE;
	S::advance(state, 100 * ONE, 0, true, true);
	S::advance(state, 100 * ONE, 0, true, true);
	assert(state[S::PHASE] == DONE);
	assert(length(3, 4) == 5 && length(-13, 0) == 13 && length(2, 2) == 2);
}

static void impacts() {
	Word v[] = {50 * ONE, 7 * ONE, 2, 1, 1, 15 * ONE, 1};
	Damage::run(v);
	assert(v[0] == 47 * ONE && !v[1]); // 7 absorbed, 2 armor, 50% to small.
	v[Damage::SHIELD] = 15 * ONE;
	Damage::run(v);
	assert(v[0] == 47 * ONE && !v[1]);
	v[Damage::SHIELD] = 14 * ONE;
	Damage::run(v);
	assert(v[0] == 47 * ONE);
	v[Damage::KIND] = 2;
	v[Damage::SIZE] = 3;
	v[Damage::DIVISOR] = 3;
	Damage::run(v);
	assert(v[0] == 47 * ONE - 192);
	v[Damage::ARMOR] = 100;
	Damage::run(v);
	assert(v[0] == 47 * ONE - 320);
	v[Damage::KIND] = 4;
	Damage::run(v);
	assert(v[0] == 42 * ONE - 320);
	for (int d = 0; d <= 21; ++d) {
		Word r[] = {0, d * ONE, 0, 5 * ONE, 10 * ONE, 20 * ONE};
		Splash::run(r);
		assert(r[0] == (d <= 5 ? 1 : d <= 10 ? 2 : d <= 20 ? 4 : 0));
	}
}

static void setup() {
	using O = Opening;
	Word data[O::HEADER + 2 * O::RECORD] = {};
	data[0] = 6;
	data[1] = 5;
	data[O::FORCE + 1] = 1;
	auto *r = reinterpret_cast<uint8_t *>(data + O::HEADER);
	r[2372 + 18] = 1; // Force 1
	r[15] = 22;
	auto *a = r + 320;
	a[16] = 13; a[20] = 100; a[24] = 2; a[26] = 26; a[27] = 7;
	a += 32;
	a[20] = 12; a[26] = 13; a[27] = 4;
	a += 32;
	a[16] = 1; a[24] = 1; a[26] = 57;
	r += 2400;
	r[2372] = 1;
	r[14] = 2; r[15] = 11; r[16] = 12;
	a = r + 320;
	a[4] = 7; a[26] = 12;
	a[32 + 26] = 4; // Wait, leave later actions for a future interpreter.
	a[64 + 4] = 9; a[64 + 26] = 12;
	O::run(data, O::HEADER + 2 * O::RECORD - 1);
	assert(!data[O::ORE]);
	O::run(data, O::HEADER + 2 * O::RECORD);
	assert(data[O::ORE] == 100 && data[O::GAS] == 100 && !data[O::GAS + 1]);
	assert(data[O::ALLIANCES] == 8 && !data[O::ALLIANCES + 1]);
	assert(data[O::OBJECTIVE] == 7 && !data[O::OBJECTIVE + 1]);
}

int main() {
	motion();
	impacts();
	setup();
	std::puts("Native flight, timing, damage, splash and campaign opening checks passed.");
}
