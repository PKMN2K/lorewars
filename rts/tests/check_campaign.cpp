// SPDX-License-Identifier: MIT
// Synthetic CHK and AI data. No retail assets or engine required.
#include "../combat/campaign.h"
#include <cassert>
#include <cstdio>
#include <vector>
using namespace lw;
using C = Campaign;

struct Fixture {
	std::vector<Word> v;
	explicit Fixture(int n = 2, int actors = 0, int ai = 0, int bw = 0) :
			v(C::FIXED+n*(C::RECORD+16)+(actors+C::MAX_NEW)*C::ACTOR+C::words(ai)+C::words(bw)) {
		v[C::WIDTH] = v[C::HEIGHT] = 16;
		v[C::NTRIG] = n;
		v[C::COUNT] = actors;
		v[C::MAIN_BYTES] = ai;
		v[C::BW_BYTES] = bw;
		v[C::OWN] = 6;
		v[C::OWN+1] = 5;
		v[C::FORCE+1] = 1;
		v[C::FLAGS] = 8;
		v[C::FLAGS+106] = 16;
		v[C::NLOC] = 64;
		v[C::LOC+6] = v[C::LOC+7] = 64;
		v[C::LOC+8] = v[C::LOC+9] = 96;
		v[C::LOC+10] = v[C::LOC+11] = 128;
		v[C::AI_ENABLED] = 1;
		for (int i = 0; i < n; ++i) {
			record(i)[2372] = 1;
			record(i)[15] = 22;
		}
	}
	uint8_t *record(int i) { return reinterpret_cast<uint8_t *>(v.data()+C::FIXED+16*v[C::NTRIG])+i*2400; }
	uint8_t *action(int record_id, int row, int op) {
		auto *a = record(record_id)+320+row*32;
		a[26] = uint8_t(op);
		return a;
	}
	void actor(int i, int type, int team, int cell, int state = 0) {
		auto *u = C(v.data()).units+C::ACTOR*i;
		u[C::TYPE]=type; u[C::TEAM]=team; u[C::CELL]=cell; u[C::STATE]=state; u[C::ID]=i;
	}
	void step(int tick) {
		v[C::NOW]=tick;
		assert(C::valid(v.data(),v.size()));
		assert(!C::valid(v.data(),v.size()-1));
		C(v.data()).step();
		assert(!v[C::OVERFLOW]);
	}
};

static void continuation() {
	Fixture f(4);
	auto *a=f.action(0,0,26);
	a[16]=13; a[20]=25; a[27]=8;
	a=f.action(0,1,4); a[12]=250;
	a=f.action(0,2,13); a[20]=240; a[27]=4;
	f.action(0,3,3);
	a=f.record(1); a[15]=11; a[14]=2; a[16]=240;
	a=f.action(1,0,26); a[16]=13; a[20]=10; a[27]=8;
	f.action(1,1,9)[4]=19;
	f.action(2,0,1)[28]=2;
	f.record(3)[2368]=8;
	f.action(3,0,2);
	f.step(0);
	assert(f.v[C::ORE]==25 && !f.v[C::RESULT] && !f.v[C::SWITCH+240]);
	f.step(5);
	assert(!f.v[C::SWITCH+240] && f.v[C::ORE]==25);
	f.step(6);
	assert(f.v[C::SWITCH+240]==1 && !f.v[C::OUT]);
	f.step(30);
	assert(f.v[C::ORE]==60 && f.v[C::OUT]==1 && f.v[C::EVENT+2]==19);
	f.step(36); // Finish the second wait before the next condition pass.
	f.step(60);
	assert(f.v[C::ORE]==85 && !f.v[C::OUT] && !f.v[C::RESULT]);
}

