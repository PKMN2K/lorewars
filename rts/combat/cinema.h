// SPDX-License-Identifier: MIT
#pragma once
#include "portrait.h"

namespace lw {
// The two supported discs use SMK2, one stereo 16-bit DPCM track, and
// either a 640-wide location card or a half-width 320-wide movie.
// The caller keeps one bounded decoder state per player. Packet 0 builds
// the shared trees. Later calls decode one frame with its audio lead-in.
// Format reference: https://wiki.multimedia.cx/index.php/Smacker
struct Cinema : Portrait {
	enum { HEADER=16, NODES=300000, HEIGHT=308, MAX_PIXELS=640*HEIGHT,
		PLANE=HEADER+NODES, COLORS=PLANE+MAX_PIXELS/4,
		RGB=COLORS+192, PCM=RGB+MAX_PIXELS*3/4, SAMPLES=23520,
		INPUT=PCM+SAMPLES, MAX_PACKET=320*1024 };
	// state[0..4] = packet bytes, width, flags (-1 for trees), stereo
	// sample count, decoder version. state[5..8] = cumulative tree sizes.
	static bool sound(const uint8_t *src,int length,Word *out,Word *scratch,Word &samples) {
		if (length<9) return false;
		uint32_t raw=read(src+4);
		if (raw<4 || raw%4 || raw>SAMPLES*4) return false;
		Bits b{src+8,(length-8)*8};
		if (b.take(3)!=7) return false;
		Tree delta[4];
		for (int t=0;t<4;++t) {
			auto &tree=delta[t];
			tree.nodes=scratch+t*512;
			if (b.take(1)) {
				if (!tree.branch(b,512,0,nullptr)) return false;
				b.take(1);
			} else tree.nodes[tree.used++]=0;
		}
		uint32_t pair[2];
		for (int c=1;c>=0;--c) {
			int high=b.take(8);
			pair[c]=(high<<8)|b.take(8);
		}
		samples=int(raw/4);
		out[0]=Word(pair[0]|(pair[1]<<16));
		for (int i=1;i<samples && b.left>=0;++i) {
			for (int c=0;c<2;++c) {
				int lo=delta[c*2].lookup(b);
				int hi=delta[c*2+1].lookup(b);
				pair[c]=(pair[c]+lo+(hi<<8))&65535;
			}
			out[i]=Word(pair[0]|(pair[1]<<16));
		}
		return b.left>=0;
	}
	static bool decode(Word *v,int64_t words) {
		if (words<INPUT || v[0]<1 || v[0]>MAX_PACKET || words!=INPUT+(v[0]+3)/4 ||
				(v[1]!=320 && v[1]!=640) || v[2]<-1 || v[2]>3) return false;
		const auto *p=reinterpret_cast<const uint8_t *>(v+INPUT);
		int bytes=v[0], width=v[1], flags=v[2], used=0;
		auto *plane=reinterpret_cast<uint8_t *>(v+PLANE);
		auto *colors=reinterpret_cast<uint8_t *>(v+COLORS);
		auto *rgb=reinterpret_cast<uint8_t *>(v+RGB);
		v[3]=0;
		Tree tables[4];
		if (flags==-1) {
			Bits bits{p,bytes*8};
			for (int i=0;i<4;++i) {
				tables[i].nodes=v+HEADER+used;
				if (!tables[i].build(bits,NODES-used,v+RGB)) return false;
				used+=tables[i].used;
				v[5+i]=used;
			}
			for (int i=0;i<width*HEIGHT;++i) plane[i]=0;
			for (int i=0;i<768;++i) colors[i]=0;
			v[4]=1;
			return true;
		}
		if (v[4]!=1) return false;
		for (int i=0;i<4;++i) {
			if (v[5+i]<=used || v[5+i]>NODES) return false;
			tables[i].nodes=v+HEADER+used;
			tables[i].used=v[5+i]-used;
			used=v[5+i];
		}
		if (flags&1) {
			int length=p[0]*4;
			if (!length || length>=bytes || !palette(p,length,rgb,colors)) return false;
			for (int i=0;i<768;++i) colors[i]=rgb[i];
			p+=length;
			bytes-=length;
		}
		if (flags&2) {
			if (bytes<9 || read(p)>=uint32_t(bytes)) return false;
			int length=int(read(p));
			if (!sound(p,length,v+PCM,v+RGB,v[3])) return false;
			p+=length;
			bytes-=length;
		}
		Bits bits{p,bytes*8};
		if (!picture(bits,tables,plane,width,HEIGHT)) return false;
		for (int i=0;i<width*HEIGHT;++i) {
			auto *c=colors+3*plane[i];
			*rgb++=c[0]; *rgb++=c[1]; *rgb++=c[2];
		}
		return true;
	}
};
} // namespace lw
