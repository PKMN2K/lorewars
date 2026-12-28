// SPDX-License-Identifier: MIT
// LoreWars 64. Native, single-scenario RealityDevKit player.
// All coordinates in the simulation use CHK pixels (32 per map tile).
#include <rdk.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { W = 320, H = 240, RATE = 24, MAX_ACTORS = 768, CAP = 2*1024*1024 };
enum { BUILDING = 1, AIR = 2, WORKER = 4, DEPOT = 8, REGEN = 16, INVULNERABLE = 32, ROTATES = 64 };
enum { IDLE, MOVE, ATTACK, HARVEST, RETURN };
enum { START = 214, REVEALER = 101 };
#define ROM_DATA 0x10101000u

// Big-endian wire layout shared with backend/homebrew.py.
typedef struct {
    char magic[4];
    uint32_t size;
    uint16_t w, h, count, tiles;
    uint8_t player, era, race, transport_team;
    uint32_t grid, art, sprites;
    char title[32];
    uint16_t sx, sy, lx, ly, ex, ey, ship, passenger;
} Header;
typedef struct {
    uint16_t damage, min, range;
    uint8_t delay, hits;
} Gun;
typedef struct {
    char name[24];
    uint32_t frame;
    uint16_t hp, shields, cost, gas, time;
    uint8_t w, h, flags, armor, sight, speed;
    Gun ground, air;
    uint8_t supply, capacity, turret, acquire;
} Type;
typedef struct {
    uint16_t x, y;
    uint8_t type, owner;
    uint16_t stock;
    uint8_t health, shields, race, pad;
} Placement;
_Static_assert(sizeof(Header)==80 && sizeof(Type)==64 && sizeof(Placement)==12, "Data layout");

typedef struct {
    int x, y, gx, gy, hp, shields, target, mine, cooldown, flash, progress;
    int team, kind, order, cargo, stock, product, angle;
    bool flip;
    const Type *type;
} Actor;

static uint8_t data[CAP] __attribute__((aligned(16)));
static const Header *map = (const Header *)data;
static const uint16_t *palette;
static const Type *types;
static const uint16_t *grid;
static uint8_t fog[256*256];
static Actor actors[MAX_ACTORS];
static int count, player, chosen = -1, tick, credits = 50;
static int camera_x, camera_y, cursor_x, cursor_y, home_x, home_y;
static int transport = -1, phase, landing_tick;
static bool paused;
static uint16_t *fb;
static const uint16_t colors[] = {
    0xf94b, 0x121f, 0x27e9, 0xb2bf, 0xfc89, 0xff51, 0x9ce7, 0xf7bd,
    0x7687, 0xf3f1, 0x3c69, 0xa52b
};
static int clamp(int v, int low, int high) { return v < low ? low : v > high ? high : v; }
static int sq(int v) { return v*v; }
static int dist(const Actor *a, const Actor *b) { return sq(a->x-b->x) + sq(a->y-b->y); }
static bool live(int i) { return i >= 0 && i < count && actors[i].hp > 0; }
static bool ore(int kind) { return kind >= 176 && kind <= 178; }
static int cell(int x, int y) { return (y/32)*map->w + x/32; }
static bool inside(int x, int y) {
    return (unsigned)x < map->w*32u && (unsigned)y < map->h*32u;
}
static bool load_bank(void) {
    data_cache_hit_invalidate(data, sizeof(Header));
    dma_read(data, ROM_DATA, sizeof(Header));
    if (memcmp(map->magic,"LW01",4) || map->size > CAP || map->size < 15184 ||
        (map->size & 15) || !map->w || !map->h || map->w > 256 || map->h > 256 ||
        map->count > 700 || map->player >= 8 || map->tiles > 16384 ||
        map->grid != 15184u + map->count * sizeof(Placement) ||
        map->art != map->grid + 2u*map->w*map->h ||
        map->sprites != map->art + 256u*map->tiles || map->sprites > map->size)
        return false;
    unsigned size = map->size;
    data_cache_hit_invalidate(data, size);
    dma_read(data, ROM_DATA, size);
    palette = (const uint16_t *)(data + sizeof(Header));
    types = (const Type *)(palette+256);
    grid = (const uint16_t *)(data + map->grid);
    for (int i=0; i<228; i++) {
        const Type *t = types+i;
        unsigned bytes = t->w*t->h*((t->flags&ROTATES) ? 9 : 1);
        if (t->frame < map->sprites || t->frame > size || bytes>size-t->frame || t->name[23] ||
            t->turret > 228 || !t->hp || t->sight > 16) return false;
    }
    for (int i=0; i<map->w*map->h; i++) {
        if ((grid[i]&0x3fff) >= map->tiles) return false;
        fog[i] = !!(grid[i]&0x4000);
    }
    return true;
}