static void geography() {
	Fixture f(3,3);
	f.actor(0,0,1,0);
	f.actor(1,0,1,51);
	f.actor(2,106,1,0);
	auto *a=f.record(0);
	a[0]=1; a[4]=19; a[8]=1; a[12]=230; a[14]=10; a[15]=3;
	a=f.action(0,0,48);
	a[0]=1; a[16]=1; a[20]=13; a[24]=230;
	a=f.action(0,1,46);
	a[0]=1; a[16]=13; a[20]=2; a[24]=230; a[27]=2;
	a=f.action(0,2,11);
	a[0]=1; a[16]=13; a[20]=7; a[24]=28; // classic single-unit form
	a=f.action(0,3,23);
	a[0]=1; a[16]=1; a[24]=231;
	a=f.record(1); a[15]=15; a[4]=1; a[8]=1; a[12]=106;
	a+=20; a[15]=2; a[4]=13; a[12]=28; a[8]=1;
	f.action(1,0,1);
	f.action(2,0,2);
	f.step(0);
	assert(f.v[C::OUT]==4 && f.v[C::RESULT]==1 && f.v[C::SCRIPTED]);
	assert(f.v[C::EVENT]==48 && f.v[C::EVENT+1]==0 && f.v[C::EVENT+4]==0);
	assert(f.v[C::EVENT+6]==46 && f.v[C::EVENT+8]==51);
	assert(f.v[C::EVENT+12]==44 && f.v[C::EVENT+16]==7);
	assert(f.v[C::DEATHS+228+106]==1);
}
static void timer_and_rescue() {
	Fixture f(3,2);
	f.v[C::OWN+2]=3;
	f.actor(0,0,0,1); f.actor(1,88,2,2);
	auto *a=f.action(0,0,14); a[12]=5; a[27]=7;
	f.action(0,1,54);
	a=f.action(0,2,4); a[12]=0xe8; a[13]=3;
	f.action(0,3,55);
	a=f.record(1); a[15]=2; a[4]=13; a[12]=88; a[14]=1;
	f.action(1,0,2);
	a=f.record(2); a[15]=1; a[14]=1;
	f.action(2,0,1);
	f.step(0);
	assert(f.v[C::EVENT]==48 && !f.v[C::RESULT]);
	f.step(24);
	assert(f.v[C::TIMER]==120 && !f.v[C::TIMER_PAUSED]);
	f.step(144);
	assert(f.v[C::RESULT]==1);
	Fixture loss(1);
	a=loss.record(0); a[15]=2; a[4]=26; a[12]=229; a[14]=10;
	loss.action(0,0,2);
	loss.step(0);
	assert(loss.v[C::RESULT]==2);
}
static void ai(bool expansion, bool malformed) {
	Fixture f(1,2,expansion?0:48,expansion?48:0);
	f.actor(0,106,0,111,C::HQ); f.actor(1,0,1,10,C::ARMED);
	auto *r=f.record(0);
	r[2372]=0; r[2373]=1;
	auto *a=f.action(0,0,16); a[0]=1; a[20]='A';
	auto *bank=f.record(1);
	int pc=expansion?4:20;
	auto *entry=bank+(expansion?32:0);
	if (expansion) bank[0]=32;
	entry[0]='A'; entry[4]=uint8_t(pc);
	if (malformed) {
		bank[pc]=0; bank[pc+1]=uint8_t(pc); // self-loop bounded by instruction budget
	} else {
		const uint8_t program[]={56,3,6,2,0,0,60,2,10,0,11,12,1,0,0,13,14,36};
		for (unsigned j=0;j<sizeof(program);++j) bank[pc+j]=program[j];
	}
	f.step(0);
	assert(f.v[C::AI_STARTED]==1);
	if (malformed) {
		assert(f.v[C::AI_FAILED]==1 && f.v[C::AI_STEPS]==256);
		return;
	}
	assert(f.v[C::AI_TEAMS]==2 && f.v[C::EVENT]==C::PRODUCTION && f.v[C::EVENT+3]==1);
	f.step(9); assert(f.v[C::OUT]==0);
	f.step(10);
	assert(f.v[C::EVENT]==C::ASSAULT && f.v[C::EVENT+2]==111 && f.v[C::AI_ORDERS]==1);
	f.step(20); assert(!f.v[C::OUT] && !f.v[C::AI_FAILED]);
}
static void defense() {
	Fixture f(1,4,56);
	auto *r=f.record(0);
	r[2372]=0; r[2373]=1;
	f.action(0,0,15)[20]='D';
	auto *bank=f.record(1);
	bank[0]='D'; bank[4]=20;
	// Limit the production request to 3. Allow 2 infantry on defense,
	// then restrict the force to the DAT score of one infantry unit.
	const uint8_t program[]={3,75,3,0,0,6,10,0,0,60,23,2,0,0,46,100,0,36};
	for (unsigned j=0;j<sizeof(program);++j) bank[20+j]=program[j];
	f.v[C::FLAGS]=8|(100<<8);
	f.actor(0,0,0,117,C::ARMED|(2<<C::TARGET_SHIFT));
	f.actor(1,0,1,45,C::ARMED);
	f.actor(2,0,1,61,C::ARMED);
	f.actor(3,106,1,48,C::HQ);
	f.step(0);
	assert(f.v[C::OUT]==2 && f.v[C::EVENT]==C::PRODUCTION && f.v[C::EVENT+3]==1);
	assert(f.v[C::EVENT+6]==C::DEFEND && f.v[C::EVENT+7]==1 && f.v[C::EVENT+8]==117);
	assert(f.v[C::RESPONSES]==1);
	f.actor(0,0,0,117,C::ARMED|C::FLYING|(2<<C::TARGET_SHIFT));
	f.step(24);
	assert(f.v[C::RESPONSES]==1); // no air response signed up
}

int main() {
	defense();
	continuation();
	geography();
	timer_and_rescue();
	ai(false,false); ai(true,false); ai(false,true);
	std::puts("Campaign state, timing, locations, transfers, outcomes, production caps, defense and both AI bank layouts passed.");
}
