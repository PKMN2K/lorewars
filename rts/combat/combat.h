// SPDX-License-Identifier: MIT
#pragma once
#include <stdint.h>

// Deterministic PC weapon rules. Distances, speeds, HP and shields use 8
// fractional bits. The caller supplies targets in stable actor order.
namespace lw {
using Word = int32_t;
using Wide = int64_t;
constexpr Word ONE = 256;
constexpr Word MAX_COORD = 32768 * ONE;

constexpr Word clamp(Word v, Word lo, Word hi) {
	return v < lo ? lo : v > hi ? hi : v;
}

enum Mode {
	FLY, FOLLOW, AT_UNIT, PERSIST, AT_POSITION, AT_SOURCE,
	SUICIDE, BOUNCE, NEAR_POSITION, LINE
};
enum Phase { WINDUP, TRAVEL, IMPACT, HIT, DONE };

// No floating point or platform-specific libm rounding in the projectile path.
inline Word length(Word x, Word y) {
	Wide square = Wide(x) * x + Wide(y) * y;
	Wide root = 0;
	for (Wide bit = Wide(1) << 50; bit; bit >>= 2) {
		if (square >= root + bit) {
			square -= root + bit;
			root = (root >> 1) + bit;
		} else {
			root >>= 1;
		}
	}
	return Word(root);
}

struct Shot {
	enum Field {
		PHASE, TICKS, X, Y, GOAL_X, GOAL_Y, SPEED, LIFE, BOUNCES,
		MODE, LIMIT, ACCELERATION, FORWARD, UP, RANGE, DELAY, COUNT
	};

	static void advance(Word *v, Word aim_x, Word aim_y, bool alive, bool ready) {
		Word &phase = v[PHASE], &ticks = v[TICKS], &x = v[X], &y = v[Y];
		Word &gx = v[GOAL_X], &gy = v[GOAL_Y], &speed = v[SPEED];
		const Word mode = v[MODE];
		if (phase < WINDUP || phase >= HIT || mode < FLY || mode > LINE ||
				ticks < 0 || ticks > 65535 || v[LIFE] < 0 || v[LIFE] > 255) {
			phase = DONE;
			return;
		}
		for (int i = X; i <= GOAL_Y; ++i) {
			v[i] = clamp(v[i], -MAX_COORD, MAX_COORD);
		}
		aim_x = clamp(aim_x, -MAX_COORD, MAX_COORD);
		aim_y = clamp(aim_y, -MAX_COORD, MAX_COORD);
		if (phase == WINDUP) {
			// Death or an interrupted attack cancels only unlaunched rounds.
			if (!ready || !alive) {
				phase = DONE;
				return;
			}
			if (ticks > 0) {
				--ticks;
				return;
			}
			gx = aim_x;
			gy = aim_y;
			Word dx = gx - x, dy = gy - y;
			Word dist = length(dx, dy);
			bool flies = mode == FLY || mode == FOLLOW || mode == BOUNCE || mode == LINE || mode == NEAR_POSITION;
			if (mode == LINE && dist > 0) {
				Word reach = clamp(v[RANGE], 0, 8192) * ONE;
				gx = x + Word(Wide(dx) * reach / dist);
				gy = y + Word(Wide(dy) * reach / dist);
			}
			if (flies || mode == AT_SOURCE || mode == SUICIDE) {
				Word offset = clamp(v[FORWARD], 0, 255) * ONE;
				if (flies && offset > dist) {
					offset = dist;
				}
				if (dist > 0) {
					x += Word(Wide(dx) * offset / dist);
					y += Word(Wide(dy) * offset / dist);
				}
				y -= clamp(v[UP], 0, 255) * ONE;
			} else {
				x = gx;
				y = gy;
			}
			if (flies && v[LIMIT] > 0 && (x != gx || y != gy)) {
				phase = TRAVEL;
				return;
			}
		} else if (phase == TRAVEL) {
			if (alive && (mode == FOLLOW || mode == BOUNCE)) {
				gx = aim_x;
				gy = aim_y;
			}
			Word dx = gx - x, dy = gy - y, dist = length(dx, dy);
			Word limit = clamp(v[LIMIT], 1, 256 * ONE);
			speed = v[ACCELERATION] > 0 ? clamp(clamp(speed, 0, limit) + clamp(v[ACCELERATION], 0, limit), 1, limit) : limit;
			++ticks;
			if (dist > speed) {
				x += Word(Wide(dx) * speed / dist);
				y += Word(Wide(dy) * speed / dist);
				if (v[LIFE] && ticks >= v[LIFE]) {
					phase = DONE;
				}
				return;
			}
			x = gx;
			y = gy;
		} else {
			if (++ticks >= v[DELAY]) {
				phase = HIT;
			}
			return;
		}
		ticks = 0;
		phase = v[DELAY] > 0 ? IMPACT : HIT;
	}

	static void run(Word *v) {
		advance(v, v[COUNT], v[COUNT + 1], v[COUNT + 2] != 0, v[COUNT + 3] != 0);
	}
};

struct Damage {
	enum Field { HP, SHIELD, ARMOR, SIZE, KIND, POWER, DIVISOR, COUNT };
	static void run(Word *v) { resolve(v,0); }
	static void shielded(Word *v) { resolve(v,v[COUNT]); }
	static void resolve(Word *v, Word plating) {
		Word &hp = v[HP], &shield = v[SHIELD];
		if (hp <= 0 || shield < 0 || v[POWER] <= 0) {
			return;
		}
		Word loss = clamp(v[POWER] / clamp(v[DIVISOR], 1, 36), ONE / 2, 65535 * ONE);
		if (shield >= ONE && v[KIND] != 4)
			loss = clamp(loss-clamp(plating,0,255)*ONE,ONE/2,65535*ONE);
		Word absorbed = shield > loss ? loss : shield;
		shield -= absorbed;
		loss -= absorbed;
		if (v[KIND] != 4) {
			loss -= clamp(v[ARMOR], 0, 65535) * ONE;
		}
		const Word size = clamp(v[SIZE], 0, 3);
		if (v[KIND] == 1) {
			constexpr int ratio[] = {0, 2, 3, 4};
			loss = loss * ratio[size] / 4;
		} else if (v[KIND] == 2) {
			constexpr int ratio[] = {0, 4, 2, 1};
			loss = loss * ratio[size] / 4;
		} else if (v[KIND] == 0) {
			loss = 0;
		}
		// A shot already absorbed by shields gets no extra minimum HP loss.
		hp -= clamp(loss, absorbed ? 0 : ONE / 2, 65535 * ONE);
		if (hp < 0) {
			hp = 0;
		}
	}
};

struct Splash {
	enum Field { RESULT, DX, DY, INNER, MIDDLE, OUTER, COUNT };
	static void run(Word *v) {
		Word d = length(clamp(v[DX], -MAX_COORD, MAX_COORD), clamp(v[DY], -MAX_COORD, MAX_COORD));
		v[RESULT] = d <= v[INNER] ? 1 : d <= v[MIDDLE] ? 2 : d <= v[OUTER] ? 4 : 0;
	}
};
} // namespace lw
