// SPDX-License-Identifier: MIT
#pragma once
#include "combat.h"

namespace lw {
// Format reference: https://wiki.multimedia.cx/index.php/Smacker
// The PC portrait bank uses silent, non-interlaced SMK2 clips at 60 x 56.
// Decode one clip at a time. Input, RGB frames and working storage occupy
// disjoint parts of a caller-owned integer array. No file or heap access.
struct Portrait {
	enum { WIDTH=60, HEIGHT=56, PIXELS=WIDTH*HEIGHT, FRAME=PIXELS*3/4,
		MAX_FRAMES=32, MAX_BYTES=65536, WORK=16384, HEADER=2, REPEAT=65536 };

	struct Bits {
		const uint8_t *data;
		int left, bit=0;
		int take(int n) {
			if (left<n) { left=-1; return 0; }
			int value=0;
			for (int i=0;i<n;++i,++bit) value|=((data[bit/8]>>(bit%8))&1)<<i;
			left-=n;
			return value;
		}
	};

	// Nodes in preorder. A negative entry stores the absolute offset of
	// the right child (negated). The left child immediately follows it.
	struct Tree {
		Word *nodes;
		int used=0;
		int history[3]={0,0,0};
		int escape[3]={0,0,0};
		int lookup(Bits &b) const {
			int i=0;
			// A cinema packet can carry a saved tree from a previous call.
			// Never follow unchecked indices from caller-owned storage.
			for (int depth=0;depth<=32 && i>=0 && i<used;++depth) {
				int v=nodes[i];
				if (v>=0) {
					if (v<=REPEAT+2) return v;
					break;
				}
				if (v<=-used || -v<=i) break;
				i=b.take(1) ? -v : i+1;
			}
			b.left=-1;
			return 0;
		}
		int next(Bits &b) {
			int v=lookup(b);
			if (v>=REPEAT) v=history[v-REPEAT];
			if (v!=history[0]) {
				history[2]=history[1];
				history[1]=history[0];
				history[0]=v;
			}
			return v;
		}
		bool branch(Bits &b,int limit,int depth,Tree *pair) {
			if (depth>32 || used>=limit || b.left<=0) return false;
			int index=used++;
			if (b.take(1)) {
				if (!branch(b,limit,depth+1,pair)) return false;
				nodes[index]=-used;
				return branch(b,limit,depth+1,pair);
			}
			int value;
			if (!pair) value=b.take(8);
			else {
				value=pair[0].lookup(b);
				value|=pair[1].lookup(b)<<8;
				for (int i=0;i<3;++i) if (value==escape[i]) { value=REPEAT+i; break; }
			}
			nodes[index]=value;
			return b.left>=0;
		}
		bool build(Bits &b,int limit,Word *temp) {
			if (!limit) return false;
			if (!b.take(1)) {
				nodes[used++]=0;
				return b.left>=0;
			}
			Tree pair[2]={{temp},{temp+512}};
			for (int k=0;k<2;++k) {
				if (b.take(1)) {
					if (!pair[k].branch(b,512,0,nullptr)) return false;
					b.take(1);
				} else pair[k].nodes[pair[k].used++]=0;
			}
			for (int k=0;k<3;++k) escape[k]=b.take(16);
			if (!branch(b,limit,0,pair)) return false;
			b.take(1);
			return b.left>=0;
		}
	};

	static uint32_t read(const uint8_t *p) {
		return p[0] | uint32_t(p[1])<<8 | uint32_t(p[2])<<16 | uint32_t(p[3])<<24;
	}
	static bool palette(const uint8_t *p,int size,uint8_t *dest,const uint8_t *old) {
		int i=1, color=0;
		while (color<256 && i<size) {
			int op=p[i++];
			if (op&192) {
				bool skip=op&128;
				int count=1+(op&(skip ? 127 : 63));
				if (!skip && i>=size) return false;
				int source=skip ? color : p[i++];
				if (color+count>256 || source+count>256) return false;
				for (int c=0;c<count*3;++c) dest[color*3+c]=old[source*3+c];
				color+=count;
			} else {
				if (i+2>size) return false;
				for (int c=0;c<3;++c) {
					int component=p[i-1+c];
					if (component>63) return false;
					dest[3*color+c]=uint8_t((component<<2)|(component>>4));
				}
				++color;
				i+=2;
			}
		}
		return color==256;
	}