static int spawn(int kind, int team, int x, int y) {
    if (count >= MAX_ACTORS || kind >= 228 || team >= 12 || !inside(x,y)) return -1;
    const Type *t = &types[kind];
    actors[count] = (Actor){.kind=kind, .type=t, .team=team, .x=x, .y=y, .hp=t->hp,
                             .shields=t->shields, .mine=-1, .target=-1, .angle=2, .flip=true};
    return count++;
}
static void focus(int x, int y) {
    camera_x = clamp(x/2-W/2, 0, map->w*16-W);
    camera_y = clamp(y/2-H/2, 0, map->h*16-H);
    cursor_x = x/2-camera_x;
    cursor_y = y/2-camera_y;
}
static void order(Actor *a, int action, int x, int y, int target) {
    a->order = action;
    a->gx = x;
    a->gy = y;
    a->target = target;
    if (action == HARVEST) a->mine = target;
}
static bool setup(void) {
    const Placement *p = (const Placement *)(types+228);
    int starts[12] = {0};
    bool army[12] = {false};
    player = map->player;
    home_x = map->w*16;
    home_y = map->h*16;
    for (int i=0; i<map->count; i++) {
        Placement s = p[i];
        if (s.owner >= 12 || s.race > 2 || !inside(s.x,s.y)) return false;
        if (s.type == START) {
            starts[s.owner] = i+1;
            continue;
        }
        int id = spawn(s.type, s.owner, s.x, s.y);
        if (id < 0) return false;
        Actor *a = actors+id;
        a->stock = s.stock;
        a->hp = clamp(a->hp*s.health/100, 1, a->hp);
        a->shields = a->shields*s.shields/100;
        if (s.type != REVEALER && s.owner < 8 && (s.type<191 || s.type>199)) {
            if (!army[s.owner] && s.owner == player) { home_x=s.x; home_y=s.y; }
            army[s.owner] = true;
        }
    }
    if (starts[player]) {
        Placement s = p[starts[player]-1];
        home_x = s.x;
        home_y = s.y;
    }
    // Open-start maps have no preplaced armies. Keep scripted tutorial starts empty.
    if (map->transport_team == 255) {
        static const int bases[] = {131,106,154}, workers[] = {41,7,64};
        for (int i=0; i<8; i++) {
            if (!starts[i] || army[i]) continue;
            Placement s = p[starts[i]-1];
            spawn(bases[s.race], i, s.x, s.y);
            for (int j=0; j<4; j++)
                spawn(workers[s.race], i, s.x-48+j*32, s.y+64);
        }
    } else {
        if (!inside(map->lx,map->ly) || !inside(map->ex,map->ey) || map->passenger >= 228)
            return false;
        transport = spawn(map->ship, map->transport_team, map->sx, map->sy);
        if (transport < 0) return false;
        order(&actors[transport], MOVE, map->lx, map->ly, -1);
    }
    focus(home_x,home_y);
    cursor_x = W/2;
    cursor_y = H/2;
    return true;
}

