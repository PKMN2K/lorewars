// SPDX-License-Identifier: MIT
// Synthetic CHK and AI data. No retail assets or engine required.
#include "../combat/campaign.h"
#include "../combat/cinema.h"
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

static void research_tables() {
	using R = Research;
	static_assert(R::ROWS==1104 && R::STRIDE==26 && R::COUNT==2690);
	static_assert(C::PROGRESS==27801 && C::FIXED==29472 && C::ACTOR==6);
	assert(R::lab(7)==122 && R::lab(54)==120 && R::lab(61)==112 && R::lab(93)==135);
	for (bool tech : {false,true}) for (bool bw : {false,true}) {
		Word packet[R::COUNT]={};
		int n = tech ? (bw ? 44 : 24) : (bw ? 61 : 46);
		packet[0]=tech;
		packet[1]=n*((tech ? 18 : 20)+bw);
		packet[2]=38*n;
		packet[3]=n*(tech ? 9 : 13)+(n&1);
		auto *data=reinterpret_cast<uint8_t *>(packet+R::DAT);
		auto *limits=reinterpret_cast<uint8_t *>(packet+R::LIMITS);
		auto *prices=reinterpret_cast<uint8_t *>(packet+R::PRICES);
		prices[1]=1;
		data[2]=100;
		data[(tech ? 17 : 19)*n+1]=1;
		limits[26*n]=1; // player zero takes defaults
		limits[24*n]=tech ? 1 : 3;
		limits[25*n]=1;
		limits[n]=0; // player one has a personal lock
		auto *custom=prices+n+(n&1);
		custom[0]=75;
		custom[2*n]=31;
		custom[4*n]=9;
		custom[6*n]=45;
		R::run(packet);
		auto *row=packet+R::ROWS;
		assert(packet[0]==n && row[2]==75 && row[R::STRIDE+2]==100);
		assert(row[10]==(tech ? 1 : 3) && row[11]==0 && row[18]==1 && row[19]==0);
		if (tech) assert(row[3]==0 && row[4]==31 && row[6]==9 && row[8]==45);
		else assert(row[3]==31 && row[4]==9 && row[5]==45);
		packet[1]=1;
		R::run(packet);
		assert(packet[0]==0);
	}
	Word prices[]={7,1,3,100,75,100,75,4000,480};
	R::quote(prices);
	assert(prices[0]==175 && prices[1]==175 && prices[2]==4480 && prices[3]==116 && prices[4]);
	Word blocked[]={7,1,1,100,75,100,75,4000,480};
	R::quote(blocked);
	assert(!blocked[4]);
	Word armor[]={40*256,10*256,0,1,3,6*256,1,2};
	Damage::shielded(armor);
	assert(armor[0]==40*256 && armor[1]==6*256);
	Word stats[Improvements::COUNT]={};
	stats[Improvements::LEVEL+7]=2;
	stats[Improvements::LEVEL+16]=1;
	stats[Improvements::GROUND]=7; stats[Improvements::GROUND+1]=3; stats[Improvements::GROUND+2]=128;
	Improvements::run(stats);
	assert(stats[Improvements::GROUND]==6 && stats[Improvements::GROUND+2]==160);
	Word stim[Tactics::COUNT]={0,0,0,40*256};
	Tactics::run(stim); assert(stim[Tactics::RESULT]==Tactics::REJECT);
	stim[Tactics::LEARNED]=1;
	Tactics::run(stim); assert(stim[Tactics::HP]==30*256 && stim[Tactics::DURATION]==296);
}

static void research_ai() {
	Fixture f(1,0,64);
	f.record(0)[2372]=0; f.record(0)[2373]=1;
	f.action(0,0,15)[20]='R';
	auto *bank=f.record(1);
	bank[0]='R'; bank[4]=20;
	// Queue two levels, a higher priority technology and an unavailable
	// upgrade. wait_upgrades is released on start of the final level.
	const uint8_t code[]={3,7,2,7,0,60,8,0,0,90,7,1,0,0,100,71,82,36};
	for (unsigned j=0;j<sizeof(code);++j) bank[20+j]=code[j];
	int state=C::PROGRESS+Research::SLOTS;
	f.v[state+7]=3; f.v[state+61]=1;
	f.step(0);
	assert(f.v[C::OUT]==2 && f.v[C::EVENT]==C::RESEARCH && f.v[C::EVENT+2]==61 && f.v[C::EVENT+8]==7);
	f.v[state+7]|=1<<16;
	f.v[state+61]|=1<<16;
	f.step(24);
	assert(!f.v[C::OUT] && !f.v[C::ORE+1]);
	f.v[state+7]=3; // interrupted
	f.step(48);
	assert(f.v[C::OUT]==1 && f.v[C::EVENT+2]==7);
	f.v[state+7]=3+(1<<8)+(2<<16);
	f.step(72);
	assert(f.v[C::ORE+1]==2000 && !f.v[C::AI_FAILED] && !f.v[C::SKIPPED]);
}

