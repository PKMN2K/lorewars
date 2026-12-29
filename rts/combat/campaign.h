// SPDX-License-Identifier: MIT
#pragma once
#include "opening.h"
#include "research.h"
#include "briefing.h"
#include "transport.h"

namespace lw {
// Persistent per-match CHK state. The bridge owns the backing array. No global
// script cursors, file access, native addresses or dynamic code from the map.
// Layout after FIXED: per-owner continuation pairs, TRIG bytes, two optional
// AI banks (padded separately), then a fresh actor snapshot and spawn space.
struct Campaign {
	enum Field {
		NOW, HUMAN, WIDTH, HEIGHT, NTRIG, COUNT, MAIN_BYTES, BW_BYTES,
		OUT, NEXT, RESULT, SCRIPTED, ELAPSED, LAST, PAUSED, TIMER, TIMER_PAUSED,
		FIRED, AI_STARTED, AI_STEPS, AI_FAILED, AI_TEAMS, AI_ENABLED, AI_AT, AI_ORDERS,
		RANDOM, TIMER_SET, RACE, SKIPPED, OVERFLOW, NLOC, SCRIPTED_START,
		OWN = 32, FORCE = 40, ORE = 48, GAS = 56, ALLY = 64, VISION = 76,
		SCORE = 84, SWITCH = 180, FLAGS = 436, DEATHS = 664, KILLS = 3400,
		LOC = 6136, THREAD = 7160, REQUEST = 8024, WAVE = 9848,
		EVENT = 11672, MAX_EVENTS = 1024, MAX_NEW = 512,
		CAPS = EVENT + MAX_EVENTS * 6, DEFENSE = CAPS + 8 * 228,
		MIN_FORCE = DEFENSE + 8 * 4 * 228, MAX_FORCE = MIN_FORCE + 8,
		DEFAULT_BUILD = MAX_FORCE + 8, RESPONSES = DEFAULT_BUILD + 8, STUDY = RESPONSES + 1,
		PROGRESS = STUDY+8*Research::SLOTS, LOGISTICS = PROGRESS+8*Research::SLOTS,
		BOARD_OP = LOGISTICS+8, BOARD_TITLE, BOARD_KIND, BOARD_GOAL, BOARD_LOC, NO_CPU, MUTED, POINTS,
		POSTS = POINTS+8, POST_LIMIT = 32, COVER = POSTS+8*POST_LIMIT*3, BASIC = COVER+8,
		NUKE_TIMER = BASIC+16, LAST_BLAST = NUKE_TIMER+8, FIXED = LAST_BLAST+8,
		ACTOR = 6, RECORD = 600, KINDS = 228, FPS = 24
	};
	enum Actor { TYPE, TEAM, CELL, STATE, ID, SPACE };
	enum Status { UNFINISHED = 1, ARMED = 2, BUSY = 4, HQ = 8, STOCKED = 16, FLYING = 32, ISLAND = 64, HIDDEN = 128, TARGET_SHIFT = 8 };
	enum Event { PRODUCTION = 100, ASSAULT, RESCUE, GARRISON, DEFEND, RESEARCH, BOARD, UNLOAD, GUARD, ARM_SILO, STRIKE };
	Word *v;
	Word *units;
	const uint8_t *records;
	const uint8_t *library;
	Word count, capacity;
	int budget = 8000000;