static void visibility(void) {
    int n = map->w * map->h;
    for (int i=0; i<n; i++) if (fog[i]) fog[i]=1;
    for (int i=0; i<count; i++) {
        const Actor *a = actors+i;
        if (!a->hp || a->team != player) continue;
        int x=a->x/32, y=a->y/32, r=a->type->sight;
        for (int j=-r; j<=r; j++) {
            if ((unsigned)(y+j) >= map->h) continue;
            for (int k=-r; k<=r; k++)
                if ((unsigned)(x+k)<map->w && k*k+j*j<=r*r)
                    fog[(y+j)*map->w+x+k]=2;
        }
    }
}
static bool visible(int i) {
    const Actor *a=actors+i;
    if (!a->hp || a->kind==REVEALER) return false;
    return a->team==player || i==transport || fog[cell(a->x,a->y)] >= (a->team==11 ? 1 : 2);
}
static bool enemy(int i, int j) {
    const Actor *a=actors+i, *b=actors+j;
    return a->team<8 && b->team<8 && a->team!=b->team && j!=transport &&
           live(j) && b->kind!=REVEALER && !(b->type->flags & INVULNERABLE);
}
static const Gun *gun(const Actor *a, const Actor *b) {
    return (b->type->flags & AIR) ? &a->type->air : &a->type->ground;
}
static void face(Actor *a, int dx, int dy) {
    if (!(a->type->flags & ROTATES) || (!dx && !dy)) return;
    int x=abs(dx), y=abs(dy);
    int heading=x*5<y ? 0 : x*3<y*2 ? 1 : y*5<x ? 4 : y*3<x*2 ? 3 : 2;
    a->angle=dy>0 ? 8-heading : heading;
    a->flip=dx<0;
}
static void move(Actor *a, int x, int y) {
    if (!a->type->speed) return;
    int dx=x-a->x, dy=y-a->y, speed=a->type->speed;
    face(a,dx,dy);
    if (abs(dx)>speed && abs(dy)>speed) speed=(speed*181+128)/256;
    int nx=a->x+clamp(dx,-speed,speed), ny=a->y+clamp(dy,-speed,speed);
    if (!inside(nx,ny)) return;
    if ((a->type->flags&AIR) || (grid[cell(nx,ny)]&0x8000)) {
        a->x=nx; a->y=ny;
    } else if (nx!=a->x && (grid[cell(nx,a->y)]&0x8000)) a->x=nx;
    else if (ny!=a->y && (grid[cell(a->x,ny)]&0x8000)) a->y=ny;
    else a->order=IDLE;
}
static void acquire(int i) {
    Actor *a=actors+i;
    int best=sq(clamp(a->type->acquire,1,16)*32);
    for (int j=0; j<count; j++) {
        if (!enemy(i,j)) continue;
        Actor *b=actors+j;
        int d=dist(a,b);
        if (d<=best && gun(a,b)->damage && (a->team!=player || visible(j))) {
            best=d;
            order(a,ATTACK,0,0,j);
        }
    }
}
static void harvest(Actor *a, Actor *b) {
    if (dist(a,b)>sq(a->order==HARVEST ? 40 : 72)) {
        move(a,b->x,b->y);
        return;
    }
    if (a->cooldown) return;
    if (a->order==RETURN) {
        credits+=a->cargo;
        a->cargo=0;
        if (live(a->mine)) order(a,HARVEST,0,0,a->mine);
        else a->order=IDLE;
        return;
    }
    int depot=-1, best=1<<30;
    for (int j=0; j<count; j++) {
        Actor *c=actors+j;
        if (live(j) && c->team==player && (c->type->flags&DEPOT) && dist(a,c)<best) {
            best=dist(a,c); depot=j;
        }
    }
    if (depot<0) { a->order=IDLE; return; }
    a->cargo=clamp(b->stock,0,8);
    b->stock-=a->cargo;
    if (!b->stock) b->hp=0;
    a->cooldown=24;
    order(a,RETURN,0,0,depot);
}
static void update_actor(int i) {
    Actor *a=actors+i;
    const Type *t=a->type;
    if (!a->hp || a->kind==REVEALER) return;
    if (a->flash) a->flash--;
    if (a->cooldown) a->cooldown--;
    if (a->shields<t->shields && !(tick%40)) a->shields++;
    if ((t->flags&REGEN) && a->hp<t->hp && !(tick%64)) a->hp++;
    if (a->progress && --a->progress==0)
        spawn(a->product,a->team,a->x,clamp(a->y+64,0,map->h*32-1));
    if (a->order==IDLE && i!=transport && (t->ground.damage || t->air.damage) && !((tick+i)%12))
        acquire(i);
    if (a->order==IDLE) return;
    if (a->order==MOVE) {
        move(a,a->gx,a->gy);
        if (a->x==a->gx && a->y==a->gy) a->order=IDLE;
        return;
    }
    if (!live(a->target)) { a->order=IDLE; return; }
    Actor *b=actors+a->target;
    if (a->order!=ATTACK) { harvest(a,b); return; }
    const Gun *g=gun(a,b);
    int d=dist(a,b);
    if (!g->damage || !enemy(i,a->target)) { a->order=IDLE; return; }
    if (d>sq(clamp(g->range,28,8192))) { move(a,b->x,b->y); return; }
    if (a->cooldown || d<sq(clamp(g->min,0,8192))) return;
    face(a,b->x-a->x,b->y-a->y);
    a->cooldown=g->delay;
    a->flash=3;
    int damage=clamp(g->damage-b->type->armor,1,65535)*g->hits;
    int absorbed=clamp(damage,0,b->shields);
    b->shields-=absorbed;
    b->hp=clamp(b->hp-damage+absorbed,0,b->hp);
}
static void step(void) {
    tick++;
    for (int i=0; i<count; i++) update_actor(i);
    if (live(transport)) {
        Actor *ship=actors+transport;
        if (!phase && ship->order==IDLE) {
            spawn(map->passenger,player,map->lx,map->ly);
            phase=1;
            landing_tick=tick;
        } else if (phase==1 && tick-landing_tick>=16) {
            order(ship,MOVE,map->ex,map->ey,-1);
            phase=2;
        } else if (phase==2 && ship->order==IDLE) ship->hp=0;
    }
    if (!live(chosen)) chosen=-1;
    if (!(tick%4)) visibility();
}