static void cargo() {
	using T = Transport;
	Word ship[]={42,8,4,0,5,4,1,0,-1,T::BOARD};
	T::run(ship);
	assert(ship[T::COMMAND]==T::BLOCKED);
	ship[T::SACS]=1; ship[T::COMMAND]=T::BOARD;
	T::run(ship);
	assert(ship[T::COMMAND]==T::EMBARK && ship[T::USED]==8);
	ship[T::COMMAND]=T::BOARD;
	T::run(ship); assert(ship[T::COMMAND]==T::BLOCKED);
	ship[T::COMMAND]=T::UNLOAD;
	T::run(ship); assert(ship[T::COMMAND]==T::BLOCKED && ship[T::USED]==8);
	ship[T::COMMAND]=T::DESTROY;
	T::run(ship); assert(ship[T::COMMAND]==T::LOST && ship[T::USED]==4);
	assert(!T::accepts(125,7,1,4) && !T::accepts(11,30,4,8) && T::accepts(125,32,1,1));
	Fixture f(1,5,64);
	f.record(0)[2372]=0; f.record(0)[2373]=1;
	f.action(0,0,16)[20]='T'; f.action(0,0,16)[0]=1;
	auto *bank=f.record(1);
	bank[0]='T'; bank[4]=20;
	bank[20]=41; bank[21]=85; bank[22]=86; bank[23]=36;
	f.actor(0,0,1,1); f.actor(1,125,1,0); f.actor(2,0,1,16);
	f.actor(3,11,1,17); f.actor(4,0,1,121);
	int space[]={-1,1,-1,8,-1};
	C ctx(f.v.data());
	for (int i=0;i<5;++i) ctx.units[C::ACTOR*i+C::SPACE]=space[i];
	f.step(0);
	assert(f.v[C::OUT]==3 && f.v[C::EVENT]==C::GARRISON && f.v[C::EVENT+2]==1);
	assert(f.v[C::EVENT+6]==C::BOARD && f.v[C::EVENT+7]==2 && f.v[C::EVENT+8]==3);
	assert(f.v[C::EVENT+12]==C::UNLOAD && f.v[C::EVENT+13]==3);
}

static void briefing() {
	Fixture f(1);
	auto *r=f.record(0);
	r[15]=13;
	f.action(0,0,4)[4]=22;
	auto *a=f.action(0,1,5); a[16]=3; a[24]=41;
	f.action(0,2,1)[12]=200;
	f.action(0,3,8)[28]=2;
	f.action(0,4,8)[16]=4; // invalid slot
	a=f.action(0,5,8); a[4]=11; a[8]=19; a[12]=150; a[16]=3; a[20]=30; a[27]=8;
	f.action(0,6,2)[8]=17;
	f.action(0,7,9);
	f.action(0,8,1)[12]=50;
	Word *v=f.v.data()+C::FIXED+16;
	Briefing::run(v);
	assert(v[0]==5 && v[1]==430 && v[2]==22);
	auto *line=v+Briefing::HEADER+2*Briefing::STRIDE;
	assert(line[0]==200 && line[1]==8 && line[2]==11 && line[3]==19 && line[4]==3 && line[6]==180);
	assert(line[7]==380 && line[8]==2 && line[10]==17 && line[15]==9);
	r[2368]=8; Briefing::run(v);
	assert(!v[0] && !v[1] && !v[2]);
	assert(Briefing::duration(250,30,9)==220 && Briefing::duration(110,450,7)==450);
}

static void broadcast() {
	Fixture f(1,2);
	f.actor(0,0,0,11); f.actor(1,0,1,22);
	f.action(0,0,32)[27]=5;
	auto *a=f.action(0,1,33); a[4]=23; a[20]=9;
	f.action(0,2,30);
	f.action(0,3,8)[8]=20;
	a=f.action(0,4,7); a[8]=19; a[4]=33; a[12]=250;
	f.action(0,5,31);
	f.action(0,6,32)[27]=4;
	f.step(0);
	assert(f.v[C::OUT]==3 && f.v[C::EVENT]==8 && f.v[C::EVENT+2]==20);
	assert(f.v[C::EVENT+6]==7 && f.v[C::EVENT+9]==6 && f.v[C::EVENT+12]==8 && f.v[C::EVENT+14]==19 && f.v[C::EVENT+15]);
	assert(f.v[C::BOARD_OP]==17 && f.v[C::BOARD_TITLE]==23 && f.v[C::BOARD_GOAL]==9);
	assert(f.v[C::POINTS]==1 && f.v[C::POINTS+1]==-1 && f.v[C::MUTED]);
	f.step(6);
	assert(!f.v[C::MUTED] && f.v[C::POINTS+1]==1 && !f.v[C::OUT] && !f.v[C::SKIPPED]);
}