	static Word words(Word bytes) { return (bytes + 3) / 4; }
	static bool valid(const Word *s, int64_t size) {
		if (size < FIXED || s[NTRIG] < 1 || s[NTRIG] > 512 || s[COUNT] < 0 || s[COUNT] > 32768 ||
				s[WIDTH] < 1 || s[WIDTH] > 256 || s[HEIGHT] < 1 || s[HEIGHT] > 256 ||
				s[HUMAN] < 0 || s[HUMAN] >= 8 || s[NLOC] < 0 || s[NLOC] > 255 ||
				s[NOW] < 0 || s[NOW] > 1000000000 || s[LAST] < 0 || s[LAST] > s[NOW] ||
				s[MAIN_BYTES] < 0 || s[MAIN_BYTES] > 65536 || s[BW_BYTES] < 0 || s[BW_BYTES] > 65536)
			return false;
		return size == FIXED + s[NTRIG] * (16 + RECORD) + words(s[MAIN_BYTES]) + words(s[BW_BYTES]) +
				(s[COUNT] + MAX_NEW) * ACTOR;
	}
	explicit Campaign(Word *s) : v(s), count(s[COUNT]), capacity(count + MAX_NEW) {
		Word *start = v + FIXED + v[NTRIG] * 16;
		records = reinterpret_cast<const uint8_t *>(start);
		start += v[NTRIG] * RECORD;
		library = reinterpret_cast<const uint8_t *>(start);
		units = start + words(v[MAIN_BYTES]) + words(v[BW_BYTES]);
	}
	static uint32_t read(const uint8_t *p) { return Opening::read(p); }
	static Word half(const uint8_t *p) { return p[0] | (p[1] << 8); }
	static void bump(Word &x) { if (x < 0x7fffffff) ++x; }
	bool emit(Word op, Word who, Word a = 0, Word b = 0, Word c = 0, Word d = 0) {
		if (v[OUT] >= MAX_EVENTS) {
			v[OVERFLOW] = 1;
			return false;
		}
		auto *e = v + EVENT + v[OUT]++ * 6;
		e[0] = op; e[1] = who; e[2] = a; e[3] = b; e[4] = c; e[5] = d;
		return true;
	}
	Word random() {
		v[RANDOM] = Word(uint32_t(v[RANDOM]) * 1664525u + 1013904223u);
		return (uint32_t(v[RANDOM]) >> 16) & 255;
	}
	bool active(int p) const {
		return v[OWN + p] == 1 || v[OWN + p] == 2 || v[OWN + p] == 5 || v[OWN + p] == 6;
	}
	bool ally(int p, int q) const { return p == q || (v[ALLY + p] & (1 << q)); }
	bool member(uint32_t group, int p, int owner) const {
		if (p < 0 || p >= 12) return false;
		if (group < 12) return group == uint32_t(p);
		if (group == 13) return p == owner;
		if (group == 17) return true;
		if (group == 16) return p == 11;
		if (p >= 8) return false;
		if (group == 26) return active(p) && p != owner && !(v[ALLY+owner] & (1 << (p+8)) && v[ALLY+p] & (1 << (owner+8)));
		if (group == 14 || group == 15) return active(p) && ally(owner,p) == (group == 15);
		return group >= 18 && group <= 21 && v[FORCE + p] == int(group - 18);
	}
	int recipient(uint32_t group, int owner) const {
		if (group < 12) return int(group);
		if (group == 13) return owner;
		for (int i = 0; i < 8; ++i)
			if (member(group,i,owner) && (active(i) || v[OWN + i] == 3 || v[OWN + i] == 7)) return i;
		return -1;
	}
	bool is(Word kind, Word type) const {
		if (type < 0 || type >= KINDS) return false;
		return type == kind || kind == 229 ||
				(kind >= 230 && kind <= 232 && (v[FLAGS + type] & (8 << (kind - 230))));
	}
	bool at(Word cell, uint32_t loc) const {
		if (!loc || loc == 64) return true;
		if (loc > uint32_t(v[NLOC]) || cell < 0 || cell >= v[WIDTH]*v[HEIGHT]) return false;
		const auto *r = v + LOC + loc*4;
		Word x = (cell%v[WIDTH])*32 + 16, y = (cell/v[WIDTH])*32 + 16;
		return ((r[0] <= x && x <= r[2]) || (r[2] <= x && x <= r[0])) &&
				((r[1] <= y && y <= r[3]) || (r[3] <= y && y <= r[1]));
	}
	Word center(uint32_t loc) const {
		if (!loc || loc > uint32_t(v[NLOC])) return -1;
		auto *r = v + LOC + loc*4;
		return clamp(Word((Wide(r[0])+r[2])/64),0,v[WIDTH]-1) +
				v[WIDTH]*clamp(Word((Wide(r[1])+r[3])/64),0,v[HEIGHT]-1);
	}
	void relocate(uint32_t loc, Word cell) {
		if (loc == 0 || loc == 64 || loc > uint32_t(v[NLOC]) || cell < 0 || cell >= v[WIDTH]*v[HEIGHT]) return;
		auto *r = v + LOC + loc*4;
		for (int j = 0; j < 2; ++j) {
			Word x = (j ? cell/v[WIDTH] : cell%v[WIDTH])*32 + 16;
			Word limit = (j ? v[HEIGHT] : v[WIDTH])*32;
			Word size = clamp(r[j+2],0,limit) - clamp(r[j],0,limit);
			r[j] = clamp(x-size/2,size < 0 ? -size : 0,size > 0 ? limit-size : limit);
			r[j+2] = r[j]+size;
		}
	}
	int total(uint32_t group, int owner, Word kind, uint32_t loc = 0, bool started = false) {
		int n = 0;
		for (int i = 0; i < count; ++i) {
			if (--budget < 0) break;
			auto *u = units + i*ACTOR;
			if (is(kind,u[TYPE]) && member(group,u[TEAM],owner) && (started || !(u[STATE] & UNFINISHED)) && at(u[CELL],loc))
				++n;
		}
		return n;
	}
	bool condition(const uint8_t *c, int owner) {
		const uint32_t loc = read(c), group = read(c+4), amount = read(c+8);
		const Word kind = half(c+12), cmp = c[14], type = c[15], extra = c[16];
		Wide value = 0;
		switch (type) {
			case 22: return true;
			case 23: return false;
			case 1: value = v[TIMER]/FPS; break;
			case 12: value = v[ELAPSED]/FPS; break;
			case 11: return (cmp == 2 && v[SWITCH+extra]) || (cmp == 3 && !v[SWITCH+extra]);
			case 2: case 3:
				if (kind == 228 || kind > 232 || (type == 3 && (!loc || loc > uint32_t(v[NLOC])))) return false;
				value = total(group,owner,kind,type == 3 ? loc : 0);
				break;
			case 7: {
				if (!loc || loc > uint32_t(v[NLOC])) return false;
				value = total(owner,owner,kind,loc);
				for (int p = 0; p < 8; ++p)
					if (p != owner && active(p) && total(p,owner,kind,loc) > value) return false;
				return true;
			}
			case 4: case 5: case 15: case 17: case 21:
				if ((type == 4 && extra > 2) || (type == 21 && extra > 7)) return false;
				for (int p = 0; p < 12; ++p) {
					if (!member(group,p,owner)) continue;
					if (type == 5 || type == 15) {
						const auto *t = v + (type == 5 ? KILLS : DEATHS) + p*KINDS;
						for (int k = 0; k < KINDS; ++k) if (is(kind,k)) value += t[k];
					} else if (type == 21) value += v[SCORE + p*8 + extra];
					else if (p < 8 && type == 17) {
						for (int q = 0; q < 8; ++q)
							if (active(q) && !ally(p,q) && total(q,p,229)) ++value;
					} else if (p < 8) {
						if (extra != 1) value += v[ORE+p];
						if (extra != 0) value += v[GAS+p];
					}
				}
				break;
			default: return false; // Unknown conditions never grant a win.
		}
		return Opening::compare(value,cmp,amount);
	}

