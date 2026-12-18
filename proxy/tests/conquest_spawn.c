/* Run the unpacked bot's point picker and squad request, with a fixture world. */
#include "proxy.c"
#include <assert.h>

#define AT(t,p,n) (*(t *)((Addr)(p)+(n)))
enum { BOT=6, SQUAD=3 };
static Addr game;
static BYTE world[0x80],flag[0x320],player[0x2000],mate[0x2000],soldier;
static BYTE hq[0x300],hq_data[0x200],hq_capture[0x310],capture_data[0x160];
static SpotVec pos={410,20,30};
static unsigned requests,result;
static BYTE floor_ok=1,land_ok=1;

static void bind_at(Addr base,unsigned rva,Addr fn) {
  BYTE *p=(BYTE *)(base+rva);
  memcpy(p,"\xff\x25\0\0\0\0",6);
  memcpy(p+6,&fn,8);
}
#define BIND(rva,fn) bind_at(repair_mod,rva,(Addr)(fn))
static BYTE get_byte(Addr a) { return *(const BYTE *)a; }
static int no_order(void) { return -1; }
static BYTE no(void) { return 0; }
static void ignore(void) {}
static BYTE inside(const SpotVec *point,unsigned team) { (void)point; (void)team; return land_ok; }
static BYTE position(Addr body,SpotVec *out) { assert(body==(Addr)&soldier); *out=pos; return 1; }
static BYTE grounded(Addr who,Addr body,const SpotVec *p) {
  assert(who==(Addr)mate && body==(Addr)&soldier && !memcmp(p,&pos,sizeof(pos)));
  return floor_ok;
}
static unsigned request(Addr component,Addr target) {
  assert(component==(Addr)player+0x1de0 && target==(Addr)mate);
  ++requests;
  return result;
}
static void *heat(void *out) { memset(out,0,12); return out; }
static Addr list[2];
static Addr *entities(Addr type,Addr current_world) {
  assert(current_world==(Addr)world);
  list[0]=type==game+0x3e347d0 ? (Addr)hq+0x90 : (Addr)hq_capture+0x88;
  return list;
}
static Addr next(Addr *iterator) {
  return iterator[3]++ ? 0 : iterator[1];
}
static Addr associated(Addr point) { assert(point==(Addr)hq); return (Addr)hq_capture; }
static BYTE hq_center(Addr point,SpotVec *out) {
  assert(point==(Addr)hq); *out=(SpotVec){40,20,30}; return 1;
}