static void posts_and_strikes() {
	Fixture f(1,6);
	f.actor(0,106,1,0,C::HQ);
	f.actor(1,0,1,255,C::ARMED);
	f.actor(2,176,7,1);
	f.actor(3,108,1,17);
	f.actor(4,1,1,8,C::ARMED);
	f.actor(5,0,1,200,C::BUSY);
	C ctx(f.v.data());
	Director d(ctx);
	d.post(1,0,1,1); d.post(1,0,1,1);
	d.guard(1);
	auto *post=f.v.data()+C::POSTS+C::POST_LIMIT*3;
	assert(post[2]==2 && !post[3] && f.v[C::OUT]==1 && f.v[C::EVENT]==C::GUARD && f.v[C::EVENT+2]==1);
	f.actor(1,0,0,255,C::ARMED);
	f.actor(5,0,1,200,C::ARMED);
	d.guard(1);
	assert(post[2]==6 && f.v[C::OUT]==2 && f.v[C::EVENT+7]==5);
	assert(!d.missile(1,45,180) && d.missile(1,107) && !d.missile(1,107));
	assert(!d.missile(1,45,256) && d.missile(1,45,180) && !d.missile(1,45,180));
	assert(f.v[C::OUT]==4 && f.v[C::EVENT+12]==C::ARM_SILO && f.v[C::EVENT+18]==C::STRIKE);
	assert(f.v[C::EVENT+19]==4 && f.v[C::EVENT+20]==180 && f.v[C::EVENT+21]==3);
}

// A synthetic SMK2 movie. Four constant trees select palette entry zero.
// Change only the palette in frame two, then exercise malformed packets.
static void portrait() {
	using P = Portrait;
	constexpr int length=139, words=(length+3)/4;
	std::vector<Word> data(P::HEADER+words+2*P::FRAME+P::WORK);
	data[0]=length;
	auto *file=data.data()+P::HEADER;
	file[0]=0x324b4d53;
	file[1]=60; file[2]=56; file[3]=2; file[4]=-10000;
	file[13]=1;
	file[26]=file[27]=12;
	auto *src=reinterpret_cast<uint8_t *>(file);
	src[112]=src[113]=1;
	for (int frame=0;frame<2;++frame) {
		auto *pal=src+115+frame*12;
		pal[0]=2; pal[1+frame]=63;
		pal[4]=255; pal[5]=254;
	}
	auto decode=[&]() { return P::decode(data.data(),data.size()); };
	assert(decode() && data[1]==2);
	auto *pixels=reinterpret_cast<uint8_t *>(file+words);
	for (int i=0;i<2*P::PIXELS;++i) for (int c=0;c<3;++c)
		assert(*pixels++==(i/P::PIXELS==c ? 255 : 0));
	assert(!P::decode(data.data(),data.size()-1));
	for (int byte : {0,4,8,12,16,20,52,104,108,112,114,115,117,120,127}) {
		auto saved=src[byte];
		src[byte]=255;
		assert(!decode());
		src[byte]=saved;
	}
	data[0]=length-1;
	assert(!decode());
}

// One synthetic card and one movie frame. Constant trees, a red palette
// entry and stereo deltas of zero. Test big-endian bases and L/R order.
static void cinema() {
	using M = Cinema;
	for (int width : {320,640}) {
		std::vector<Word> v(M::INPUT+7);
		v[0]=1; v[1]=width; v[2]=-1;
		assert(M::decode(v.data(),M::INPUT+1));
		v[0]=28; v[2]=3;
		auto *p=reinterpret_cast<uint8_t *>(v.data()+M::INPUT);
		p[0]=2; p[1]=63; p[4]=255; p[5]=254;
		p[8]=16; p[12]=8;
		// Three format bits and four empty trees, then R=0x1234, L=0xfffe.
		uint64_t bases=7|(uint64_t(0xfeff3412)<<7);
		for (int i=0;i<5;++i) p[16+i]=uint8_t(bases>>(i*8));
		auto decode=[&]() { return M::decode(v.data(),v.size()); };
		assert(decode() && v[3]==2 && v[M::PCM]==0x1234fffe && v[M::PCM+1]==v[M::PCM]);
		auto *rgb=reinterpret_cast<uint8_t *>(v.data()+M::RGB);
		for (int i=0;i<width*308;++i)
			assert(rgb[i*3]==255 && rgb[i*3+1]==0 && rgb[i*3+2]==0);
		assert(!M::decode(v.data(),v.size()-1));
		p[12]=255; assert(!decode()); p[12]=8;
		p[8]=28; assert(!decode()); p[8]=16;
		p[16]=0; assert(!decode()); p[16]=7;
		v[2]=4; assert(!decode()); v[2]=3;
		v[1]=641; assert(!decode()); v[1]=width;
		v[M::HEADER+3]=INT32_MIN; assert(!decode()); v[M::HEADER+3]=0;
		v[5]=M::NODES+1; assert(!decode());
	}
}

int main() {
	cinema();
	portrait();
	briefing();
	broadcast();
	posts_and_strikes();
	research_tables();
	research_ai();
	cargo();
	defense();
	continuation();
	geography();
	timer_and_rescue();
	ai(false,false); ai(true,false); ai(false,true);
	std::puts("Cinematics, portraits, briefings, sound cues, scoreboards, guard replacement, missiles, timing, locations, transfers, outcomes, research, transports, production caps, defense and both AI bank layouts passed.");
}