	bool create(int p, Word type, Word cell, Word property) {
		if (p < 0 || p >= 12 || type < 0 || type >= KINDS || type == 214 || cell < 0 || cell >= v[WIDTH]*v[HEIGHT]) return false;
		if (count >= capacity) { v[OVERFLOW] = 1; return false; }
		auto *u = units + count*ACTOR;
		Word id = -1-(count-v[COUNT]);
		if (!emit(44,p,type,cell,property,id)) return false;
		u[TYPE] = type; u[TEAM] = p; u[CELL] = cell; u[STATE] = 0; u[ID] = id; u[SPACE] = 0;
		++count;
		return true;
	}
	void change(const uint8_t *a, int owner) {
		uint32_t loc = read(a), group = read(a+16), other = read(a+20);
		Word kind = half(a+24), op = a[26], how = a[27];
		if (op == 22 || op == 24) loc = 0;
		else if (!loc || loc > uint32_t(v[NLOC])) return;
		const Word dest = (op == 39 || op == 46) ? center(other) : -1;
		int left = ((op == 23 || op == 25 || op == 39 || op == 48 || (op >= 49 && op <= 53)) && how) ? how : count;
		for (int i = 0; i < count && left > 0; ++i) {
			if (--budget < 0) return;
			auto *u = units + i*ACTOR;
			if (!is(kind,u[TYPE]) || !member(group,u[TEAM],owner) || !at(u[CELL],loc)) continue;
			--left;
			if (op == 38) { relocate(other,u[CELL]); return; }
			if (op == 39 && dest >= 0) u[CELL] = dest;
			if (op == 48) {
				int p = recipient(other,owner);
				if (p < 0) continue;
				u[TEAM] = p;
			}
			if (op == 22 || op == 23) bump(v[DEATHS + u[TEAM]*KINDS + u[TYPE]]);
			if (op >= 22 && op <= 25) u[TYPE] = -1;
			if (!emit(op,u[ID],dest,how,u[TEAM],Word(other))) break;
		}
	}
	void start_ai(int owner, uint32_t tag, uint32_t loc);
	void run_ai();
	// Each owner has its own action index, preserve bit and wake-up time.
	void execute(int owner, int index, bool scan) {
		auto *state = v + FIXED + (owner*v[NTRIG]+index)*2;
		if (state[0] < 0 || state[1] > v[NOW] || (!scan && state[0] == 0)) return;
		const uint8_t *r = records + index*2400, *mask = r+2372;
		Word force = v[FORCE+owner];
		if ((r[2368]&8) || (!mask[owner] && !mask[17] && !(force >= 0 && force < 4 && mask[18+force]))) return;
		if (state[0] == 0) {
			for (int j = 0; j < 320 && r[j+15]; j += 20)
				if (!(r[j+17]&2) && (!condition(r+j,owner) || budget < 0)) return;
			bump(v[FIRED]);
		}
		bool preserve = (state[0]&128) || (r[2368]&4);
		for (int i = state[0]&127; i < 64; ++i) {
			const uint8_t *a = r + 320 + i*32;
			Word op = a[26], mode = a[27], kind = half(a+24);
			if (!op) break;
			if (a[28]&2) continue;
			if (budget < 0 || v[OVERFLOW]) return;
			uint32_t loc = read(a), str = read(a+4), time = read(a+12), group = read(a+16), n = read(a+20);
			bool local = owner == v[HUMAN];
			switch (op) {
				case 1: case 2: case 56:
					if (local && !v[RESULT]) v[RESULT] = op;
					state[0] = -1;
					return;
				case 3: preserve = true; break;
				case 4: case 7: {
					// The CHK supplies the transmission duration in milliseconds.
					Wide ms = op == 7 ? Briefing::duration(time,n,mode) : time;
					int delay = ms < 1 ? 1 : ms > 86400000 ? 86400*FPS : int((ms*FPS+999)/1000);
					if (op == 7 && local) {
						emit(7,owner,Word(str),delay,center(loc),kind);
						if (read(a+8)) emit(8,owner,Word(read(a+8)),1);
					}
					state[0] = (i+1) | (preserve ? 128 : 0);
					state[1] = v[NOW]+delay;
					return;
				}
				case 5: case 6: v[PAUSED] = (op == 5); break;
				case 8:
					if (local && read(a+8)) emit(8,owner,Word(read(a+8)));
					break;
				case 9: case 12: case 41:
					if (local) emit(op,owner,Word(str));
					break;
				case 10: case 28:
					if (local && center(loc) >= 0) emit(op,owner,center(loc));
					break;
				case 11: case 44: {
					int p = recipient(group,owner);
					// Classic Create With Properties encodes a single unit as zero.
					int number = op == 11 && mode == 0 ? 1 : mode;
					for (int j = 0; j < number; ++j)
						if (!create(p,kind,center(loc),op == 11 ? Word(n) : 0)) break;
					break;
				}
				case 13:
					if (n < 256) {
						auto &sw = v[SWITCH+n];
						if (mode == 4 || mode == 5) sw = mode == 4;
						if (mode == 6) sw ^= 1;
						if (mode == 11) sw = random()&1;
					}
					break;
				case 14:
					v[TIMER_SET] = 1;
					Opening::adjust(v[TIMER],mode,time > 86400000 ? 86400*FPS : time*FPS);
					break;
				case 15: case 16:
					if (op == 15 || (loc && loc <= uint32_t(v[NLOC]))) start_ai(owner,n,op == 15 ? 0 : loc);
					break;
				case 22: case 23: case 24: case 25: case 38: case 39: case 42: case 43:
				case 46: case 48: case 49: case 50: case 51: case 52: case 53:
					change(a,owner);
					break;
				case 26: case 27: case 45:
					for (int p = 0; p < 12; ++p) {
						if (!member(group,p,owner)) continue;
						if (op == 26 && p < 8) {
							if (kind == 0 || kind == 2) Opening::adjust(v[ORE+p],mode,n);
							if (kind == 1 || kind == 2) Opening::adjust(v[GAS+p],mode,n);
						}
						if (op == 27 && kind < 8) Opening::adjust(v[SCORE+p*8+kind],mode,n);
						if (op == 45 && kind < KINDS) Opening::adjust(v[DEATHS+p*KINDS+kind],mode,n);
					}
					break;
				case 54: case 55: v[TIMER_PAUSED] = op == 54; break;
				case 57:
					if (kind <= 2) for (int p = 0; p < 8; ++p) {
						if (owner == p || !member(group,p,owner)) continue;
						if (kind == 2) v[ALLY+owner] |= 1 << (8+p);
						else v[ALLY+owner] &= ~(1 << (8+p));
						if (kind) v[ALLY+owner] |= 1 << p;
						else v[ALLY+owner] &= ~(1 << p);
					}
					break;
				case 17: case 18: case 19: case 20: case 21:
				case 33: case 34: case 35: case 36: case 37:
					if (local) {
						v[BOARD_OP] = op >= 33 ? op-16 : op;
						v[BOARD_TITLE] = Word(str);
						v[BOARD_GOAL] = op >= 33 ? clamp(Word(n),0,1000000000) : 0;
						v[BOARD_KIND] = kind;
						v[BOARD_LOC] = Word(loc);
					}
					break;
				case 30: case 31: if (local) v[MUTED] = op == 30; break;
				case 32:
					if (local && mode >= 4 && mode <= 6)
						v[NO_CPU] = mode == 6 ? !v[NO_CPU] : mode == 5;
					break;
				case 47: break; // map comment
				default: bump(v[SKIPPED]); break;
			}
		}
		state[0] = preserve ? 0 : -1;
		state[1] = 0;
	}