static int product(int kind) {
    switch (kind) {
        case 106: return 7;
        case 111: return 0;
        case 131: case 132: case 133: return 41;
        case 154: return 64;
        case 160: return 65;
        default: return -1;
    }
}
static void input(void) {
    joypad_poll();
    joypad_buttons_t press=joypad_get_buttons_pressed(JOYPAD_PORT_1);
    joypad_inputs_t in=joypad_get_inputs(JOYPAD_PORT_1);
    if (press.start) paused=!paused;
    if (paused) return;
    int dx=(int)in.btn.d_right-(int)in.btn.d_left;
    int dy=(int)in.btn.d_down-(int)in.btn.d_up;
    cursor_x+=dx*3+in.stick_x/18;
    cursor_y+=dy*3-in.stick_y/18;
    int sx=cursor_x-clamp(cursor_x,8,W-9), sy=cursor_y-clamp(cursor_y,8,H-9);
    camera_x=clamp(camera_x+sx+6*((int)in.btn.c_right-(int)in.btn.c_left),0,map->w*16-W);
    camera_y=clamp(camera_y+sy+6*((int)in.btn.c_down-(int)in.btn.c_up),0,map->h*16-H);
    cursor_x-=sx; cursor_y-=sy;
    if (press.r) {
        for (int i=1; i<=count; i++) {
            int id=(chosen+i)%count;
            if (visible(id) && actors[id].team==player) { chosen=id; break; }
        }
    }
    if (press.l || press.r) {
        if (chosen>=0) focus(actors[chosen].x,actors[chosen].y);
        else focus(home_x,home_y);
    }
    if (press.b) chosen=-1;
    if (press.z && chosen>=0) {
        Actor *a=actors+chosen;
        int k=product(a->kind);
        if (k>=0 && !a->progress && types[k].cost<=credits && !types[k].gas && count<MAX_ACTORS) {
            credits-=types[k].cost;
            a->progress=types[k].time;
            a->product=k;
        } else if (k<0) a->order=IDLE;
    }
    if (!press.a) return;
    int x=(camera_x+cursor_x)*2, y=(camera_y+cursor_y)*2;
    if (!inside(x,y)) return;
    int hit=-1, best=sq(24);
    for (int i=0; i<count; i++) {
        Actor *a=actors+i;
        if (!visible(i)) continue;
        int d=sq(x-a->x)+sq(y-a->y);
        if (d<=best) { best=d; hit=i; }
    }
    if (hit>=0 && actors[hit].team==player) { chosen=hit; return; }
    if (chosen<0) return;
    Actor *a=actors+chosen;
    if (hit>=0 && ore(actors[hit].kind) && (a->type->flags&WORKER))
        order(a,HARVEST,x,y,hit);
    else if (hit>=0 && enemy(chosen,hit)) order(a,ATTACK,x,y,hit);
    else if (a->type->speed) order(a,MOVE,x,y,-1);
}

