// SPDX-License-Identifier: MIT
#pragma once

namespace lw {
// Original SC stores 16-byte directory entries at the beginning. Later
// aiscript and bwscript files use a directory pointer and 16/8-byte entries.
// Addresses are absolute within one bank. Never walk into its directory.
struct ScriptBank {
	const uint8_t *data;
	int bytes, lo, hi, directory, stride;
	ScriptBank(const Campaign &m, bool expansion) {
		data = m.library + (expansion ? 4*Campaign::words(m.v[Campaign::MAIN_BYTES]) : 0);
		bytes = m.v[expansion ? Campaign::BW_BYTES : Campaign::MAIN_BYTES];
		stride = expansion ? 8 : 16;
		directory = hi = lo = 0;
		if (bytes < 12) return;
		uint32_t pos = Campaign::read(data);
		if (pos >= 4 && pos < uint32_t(bytes)) {
			directory = hi = int(pos);
			lo = 4;
		} else if (!expansion) {
			int pos = 0;
			while (pos+4 <= bytes && pos < 16384 && Campaign::read(data+pos)) pos += stride;
			lo = pos+4;
			hi = bytes;
		}
	}
	bool legal(Word pc) const { return pc >= lo && pc < hi && pc > 0; }
	Word find(uint32_t tag) const {
		if (!hi || !tag) return 0;
		int end = directory ? bytes : lo-4;
		for (int j = directory; j+stride <= end; j += stride) {
			uint32_t name = Campaign::read(data+j);
			if (!name) break;
			if (tag == name) {
				Word pc = Word(Campaign::read(data+j+4));
				return legal(pc) ? pc : 0;
			}
		}
		return 0;
	}
};

struct Director {
	using M = Campaign;
	M &m;
	Word *v;
	ScriptBank banks[2];
	enum { PC, TEAM, REGION, BANK, WAKE, RET, PREPARE, DEPTH, RESERVED, STRIDE, THREADS = 96 };
	explicit Director(M &state) : m(state), v(state.v), banks{{state,false},{state,true}} {}
	bool fork(int team, int region, int bank, Word pc) {
		if (!banks[bank].legal(pc)) return false;
		for (int i = 0; i < THREADS; ++i) {
			Word *s = v+M::THREAD+i*STRIDE;
			if (s[PC]) continue;
			for (int j = 0; j < STRIDE; ++j) s[j] = 0;
			s[PC] = pc; s[TEAM] = team; s[REGION] = region; s[BANK] = bank;
			return true;
		}
		return false;
	}
	void request(int team, Word type, Word n, Word priority) {
		if (type < 0 || type >= M::KINDS || !n || team == v[M::HUMAN]) return;
		auto &want = v[M::REQUEST+team*M::KINDS+type];
		Word cap = v[M::CAPS+team*M::KINDS+type];
		if (cap && n >= cap) n = cap-1;
		if ((want & 255) < n) want = (priority<<8) | n;
	}
	// PROGRESS is the last live lab snapshot: cap, completed level and
	// level currently in progress. Requests survive interruptions and retries.
	void study(int team, int id, int n, int priority) {
		if (team == v[M::HUMAN] || Research::lab(id) < 0 || n <= 0) return;
		int slot = team*Research::SLOTS+id;
		int progress = v[M::PROGRESS+slot];
		n = clamp(n,0,progress&255);
		Word &want = v[M::STUDY+slot];
		if (n > ((progress>>8)&255) && n > (want&255)) want = (priority<<8)|n;
	}
	bool pending(int team, bool dispatch) {
		auto *desired = v+M::STUDY+team*Research::SLOTS;
		auto *progress = v+M::PROGRESS+team*Research::SLOTS;
		int sent[Research::SLOTS];
		for (int i = 0; i < Research::SLOTS; ++i) sent[i] = 0;
		for (int slot = 0; slot < 12; ++slot) {
			int best = -1;
			for (int i = 0; i < (dispatch ? Research::SLOTS : Research::TECH); ++i) {
				if (!desired[i] || sent[i]) continue;
				int level = (progress[i]>>8)&255, started = (progress[i]>>16)&255;
				if ((desired[i]&255) <= level || level >= (progress[i]&255)) desired[i] = 0;
				else if (!dispatch && started < (desired[i]&255)) return true;
				else if (!started && (best < 0 || (desired[i]>>8) > (desired[best]>>8))) best = i;
			}
			if (!dispatch || best < 0) break;
			if (!m.emit(M::RESEARCH,team,best)) break;
			sent[best] = 1;
		}
		return false;
	}
	void load(int team, int location, int op) {
		// Positive SPACE is the carrier's unreserved room. A negative value
		// is the passenger's slot requirement. Reserve in stable actor order.
		for (int i = 0; i < m.count && m.budget > 0; ++i) {
			auto *a = m.units+i*M::ACTOR;
			--m.budget;
			if (a[M::TEAM] != team || (a[M::STATE] & (M::UNFINISHED|M::HIDDEN)) || !m.at(a[M::CELL],location)) continue;
			if (op == M::UNLOAD) {
				if (Transport::carrier(a[M::TYPE]) && a[M::TYPE] != 125) m.emit(op,a[M::ID]);
				continue;
			}
			if (a[M::SPACE] >= 0 || a[M::SPACE] < -8) continue;
			int best = -1, score = 0;
			for (int j = 0; j < m.count && m.budget > 0; ++j) {
				auto *b = m.units+j*M::ACTOR;
				--m.budget;
				if (b[M::TEAM] != team || (op == M::GARRISON) != (b[M::TYPE] == 125) ||
						!Transport::accepts(b[M::TYPE],a[M::TYPE],-a[M::SPACE],b[M::SPACE]) ||
						(op == M::GARRISON && !m.at(b[M::CELL],location))) continue;
				int width = v[M::WIDTH], from = clamp(a[M::CELL],0,65535), to = clamp(b[M::CELL],0,65535);
				int x = from%width-to%width, y = from/width-to/width;
				int dist = x*x+clamp(y,-32000,32000)*clamp(y,-32000,32000);
				if (best < 0 || dist < score) { best = j; score = dist; }
			}
			if (best < 0) continue;
			auto *b = m.units+best*M::ACTOR;
			if (!m.emit(op,a[M::ID],b[M::ID])) return;
			b[M::SPACE] += a[M::SPACE];
			a[M::SPACE] = 0;
			a[M::STATE] |= M::BUSY;
		}
	}
	// Guard posts are persistent jobs. Keep a guard's stable actor ID while
	// it responds to attacks and refill the post after loss or conversion.
	static int distance2(int from, int to, int width) {
		from = clamp(from,0,65535);
		to = clamp(to,0,65535);
		int dx = from%width-to%width, dy = from/width-to/width;
		return dx*dx+clamp(dy,-32000,32000)*clamp(dy,-32000,32000);
	}
	void post(int team, int type, int region, int marker) {
		if (type < 0 || type >= M::KINDS || team == v[M::HUMAN]) return;
		auto *rows = v+M::POSTS+team*M::POST_LIMIT*3;
		int key = clamp(region,0,255) | marker<<8;
		for (int i = 0; i < M::POST_LIMIT; ++i) {
			auto *row = rows+3*i;
			if (row[0] == type+1 && row[1] == key) return;
			if (row[0]) continue;
			row[0] = type+1; row[1] = key; row[2] = 0;
			v[M::AI_TEAMS] |= 1<<team;
			return;
		}
	}
	int anchor(int team, int key) {
		int region = key&255, marker = key>>8, base = m.center(region), best = -1;
		int target = -1;
		for (int i = 0; i < m.count && --m.budget > 0; ++i) {
			auto *u = m.units+i*M::ACTOR;
			if (u[M::TEAM] != team || !(u[M::STATE]&M::HQ) || !m.is(229,u[M::TYPE])) continue;
			int score = base < 0 ? 0 : distance2(base,u[M::CELL],v[M::WIDTH]);
			if (best < 0 || score < best) { best = score; target = u[M::CELL]; }
		}
		if (base < 0 || (target >= 0 && best <= 144)) base = target;
		if (base < 0 || !marker) return base;
		best = 20*20;
		target = base;
		for (int i = 0; i < m.count && --m.budget > 0; ++i) {
			auto *u = m.units+i*M::ACTOR;
			int k = u[M::TYPE];
			bool mineral = k >= 176 && k <= 178;
			bool gas = k == 188 || (u[M::TEAM] == team && (k == 110 || k == 149 || k == 157));
			if (marker == 1 ? !mineral : !gas) continue;
			int score = distance2(base,u[M::CELL],v[M::WIDTH]);
			if (score < best) { best = score; target = u[M::CELL]; }
		}
		return target;
	}
	void guard(int team) {
		auto *rows = v+M::POSTS+team*M::POST_LIMIT*3;
		int need[M::KINDS];
		for (int k = 0; k < M::KINDS; ++k) need[k] = 0;
		for (int i = 0; i < M::POST_LIMIT && rows[3*i] && m.budget > 0; ++i) {
			auto *row = rows+3*i;
			int k = clamp(row[0],1,M::KINDS)-1;
			int cell = anchor(team,row[1]), best = -1;
			if (cell < 0) continue;
			request(team,k,++need[k],60);
			Word *choice = nullptr;
			for (int j = 0; j < m.count && --m.budget > 0; ++j) {
				auto *u = m.units+j*M::ACTOR;
				if (u[M::TYPE] != k || u[M::TEAM] != team || u[M::ID] < 0 || u[M::ID] >= 32768 ||
						(u[M::STATE]&(M::HIDDEN|M::UNFINISHED))) continue;
				bool assigned = false;
				for (int r = 0; r < i; ++r) if (rows[3*r+2] == u[M::ID]+1) assigned = true;
				if (assigned) continue;
				if (row[2] == u[M::ID]+1) { choice = u; break; }
				if ((u[M::STATE]&M::BUSY) || (u[M::STATE]>>M::TARGET_SHIFT)) continue;
				int score = distance2(cell,u[M::CELL],v[M::WIDTH]);
				if (best < 0 || score < best) { choice = u; best = score; }
			}
			row[2] = choice ? choice[M::ID]+1 : 0;
			if (!choice || (choice[M::STATE]&M::BUSY) || (choice[M::STATE]>>M::TARGET_SHIFT)) continue;
			choice[M::STATE] |= M::BUSY;
			if (distance2(cell,choice[M::CELL],v[M::WIDTH]) > 9) m.emit(M::GUARD,choice[M::ID],cell);
		}
		// Spread available defenders around separate towns. Never pull a unit
		// from a live attack, load order or existing guard post.
		if (!(v[M::COVER+team]&3)) return;
		int index = 0;
		for (int j = 0; j < m.count && index < 16 && --m.budget > 0; ++j) {
			auto *base = m.units+j*M::ACTOR;
			if (base[M::TEAM] != team || !m.is(229,base[M::TYPE]) ||
					!(base[M::STATE]&M::HQ) || (base[M::STATE]&M::UNFINISHED)) continue;
			++index;
			int best = -1;
			Word *choice = nullptr;
			for (int i = 0; i < m.count && --m.budget > 0; ++i) {
				auto *u = m.units+i*M::ACTOR;
				int status = u[M::STATE];
				if (u[M::TEAM] != team || !(status&M::ARMED) || !m.is(229,u[M::TYPE]) ||
						(status&(M::BUSY|M::UNFINISHED|M::HIDDEN)) || (status>>M::TARGET_SHIFT)) continue;
				int dist = distance2(base[M::CELL],u[M::CELL],v[M::WIDTH]);
				if (best < 0 || dist < best) { best = dist; choice = u; }
			}
			if (choice) {
				choice[M::STATE] |= M::BUSY;
				if (best > 49) m.emit(M::GUARD,choice[M::ID],base[M::CELL]);
			}
			if ((v[M::COVER+team]&1) && v[M::MIN_FORCE+team]>0) {
				for (int t = 0; t < 2; ++t) {
					int k = clamp(v[M::BASIC+2*team+t],0,M::KINDS)-1;
					if (k >= 0) request(team,k,index,25);
				}
			}
		}
	}
	// Each completed silo holds one missile. A launch ties up a live Ghost
	// until impact. The battlefield cancels it if that spotter is interrupted.
	bool missile(int team, int op, int cell = -1) {
		Word *silo = nullptr, *spotter = nullptr;
		int best = -1;
		for (int i = 0; i < m.count && --m.budget > 0; ++i) {
			auto *u = m.units+i*M::ACTOR;
			int flags = u[M::STATE];
			if (u[M::TEAM] != team || (flags&(M::HIDDEN|M::UNFINISHED))) continue;
			if (u[M::TYPE] == 108 && bool(flags&M::STOCKED) == (op != 107) && !silo) silo = u;
			if (op == 107 || u[M::TYPE] != 1 || (flags&M::BUSY)) continue;
			int dist = distance2(cell,u[M::CELL],v[M::WIDTH]);
			if (best < 0 || dist < best) { best = dist; spotter = u; }
		}
		if (!silo) return false;
		if (op == 107) {
			silo[M::STATE] |= M::STOCKED;
			return m.emit(M::ARM_SILO,silo[M::ID]);
		}
		if (!spotter || cell < 0 || cell >= v[M::WIDTH]*v[M::HEIGHT]) return false;
		if (!m.emit(M::STRIKE,spotter[M::ID],cell,silo[M::ID])) return false;
		silo[M::STATE] &= ~M::STOCKED;
		spotter[M::STATE] |= M::BUSY;
		v[M::LAST_BLAST+team] = v[M::ELAPSED];
		return true;
	}
	void strategic(int team) {
		int interval = v[M::NUKE_TIMER+team];
		if (interval <= 0 || Wide(v[M::ELAPSED])-v[M::LAST_BLAST+team] < interval) return;
		for (int i = 0; i < m.count && --m.budget > 0; ++i) {
			auto *u = m.units+i*M::ACTOR;
			int p = u[M::TEAM];
			if (p < 0 || p >= 8 || !(u[M::STATE]&M::HQ) || m.ally(team,p) || !m.active(p) || !m.is(229,u[M::TYPE])) continue;
			missile(team,89,u[M::CELL]);
			break;
		}
	}
	// Select a hostile base first. Ties follow the stable match unit order.
	void attack(int team, bool all, bool random_target = false) {
		if (team == v[M::HUMAN]) return;
		int best = -1, cell = -1;
		for (int j = 0; j < m.count; ++j) {
			const auto *u = m.units+j*M::ACTOR;
			int p = u[M::TEAM];
			if ((u[M::STATE]&M::HIDDEN) || p < 0 || p >= 8 || !m.active(p) || m.ally(team,p) || !m.is(229,u[M::TYPE]) || u[M::TYPE] == 101) continue;
			int score = random_target ? m.random() : (p == v[M::HUMAN] ? 2 : 0) + int(bool(u[M::STATE]&M::HQ));
			if (score > best) { best = score; cell = u[M::CELL]; }
		}
		if (cell < 0) return;
		auto *party = v+M::WAVE+team*M::KINDS;
		for (int j = 0; j < m.count; ++j) {
			auto *u = m.units+j*M::ACTOR;
			int type = u[M::TYPE];
			if (u[M::TEAM] != team || !m.is(229,type) || !(u[M::STATE]&M::ARMED) || (u[M::STATE]&(M::UNFINISHED|M::HIDDEN))) continue;
			if (!all && party[type] <= 0) continue;
			if (party[type] > 0) --party[type];
			if (!m.emit(M::ASSAULT,u[M::ID],cell)) break;
			u[M::STATE] |= M::BUSY;
			M::bump(v[M::AI_ORDERS]);
		}
		m.budget -= 2*m.count;
	}
	// Respond only to a live hostile party targeting this town's owner.
	// Match ground/air and walkable/blocked defense lists independently.
	void defend(int team) {
		int target = -1, group = 0, help = -1;
		for (int i = 0; i < m.count; ++i) {
			auto *a = m.units+i*M::ACTOR;
			int p = a[M::TEAM], flags = a[M::STATE];
			int owner = (flags>>M::TARGET_SHIFT)-1;
			if (owner < 0 || owner >= 8 || p < 0 || p >= 8 || m.ally(team,p) ||
					!m.is(229,a[M::TYPE]) || !(flags&M::ARMED)) continue;
			if (owner != team) {
				if (!(v[M::COVER+owner]&4) || !m.ally(team,owner)) continue;
				help = owner;
			}
			target = a[M::CELL];
			group = int(bool(flags&M::FLYING)) + 2*int(bool(flags&M::ISLAND));
			break;
		}
		if (target < 0) return;
		auto *list = v+M::DEFENSE+(4*team+group)*M::KINDS;
		int used[M::KINDS];
		for (int k = 0; k < M::KINDS; ++k) used[k] = 0;
		int strength = 0;
		const int minimum = clamp(v[M::MIN_FORCE+team],help >= 0 || (v[M::COVER+team]&2) ? 1 : 0,255), maximum = v[M::MAX_FORCE+team];
		for (int pass = 0; pass < 2; ++pass) {
			if (pass && strength >= minimum) break;
			for (int i = 0; i < m.count; ++i) {
				auto *u = m.units+i*M::ACTOR;
				int k = u[M::TYPE], status = u[M::STATE];
				if (u[M::TEAM] != team || !m.is(229,k) || !(status&M::ARMED) ||
						(status&(M::UNFINISHED|M::BUSY|M::HIDDEN)) || (status>>M::TARGET_SHIFT)) continue;
				if (!pass && used[k] >= list[k]) continue;
				int cost = clamp(v[M::FLAGS+k]>>8,1,65535);
				if (maximum && strength+cost > maximum) continue;
				if (!m.emit(M::DEFEND,u[M::ID],target)) return;
				u[M::STATE] |= M::BUSY;
				++used[k];
				M::bump(v[M::RESPONSES]);
				if (help >= 0) v[M::COVER+help] &= ~4;
				strength += cost;
				if (pass && strength >= minimum) break;
			}
		}
	}
	void produce(int team) {
		// Hand requested types to the same affordability, prerequisite and
		// placement checks used for player commands. Retry blocked requests.
		Word count[M::KINDS];
		for (int i = 0; i < M::KINDS; ++i) count[i] = 0;
		for (int j = 0; j < m.count; ++j) {
			const auto *u = m.units+j*M::ACTOR;
			if (u[M::TEAM] == team && m.is(229,u[M::TYPE])) ++count[u[M::TYPE]];
		}
		if (v[M::LOGISTICS+team] == 1) {
			const int candidates[] = {11,69,84};
			for (int k : candidates) {
				if (!count[k == 11 ? 114 : 155]) continue;
				int cap = v[M::CAPS+team*M::KINDS+k];
				request(team,k,cap ? clamp(cap-1,0,5) : 3,50);
			}
		}
		auto *desired = v+M::REQUEST+team*M::KINDS;
		for (int slot = 0; slot < 4; ++slot) {
			int best = -1;
			for (int k = 0; k < M::KINDS; ++k) {
				if (!desired[k] || count[k] < 0) continue;
				if (count[k] >= (desired[k]&255)) desired[k] = 0;
				else if (best < 0 || (desired[k]>>8) > (desired[best]>>8)) best = k;
			}
			if (best < 0) {
				if (!slot && v[M::DEFAULT_BUILD+team] && v[M::ORE+team] > 600 && v[M::GAS+team] > 300) {
					int basic = count[106] ? 0 : count[154] ? 65 : 37;
					int cap = v[M::CAPS+team*M::KINDS+basic];
					if (!cap || count[basic] < cap-1) m.emit(M::PRODUCTION,team,basic,1);
				}
				break;
			}
			m.emit(M::PRODUCTION,team,best,(desired[best]&255)-count[best]);
			count[best] = -1;
		}
	}
	void execute(Word *s) {
		// Operand byte lengths of the classic command set. A debug string,
		// unknown opcode or invalid branch stops only its own thread.
		static constexpr uint8_t widths[] = {
			2,4,2,0,0,3,4,4,3,3,3,0,3,0,0,0, 0,0,0,3,3,3,3,3,3,3,3,0,0,0,0,1,
			0,0,1,0,0,0,0,4,0,0,0,0,0,1,2,0, 3,3,0,0,0,0,0,2,0,6,3,1,2,3,3,2,
			2,0,2,1,2,3,3,0,2,3,2,3,3,0,3,1, 0,0,0,4,6,0,0,1,1,0,0,0,0,4,6,4,
			3,0,0,0,0,0,0,0,0,4,4,0,6,4,0,3,3
		};
		int p = s[TEAM];
		if (p < 0 || p >= 8 || (s[BANK] != 0 && s[BANK] != 1)) { s[PC] = 0; return; }
		const auto &bank = banks[s[BANK]];
		auto *wave = v+M::WAVE+p*M::KINDS;
		int now = v[M::ELAPSED];
		for (int i = 0; i < 256 && m.budget > 0; ++i) {
			Word start = s[PC];
			if (!bank.legal(start)) break;
			auto op = bank.data[start];
			if (op >= sizeof(widths) || start+1+widths[op] > bank.hi || op == 39 || op == 40) break;
			auto *a = bank.data+start+1;
			int size = widths[op], n = size ? a[0] : 0, type = size >= 3 ? M::half(a+1) : 0;
			s[PC] += 1+size;
			M::bump(v[M::AI_STEPS]);
			switch (op) {
				case 0: s[PC] = M::half(a); break;
				case 1: case 93: case 106: {
					int has = m.total(op == 93 ? 14 : p,p,M::half(a));
					if (op == 1 ? !has : has) s[PC] = M::half(a+2);
					break;
				}
				case 2: s[WAKE] = now + M::half(a); return;
				case 3: case 4: case 56: v[M::AI_TEAMS] |= 1 << p; break;
				case 16: v[M::COVER+p] |= 1; break;
				case 61: post(p,M::half(a),s[REGION],a[2]); break;
				case 92: v[M::COVER+p] |= 2; break;
				case 110: v[M::COVER+p] |= 4; break;
				case 45: v[M::NUKE_TIMER+p] = n*60*M::FPS; break;
				case 102: v[M::LAST_BLAST+p] = now; break;
				case 107: missile(p,107); break;
				case 89: missile(p,op,m.center(s[REGION])); break;
				case 109: {
					int x = M::half(a)/32, y = M::half(a+2)/32;
					if (x < v[M::WIDTH] && y < v[M::HEIGHT]) missile(p,op,x+y*v[M::WIDTH]);
					break;
				}
				case 98: s[RESERVED] = 1; break;
				case 97:
					for (int j = 0; j < THREADS; ++j) {
						auto *other = v+M::THREAD+j*STRIDE;
						if (other[RESERVED]) other[PC] = 0;
					}
					s[PC] = 0;
					return;
				case 19: case 20: case 21: case 22:
					if (type < M::KINDS && (op == 19 || op == 22)) {
						auto &first = v[M::BASIC+2*p+(op == 22)];
						if (!first) first = type+1;
					}
					request(p,type,n,70); break;
				case 6: case 69:
					request(p,type,n,op == 6 ? a[3] : 70); break;
				case 7: if (type < Research::TECH) study(p,type,n,a[3]); break;
				case 8: study(p,Research::TECH+M::half(a),1,a[2]); break;
				case 71:
					if (pending(p,false)) { s[PC] = start; s[WAKE] = now+12; return; }
					break;
				case 9: case 10: case 62: case 70: case 76: case 78:
					if (m.total(p,p,type,0,op == 10) < n) {
						if (op == 62 || op == 70 || op == 76) request(p,type,n,90);
						s[PC] = start; s[WAKE] = now+12; return;
					}
					break;
				case 11:
					for (int k = 0; k < M::KINDS; ++k) wave[k] = 0;
					break;
				case 12: case 96:
					if (type < M::KINDS) {
						wave[type] = clamp(wave[type],0,64)+clamp(n,0,64);
						if (wave[type] > 64) wave[type] = 64;
						request(p,type,wave[type],80);
					}
					break;
				case 13: s[PREPARE] = now; break;
				case 14: case 100: attack(p,false); break;
				case 23: case 24: case 25: case 26:
					if (type < M::KINDS) v[M::DEFENSE+(p*4+op-23)*M::KINDS+type] = n;
					break;
				case 27: case 28: case 29: case 30:
					if (op == 27 || op == 30) v[M::BASIC+2*p+(op == 30)] = 0;
					for (int k = 0; k < M::KINDS; ++k) v[M::DEFENSE+(p*4+op-27)*M::KINDS+k] = 0;
					break;
				case 31: attack(p,true,n != 0); break;
				case 34: v[M::MIN_FORCE+p] = n; break;
				case 35: case 54: v[M::DEFAULT_BUILD+p] = op == 54; break;
				case 46: v[M::MAX_FORCE+p] = M::half(a); break;
				case 75:
					if (type < M::KINDS) {
						// Zero means unlimited internally. An explicit define_max(0)
						// disables production and cancels any unfilled request.
						int cap = n == 255 ? 0 : n+1;
						v[M::CAPS+p*M::KINDS+type] = cap;
						auto &want = v[M::REQUEST+p*M::KINDS+type];
						if (cap && (want&255) >= cap) want = n ? (want&0xff00)|n : 0;
					}
					break;
				case 32: case 33:
					for (int q = 0; q < 8; ++q) {
						if (q == p || !m.total(q,p,229,s[REGION])) continue;
						if (op == 33) v[M::ALLY+p] |= 1 << q;
						else v[M::ALLY+p] &= ~(1 << q);
					}
					break;
				case 36: s[PC] = 0; return;
				case 37: m.emit(M::RESCUE,p); break;
				case 41: load(p,s[REGION],M::GARRISON); break;
				case 43: v[M::LOGISTICS+p] = -1; break;
				case 44: if (v[M::LOGISTICS+p] >= 0) v[M::LOGISTICS+p] = 1; break;
				case 85: load(p,s[REGION],M::BOARD); break;
				case 86: load(p,s[REGION],M::UNLOAD); break;
				case 48: if (m.random() < n) s[PC] = type; break;
				case 49: if (now >= n*60*M::FPS) s[PC] = type; break;
				case 57: s[PC] = M::half(a + (v[M::RACE] == 1 ? 0 : v[M::RACE] == 0 ? 2 : 4)); break;
				case 60: s[PC] = M::half(a); break;
				case 64: s[RET] = s[PC]; s[PC] = M::half(a); break;
				case 65: s[PC] = s[RET]; s[RET] = 0; break;
				case 72: if (!fork(p,s[REGION],s[BANK],M::half(a))) M::bump(v[M::AI_FAILED]); break;
				case 82:
					if (v[M::ORE+p] < 500) Opening::adjust(v[M::ORE+p],8,2000);
					if (v[M::GAS+p] < 500) Opening::adjust(v[M::GAS+p],8,2000);
					break;
				case 84: case 94:
					for (int q = 0; q < 8; ++q) {
						if ((op == 84 ? p == q : m.active(q) && !m.ally(p,q)) &&
								v[M::ORE+q] >= M::half(a) && v[M::GAS+q] >= M::half(a+2)) s[PC] = M::half(a+4);
					}
					break;
				case 87: case 88:
					if (n < 8) {
						if (op == 87) v[M::VISION+p] |= 1 << n;
						else v[M::VISION+p] &= ~(1 << n);
					}
					break;
				case 105: v[M::RANDOM] = Word(M::read(a)); break;
				case 108: {
					int x = M::half(a+2)/32, y = M::half(a+4)/32;
					if (x < v[M::WIDTH] && y < v[M::HEIGHT]) m.create(p,M::half(a),x+y*v[M::WIDTH],0);
					break;
				}
				default: M::bump(v[M::SKIPPED]); break;
			}
		}
		s[PC] = 0;
		M::bump(v[M::AI_FAILED]);
	}
};

inline void Campaign::start_ai(int owner, uint32_t tag, uint32_t loc) {
	if (!v[AI_ENABLED]) return;
	Director d(*this);
	for (int bank = 1; bank >= 0; --bank) {
		Word pc = d.banks[bank].find(tag);
		if (pc && d.fork(owner,int(loc),bank,pc)) { bump(v[AI_STARTED]); return; }
	}
	bump(v[AI_FAILED]);
}
inline void Campaign::run_ai() {
	Director d(*this);
	for (int i = 0; i < Director::THREADS && budget > 0; ++i) {
		auto *s = v+THREAD+i*Director::STRIDE;
		if (s[Director::PC] && s[Director::WAKE] <= v[ELAPSED]) d.execute(s);
	}
	if (v[ELAPSED] >= v[AI_AT]) {
		for (int p = 0; p < 8; ++p)
			if (p != v[HUMAN] && (v[AI_TEAMS] & (1 << p))) {
				d.pending(p,true);
				d.produce(p);
				d.strategic(p);
				d.defend(p);
				d.guard(p);
			}
		v[AI_AT] = v[ELAPSED]+FPS;
	}
}
} // namespace lw