	// Rescuable units already beside the landing party must be owned
	// before the first "commands zero heroes" loss condition is checked.
	void rescue() {
		for (int i = 0; i < count && budget > 0; ++i) {
			auto *a = units+i*ACTOR;
			if (a[TEAM] < 0 || a[TEAM] >= 8 || v[OWN+a[TEAM]] != 3 || a[TYPE] == 101) continue;
			for (int j = 0; j < count && --budget > 0; ++j) {
				auto *b = units+j*ACTOR;
				if (b[TEAM] != v[HUMAN] || b[TYPE] == 101 || (b[STATE]&UNFINISHED)) continue;
				int dx = a[CELL]%v[WIDTH] - b[CELL]%v[WIDTH];
				int dy = a[CELL]/v[WIDTH] - b[CELL]/v[WIDTH];
				if (dx*dx + dy*dy > 16) continue;
				a[TEAM] = v[HUMAN];
				if (!emit(48,a[ID],-1,0,a[TEAM])) return;
				break;
			}
		}
	}
	void leaderboard() {
		int op = v[BOARD_OP], kind = v[BOARD_KIND];
		if (!op) return;
		for (int p = 0; p < 8; ++p) {
			int &score = v[POINTS+p];
			score = -1;
			if (!active(p) || (v[NO_CPU] && (v[OWN+p] == 1 || v[OWN+p] == 5))) continue;
			if (op == 17 || op == 18) score = total(p,p,kind,op == 18 ? v[BOARD_LOC] : 0);
			if (op == 19) {
				if (kind == 2) score = clamp(v[ORE+p],0,1000000000)+clamp(v[GAS+p],0,1000000000);
				else score = kind == 1 ? v[GAS+p] : v[ORE+p];
			}
			if (op == 20) {
				Wide sum = 0;
				for (int k = 0; k < KINDS; ++k) if (is(kind,k)) sum += v[KILLS+p*KINDS+k];
				score = sum < 0 ? 0 : sum > 1000000000 ? 1000000000 : int(sum);
			}
			if (op == 21 && kind >= 0 && kind < 8) score = v[SCORE+8*p+kind];
		}
	}
	void step() {
		v[OUT] = 0;
		int dt = v[NOW]-v[LAST];
		if (!v[PAUSED]) {
			v[ELAPSED] = clamp(v[ELAPSED],0,1000000000)+dt;
			if (!v[TIMER_PAUSED]) v[TIMER] = v[TIMER] > dt ? v[TIMER]-dt : 0;
		}
		v[LAST] = v[NOW];
		bool scan = v[NOW] >= v[NEXT];
		if (scan) v[NEXT] = v[NOW]+30;
		if (v[NOW] == 0) rescue();
		for (int p = 0; p < 8 && !v[RESULT]; ++p) {
			if (!active(p)) continue;
			for (int i = 0; i < v[NTRIG] && !v[RESULT] && !v[OVERFLOW] && budget >= 0; ++i) {
				if (!v[NOW] && p == v[HUMAN]) {
					const uint8_t *r = records + i*2400, *mask = r+2372;
					int f = v[FORCE+p];
					if (!(r[2368]&8) && (mask[p] || mask[17] || (f >= 0 && f < 4 && mask[18+f])))
						for (int a = 320; a < 2368 && r[a+26]; a += 32)
							if (r[a+26] <= 2 && !(r[a+28]&2)) v[SCRIPTED] = 1;
				}
				execute(p,i,scan);
			}
		}
		if (v[AI_ENABLED] && !v[PAUSED] && !v[RESULT] && !v[OVERFLOW]) run_ai();
		if (budget >= 0) leaderboard();
		if (budget < 0) v[OVERFLOW] = 1;
	}
};
} // namespace lw
#include "ai.h"