static uint16_t dim(uint16_t c) { return ((c>>1)&0x7bde)|1; }
static void dot(int x,int y,uint16_t color) {
    if ((unsigned)x<W && (unsigned)y<H) fb[y*W+x]=color;
}
static void outline(int x,int y,int w,int h,uint16_t c) {
    for (int i=0; i<w; i++) { dot(x+i,y,c); dot(x+i,y+h-1,c); }
    for (int j=0; j<h; j++) { dot(x,y+j,c); dot(x+w-1,y+j,c); }
}
static void field(void) {
    for (int y=0; y<H; y++) {
        int py=camera_y+y;
        uint16_t *dst=fb+y*W;
        for (int x=0; x<W;) {
            int px=camera_x+x;
            int n=clamp(16-(px&15),1,W-x);
            if ((unsigned)px>=map->w*16u || (unsigned)py>=map->h*16u) {
                for (int i=0; i<n; i++) *dst++=1;
            } else {
                int at=(py/16)*map->w+px/16;
                const uint8_t *src=data+map->art+256*(grid[at]&0x3fff)+16*(py&15)+(px&15);
                if (fog[at]==2) for (int i=0; i<n; i++) *dst++=palette[src[i]];
                else if (fog[at]) for (int i=0; i<n; i++) *dst++=dim(palette[src[i]]);
                else for (int i=0; i<n; i++) *dst++=1;
            }
            x+=n;
        }
    }
}
static uint16_t tint(uint16_t c,int shade) {
    int v=clamp(19-shade,4,12);
    return ((((c>>11)*v/12)<<11) | (((c>>6&31)*v/12)<<6) | (((c>>1&31)*v/12)<<1) | 1);
}
static void frame(const Type *t,int x,int y,const Actor *a) {
    int left=x-t->w/2, top=y-t->h/2;
    bool rotate=t->flags&ROTATES;
    const uint8_t *src=data+t->frame+(rotate ? a->angle*t->w*t->h : 0);
    for (int j=0; j<t->h; j++)
        for (int k=0; k<t->w; k++) {
            int p=*src++;
            if (p) dot(left+(rotate && a->flip ? t->w-1-k : k),top+j,
                       p>=8 && p<=15 ? tint(colors[a->team],p) : palette[p]);
        }
}
static void draw_actor(int id) {
    Actor *a=actors+id;
    int x=a->x/2-camera_x, y=a->y/2-camera_y;
    if (x < -72 || y < -72 || x>=W+72 || y>=H+72) return;
    int radius=clamp(a->type->w/5,6,25);
    if (a->type->flags&AIR) y-=9;
    int dy=y+((a->type->flags&AIR) ? 16 : 4);
    for (int j=-radius/2; j<=radius/2; j++)
        for (int k=-radius; k<=radius; k++) {
            int d=sq(k)+sq(2*j);
            if (d<=sq(radius) && (unsigned)(x+k)<W && (unsigned)(dy+j)<H) {
                uint16_t *p=fb+(dy+j)*W+x+k;
                *p=id==chosen && d>=sq(radius-2) ? 0x27c9 : dim(*p);
            }
        }
    frame(a->type,x,y,a);
    if (a->type->turret<228 && a->type->turret!=a->kind)
        frame(types+a->type->turret,x,y,a);
    if (a->flash) outline(x-3,y-4,6,6,0xfec9);
    if (chosen==id) {
        for (int k=-10; k<10; k++)
            dot(x+k,dy+radius/2+2,(k+10)*a->type->hp<20*a->hp ? 0x27c9 : 0x8011);
    }
}
static void minimap(void) {
    int left=10, top=H-74;
    for (int y=0; y<64; y++) {
        for (int x=0; x<64; x++) {
            int at=(y*map->h/64)*map->w+x*map->w/64;
            uint16_t c=dim(fb[(top+y)*W+left+x]);
            if (fog[at]) c=dim(palette[data[map->art+256*(grid[at]&0x3fff)+136]]);
            dot(left+x,top+y,c);
        }
    }
    for (int i=0; i<count; i++) if (visible(i)) {
        Actor *a=actors+i;
        int x=left+a->x*2/map->w, y=top+a->y*2/map->h;
        dot(x,y,colors[a->team]); dot(x+1,y,colors[a->team]);
    }
    outline(left-1,top-1,66,66,0x948b);
    outline(left+camera_x*4/map->w,top+camera_y*4/map->h,
            clamp(W*4/map->w,1,64),clamp(H*4/map->h,1,64),0xffff);
}
static void panel(int x,int y,int w,int h) {
    for (int j=y; j<y+h; j++) for (int k=x; k<x+w; k++)
        fb[j*W+k]=dim(dim(fb[j*W+k]))|0x0847;
    outline(x,y,w,h,0xb4c9);
}
static void draw(surface_t *screen) {
    fb=screen->buffer;
    field();
    for (int air=0; air<2; air++)
        for (int i=0; i<count; i++)
            if (visible(i) && !!(actors[i].type->flags&AIR)==air) draw_actor(i);
    minimap();
    char text[64];
    if (chosen>=0) {
        Actor *a=actors+chosen;
        panel(80,199,230,32);
        graphics_draw_text(screen,86,205,a->type->name);
        snprintf(text,sizeof(text),"HP %d/%d   Ore %d",a->hp,a->type->hp,credits);
        graphics_draw_text(screen,86,217,text);
        if (a->progress) {
            int width=224-224*a->progress/types[a->product].time;
            for (int i=0; i<width; i++) dot(83+i,227,0x27c9);
        }
    }
    if (paused) {
        panel(33,64,254,111);
        snprintf(text,sizeof(text),"PAUSED   %.20s",map->title);
        graphics_draw_text(screen,42,75,text);
        graphics_draw_text(screen,42,95,"A  Select / order");
        graphics_draw_text(screen,42,108,"B  Deselect    Z  Stop/train");
        graphics_draw_text(screen,42,121,"R  Cycle       L  Center");
        graphics_draw_text(screen,42,134,"C  Pan         Stick  Cursor");
        graphics_draw_text(screen,42,154,"START  Resume");
    } else {
        for (int j=0; j<=9; j++)
            for (int k=0; k<=j*3/4; k++)
                dot(cursor_x+k,cursor_y+j,k==0 || k==j*3/4 || j==9 ? 0x17c9 : 0x0081);
    }
}
int main(void) {
    display_init(RESOLUTION_320x240, DEPTH_16_BPP, 2, GAMMA_NONE, FILTERS_RESAMPLE);
    joypad_init();
    graphics_set_color(0xffffffff, 0);
    if (!load_bank() || !setup()) {
        surface_t *screen=display_get();
        graphics_fill_screen(screen,0x00010001);
        graphics_draw_text(screen,24,114,"Build a map in LoreWars first.");
        display_show(screen);
        for (;;) wait_ms(500);
    }
    visibility();
    uint32_t last=TICKS_READ(), debt=0;
    while (1) {
        surface_t *screen=display_get();
        input();
        uint32_t now=TICKS_READ();
        if (!paused) debt+=now-last;
        last=now;
        // Bound catch-up after a long VI stall.
        if (debt>TICKS_PER_SECOND/4) debt=TICKS_PER_SECOND/4;
        while (debt>=TICKS_PER_SECOND/RATE) {
            step();
            debt-=TICKS_PER_SECOND/RATE;
        }
        draw(screen);
        display_show(screen);
    }
}
