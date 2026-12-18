#include "combat_frame.h"

static BYTE locals[0x260],*fp=locals+0xb0,command[24],player[0x1e00],soldier[0x320],hp[0x80];
static BYTE flag[0x310],ally[0x1e00],casualty[0x320],dead_hp[0x80];
static SpotVec from,contact={0,0,26};
static unsigned rays,fired;
static bool wall;
static BYTE trace(const SpotVec *a,const SpotVec *b,SpotVec *hit) {
  ++rays; *hit=*a; (void)b; return wall;
}
static void button(Addr input,unsigned action,BYTE down) {
  assert(input==repair_mod+0xbb27f0 && action==0x5babcc60); fired+=down;
}
static void noop(void) {}
static float read_hp(Addr p) { return *(float *)p; }
static void visit(unsigned kind,unsigned tick) {
  ThrowRow *row=(ThrowRow *)(repair_mod+0x684710);
  AT(uint64_t,repair_mod,MOD_TICK)=tick;
  AT(unsigned,fp-0x50,0x28)=kind;
  memset(frame_gpr,0,sizeof frame_gpr); memset(frame_xmm,0,sizeof frame_xmm);
  frame_gpr[0]=row->phase; frame_gpr[8]=repair_mod; frame_gpr[9]=(Addr)fp;
  frame_entry=repair_mod+0x11ce5d;
  run_game_frame();
}
int main(int argc,char **argv) {
  assert(argc==2); stock_frame(argv[1]);
  Addr game=(Addr)VirtualAlloc(NULL,0x6200000,MEM_RESERVE|MEM_COMMIT,PAGE_EXECUTE_READWRITE);
  assert(game);
  AT(Addr,repair_mod,0xeca360)=game;
  redirect(game+0x61b74e0,(Addr)noop); redirect(game+0x61d3b70,(Addr)button);
  redirect(repair_mod+0x1d10a0,(Addr)hypotf); redirect(repair_mod+0x1ea160,(Addr)atan2f);
  redirect(repair_mod+0x1e5070,(Addr)fmodf);
  redirect(repair_mod+0x1ea990,(Addr)cosf); redirect(repair_mod+0x1eb560,(Addr)sinf);
  redirect(repair_mod+0xb0a20,(Addr)trace); redirect(repair_mod+0xc57e0,(Addr)noop);
  redirect(repair_mod+0x11ce64,(Addr)frame_no); redirect(repair_mod+0x11d6ce,(Addr)frame_yes);
  assert(gameplay_install(repair_mod,1,&grenade_hook,1,"grenades"));
  AT(Addr,repair_mod,0xbb1c00)=(Addr)player; AT(unsigned,player,0x1c34)=1;
  AT(Addr,soldier,0x210)=(Addr)hp; AT(float,hp,0x20)=100;
  ThrowRow *row=(ThrowRow *)(repair_mod+0x684710);
  *row=(ThrowRow){.body=(Addr)soldier,.weapon=7,.clip=1};
  CombatRow *rows=(CombatRow *)(repair_mod+MOD_SOLDIER_ROWS);
  rows[0]=(CombatRow){.team=1,.alive=1};
  rows[1]=(CombatRow){.team=2,.alive=1,.pos=contact};
  rows[2]=(CombatRow){.team=2,.alive=1,.pos={0,0,27}};
  AT(unsigned,repair_mod,MOD_SOLDIER_COUNT)=3;
  AT(SpotVec *,fp,0xe0)=&from; fp[0xf0]=1; AT(SpotVec *,fp,0xf8)=&contact;
  AT(BYTE *,fp,0x100)=command;
  AT(float,fp-0x50,0x18)=32; AT(float,fp-0x50,0x1c)=9.81f;
  grenade_range=40; grenade_min_targets=2;
  assert(grenade_operand(repair_mod+0x11d2dd,&grenade_age[0]) && grenade_age[0]==5);
  assert(grenade_operand(repair_mod+0x11d2d3,&grenade_age[1]) && grenade_age[1]==2.25f);
  visit(0,100); assert(!frame_branch && !row->phase);
  ai_grenades=tactical_smoke=true;
  AT(float,repair_mod,MOD_COMBAT+0xb4)=.3f;
  visit(0,101); assert(!frame_branch && !row->phase); /* stock contact age rejects this cluster */
  grenade_age[1]=.22f;
  visit(0,115); assert(frame_branch && row->phase==1 && rays==8 && row->land.z==26 && !fired);
  visit(0,127); assert(row->phase==2 && fired==1);
  rows[0].pos=(SpotVec){0,4,30.5f}; /* still in blast range on a higher landing */
  visit(0,128); assert(!row->phase && !(BYTE)frame_gpr[0] && fired==1 && row->cooldown>128);
  rows[0].pos=from;
  wall=true;visit(4,250);assert(!row->phase && fired==1);
  wall=false;
  fp[0xf0]=0;
  visit(1,350);assert(!row->phase);
  AT(unsigned,repair_mod,0x7f3898)=1; AT(Addr,repair_mod,0x3145a0)=(Addr)flag;
  flag[0x2fc]=0x12; AT(SpotVec,repair_mod,0x3145a8)=contact;
  AT(unsigned,repair_mod,0x8f0754)=1;
  visit(1,375);assert(row->phase==1 && row->land.z==26);
  row->phase=0;rows[1].alive=rows[2].alive=0;
  visit(5,400);assert(!row->phase); /* being assigned a point is not an advance */
  wall=true;from.z=.5f;visit(5,415);assert(!row->phase);
  wall=false;from.z=1;visit(5,430);assert(row->phase==1 && fabsf(row->land.z-15)<.001f);
  AT(unsigned,repair_mod,0x8f0754)=0;
  row->phase=0;visit(5,445);assert(!row->phase);
  fp[0xf0]=1;AT(float,hp,0x20)=70;
  visit(5,460);assert(row->phase==1 && fabsf(row->land.z-15)<.001f);
  row->phase=0;fp[0xf0]=0;
  rows[1]=(CombatRow){.player=(Addr)ally,.body=(Addr)casualty,.pos={0,0,4},.team=1};
  AT(Addr,casualty,0)=game+SOLDIER_VT;AT(Addr,casualty,0x210)=(Addr)dead_hp;
  AT(Addr,dead_hp,0)=game+SOLDIER_HP_VT;
  Addr owner=(Addr)ally+8;AT(Addr,casualty,0x290)=(Addr)&owner;
  /* The native read wrappers normally go through the game's process/import table. */
  redirect(repair_mod+0x413e0,(Addr)spot_ptr);
  redirect(repair_mod+0x40e50,(Addr)read_hp);
  visit(5,550);assert(row->phase==1 && row->land.z==4);
  row->phase=0; tactical_smoke=false;visit(5,580);assert(!frame_branch && !row->phase);
  puts("PASS stock grenade arc and throw input, friendly veto, AI clusters, contested/under-fire/revive smoke");
}