static void setup(const char *path) {
  repair_mod=(Addr)VirtualAlloc(NULL,0x1000000,MEM_RESERVE|MEM_COMMIT,PAGE_EXECUTE_READWRITE);
  game=(Addr)VirtualAlloc(NULL,0x6000000,MEM_RESERVE|MEM_COMMIT,PAGE_EXECUTE_READWRITE);
  FILE *f=fopen(path,"rb");
  assert(f && game && repair_mod && fread((void *)repair_mod,1,0x305000,f)==0x305000);
  fclose(f);
  AT(Addr,repair_mod,0xeca360)=game;
  AT(Addr,game,SERVER_WORLD)=AT(Addr,repair_mod,0xbadbe8)=AT(Addr,repair_mod,0xbadbf0)=(Addr)world;
  AT(Addr,repair_mod,0x85bdd0)=(Addr)world; /* current defender cache, no owned flag */
  AT(ULONGLONG,repair_mod,0x85bde8)=15;
  AT(unsigned,game,0x3482988)=AT(unsigned,game,0x34aa138)=0x1de0;
  AT(unsigned,player,0x1c34)=AT(unsigned,mate,0x1c34)=2;
  AT(unsigned,player,0x1de0+52)=AT(unsigned,mate,0x1de0+52)=SQUAD;
  AT(Addr,mate,0x1d18)=(Addr)&soldier;
  AT(unsigned,repair_mod,MOD_SOLDIER_COUNT)=1;
  Addr ally=repair_mod+MOD_SOLDIER_ROWS;
  AT(Addr,ally,0)=(Addr)mate; AT(Addr,ally,8)=(Addr)&soldier;
  AT(SpotVec,ally,16)=pos; AT(unsigned,ally,28)=2; AT(BYTE,ally,32)=1;
  AT(unsigned,repair_mod,0x7edff8)=1;
  strcpy((char *)(repair_mod+0xbadc60),"Conquest0");
  strcpy((char *)(repair_mod+0xbadc20),"MP_River");
  AT(unsigned,repair_mod,0x7f3898)=1;
  AT(Addr,repair_mod,0x3145a0)=(Addr)flag;
  AT(SpotVec,repair_mod,0x3145a8)=(SpotVec){100,20,30};
  AT(BYTE,repair_mod,0x3145d4)=1;
  AT(unsigned,flag,0x180)=1; AT(BYTE,flag,0x2fc)=0x12;
  BIND(0x413e0,spot_ptr); BIND(0x40dd0,spot_int); BIND(0x40c50,get_byte);
  BIND(0x21f330,strcmp); BIND(0x21ec00,memset); BIND(0x1d10a0,hypotf);
  BIND(0x9b480,no_order); BIND(0x9c8d0,no); BIND(0xe1550,heat);
  BIND(0xf3220,position); BIND(0xaa840,no); BIND(0x109a00,ignore); BIND(0xcf280,inside);
  BIND(0xd54b0,grounded); BIND(0xc57e0,ignore);
  bind_at(game,0x158d960,(Addr)request);
  assert(FlushInstructionCache(GetCurrentProcess(),NULL,0));
}
static void attempt(unsigned expected_calls,BYTE expected_success) {
  Addr point=1;
  requests=0;
  BYTE success=((BYTE (*)(Addr,unsigned,Addr *))(repair_mod+0x13cd50))((Addr)player,BOT,&point);
  assert(success==expected_success && requests==expected_calls && point==0);
}
static BYTE base_allowed(unsigned team) {
  return ((BYTE (*)(unsigned))(repair_mod+0xd95a0))(team);
}
static void legal_hq(const char *map,unsigned team) {
  /* The actual native picker sees a locked spawn on its non-capturable HQ.
     No squad or flag point is available; an opposing point is not a fallback. */
  strcpy((char *)(repair_mod+0xbadc20),map);
  AT(unsigned,repair_mod,0x7f3898)=AT(unsigned,repair_mod,0x85bddc)=AT(unsigned,repair_mod,MOD_SOLDIER_COUNT)=0;
  AT(unsigned,player,0x1c34)=AT(unsigned,hq,0x188)=AT(unsigned,hq_capture,0x180)=team;
  AT(Addr,hq,0)=game+0x2b56578; AT(Addr,hq,0x30)=(Addr)hq_data;
  AT(BYTE,hq,0x2bc)=AT(BYTE,hq_data,0x17d)=1;
  AT(Addr,hq_capture,0)=game+0x2cc0578; AT(Addr,hq_capture,0x30)=(Addr)capture_data;
  AT(unsigned,hq_capture,0x1b0)=1;
  bind_at(game,0x5beaa70,(Addr)entities); bind_at(game,0xd325b0,(Addr)next);
  BIND(0xd96b0,associated); BIND(0xa0130,hq_center);
  Addr (*pick)(Addr,unsigned)=(void *)(repair_mod+0x128860);
  assert(pick((Addr)player,BOT)==(Addr)hq);
  AT(BYTE,hq,0x2bc)=0; assert(!pick((Addr)player,BOT));
  AT(BYTE,hq,0x2bc)=1; AT(unsigned,hq,0x188)=3-team; assert(!pick((Addr)player,BOT));
}
int main(int argc,char **argv) {
  assert(argc==2);
  setup(argv[1]);
  WCHAR dir[MAX_PATH];
  assert(GetTempPathW(MAX_PATH,dir) && GetTempFileNameW(dir,L"cqa",0,g_tweakpath));
  assert(WritePrivateProfileStringW(L"rules",L"upstream_only",L"1",g_tweakpath));
  assert(!apply_configured_patches((HMODULE)repair_mod,0x1000000) && !conquest_active);
  assert(DeleteFileW(g_tweakpath));
  const char *assault[]={"MP_River","MP_Beachhead","MP_Naval","MP_Offensive","MP_Harbor"};
  for (unsigned i=0;i<5;i++) {
    strcpy((char *)(repair_mod+0xbadc20),assault[i]);
    assert(!base_allowed(2) && base_allowed(1));
  }
  strcpy((char *)(repair_mod+0xbadc20),"MP_Amiens");
  assert(base_allowed(2));
  const char *lost[]={"MP_River","MP_Offensive"}; /* Caporetto, then River Somme */
  for (unsigned fixed=0;fixed<=1;fixed++) {
    if (fixed) assert(gameplay_install(repair_mod,1,conquest_hooks,2,"conquest_spawn"));
    for (unsigned i=0;i<2;i++) {
      strcpy((char *)(repair_mod+0xbadc20),lost[i]);
      attempt(fixed,(BYTE)fixed); /* only the living squadmate, 310 m from the lost flag */
      if (fixed) assert(AT(Addr,repair_mod,0xebfc10+8*BOT)==(Addr)mate);
    }
  }
  result=3; attempt(1,0); result=0;
  floor_ok=0; attempt(0,0); floor_ok=1;
  land_ok=0; attempt(0,0); land_ok=1;
  Addr ally=repair_mod+MOD_SOLDIER_ROWS, enemy=ally+64;
  AT(unsigned,repair_mod,MOD_SOLDIER_COUNT)=2;
  AT(SpotVec,enemy,16)=pos; AT(unsigned,enemy,28)=1; AT(BYTE,enemy,32)=1;
  attempt(0,0); /* enemy at the teammate's position */
  AT(unsigned,repair_mod,MOD_SOLDIER_COUNT)=1;
  AT(BYTE,ally,32)=0; attempt(0,0); AT(BYTE,ally,32)=1;
  AT(unsigned,mate,0x1de0+52)=4; attempt(0,0); AT(unsigned,mate,0x1de0+52)=SQUAD;
  AT(unsigned,repair_mod,0xbadbf8)=1; attempt(0,0); AT(unsigned,repair_mod,0xbadbf8)=0;
  AT(BYTE,flag,0x2fc)=0; attempt(0,0); AT(BYTE,flag,0x2fc)=0x12;
  AT(unsigned,flag,0x180)=0; attempt(1,1);
  AT(unsigned,flag,0x180)=2; attempt(0,0); /* one held flag, no safe owned front */
  AT(unsigned,repair_mod,0x85bddc)=1; AT(Addr,repair_mod,0x85bdf0)=(Addr)flag;
  AT(SpotVec,repair_mod,0x85bff0)=AT(SpotVec,repair_mod,0x3145a8);
  attempt(0,0); /* native 120 m limit applies again with an owned front */
  pos.x=219; AT(SpotVec,ally,16)=pos; attempt(1,1);
  legal_hq("MP_Amiens",2);
  legal_hq("MP_River",1);
  legal_hq("MP_Offensive",1);
  puts("Caporetto and River Somme: zero-flag squad respawn, native refusals and owned-front range passed");
  return 0;
}