	static bool picture(Bits &bits,Tree *tables,uint8_t *plane,int width=WIDTH,int height=HEIGHT) {
		for (int t=0;t<4;++t) for (int i=0;i<3;++i) tables[t].history[i]=0;
		int tile=0;
		const int blocks=width*height/16;
		while (tile<blocks && bits.left>=0) {
			int token=tables[3].next(bits), code=(token>>2)&63;
			int count=code<59 ? code+1 : 128<<(code-59);
			if (count>blocks-tile) return false;
			for (int j=0;j<count;++j,++tile) {
				auto *at=plane+4*(tile%(width/4))+4*width*(tile/(width/4));
				switch (token&3) {
					case 0: {
						int colors=tables[1].next(bits), mask=tables[0].next(bits);
						for (int y=0;y<4;++y) for (int x=0;x<4;++x) {
							at[y*width+x]=uint8_t(colors>>((mask&1)*8));
							mask>>=1;
						}
						break;
					}
					case 1:
						for (int y=0;y<4;++y) for (int x=2;x>=0;x-=2) {
							int pair=tables[2].next(bits);
							at[y*width+x]=uint8_t(pair);
							at[y*width+x+1]=uint8_t(pair>>8);
						}
						break;
					case 2: break; // Reuse the preceding frame's indices.
					case 3:
						for (int y=0;y<4;++y) for (int x=0;x<4;++x)
							at[y*width+x]=uint8_t(token>>8);
						break;
				}
			}
		}
		return tile==blocks && bits.left>=0;
	}

	// [file length in bytes, decoded frame count, padded file, RGB24, scratch]
	static bool decode(Word *v,int64_t words) {
		if (words<HEADER+26 || v[0]<104 || v[0]>MAX_BYTES) return false;
		int size=v[0], padded=(size+3)/4;
		const auto *src=reinterpret_cast<const uint8_t *>(v+HEADER);
		if (read(src)!=0x324b4d53 || read(src+4)!=WIDTH || read(src+8)!=HEIGHT ||
			read(src+16)!=uint32_t(-10000) || read(src+20)!=0) return false;
		int n=int(read(src+12));
		if (n<1 || n>MAX_FRAMES || words!=HEADER+padded+n*FRAME+WORK) return false;
		auto *pixels=reinterpret_cast<uint8_t *>(v+HEADER+padded);
		Word *scratch=v+HEADER+padded+n*FRAME;
		int start=104+5*n;
		if (start>size || read(src+52)>uint32_t(size-start)) return false;
		int bytes=int(read(src+52));
		Bits bits{src+start,bytes*8};
		Tree table[4];
		int used=1024;
		for (auto &tree:table) {
			tree.nodes=scratch+used;
			if (!tree.build(bits,WORK-2048-used,scratch)) return false;
			used+=tree.used;
		}
		start+=bytes;
		auto *plane=reinterpret_cast<uint8_t *>(scratch+WORK-2048);
		auto *colors=plane+PIXELS, *prior=colors+768;
		for (int i=0;i<PIXELS+1536;++i) plane[i]=0;
		for (int f=0;f<n;++f) {
			int flags=src[104+4*n+f];
			uint32_t total=read(src+104+4*f)&~3u;
			if (flags>1 || !total || total>uint32_t(size-start)) return false;
			int end=start+int(total);
			if (flags&1) {
				int length=4*src[start];
				if (!length || length>end-start || !palette(src+start,length,prior,colors)) return false;
				auto *temp=colors; colors=prior; prior=temp;
				start+=length;
			}
			Bits frame{src+start,(end-start)*8};
			if (!picture(frame,table,plane)) return false;
			for (int i=0;i<PIXELS;++i) for (int c=0;c<3;++c)
				*pixels++=colors[3*plane[i]+c];
			start=end;
		}
		if (start!=size) return false;
		v[1]=n;
		return true;
	}
};
} // namespace lw
