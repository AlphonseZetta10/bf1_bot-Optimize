/* Run with the unpacked engine PE. Execute its original math VM and port
   readers on a Conquest bus; the second input remains the server scale. */
#include "../proxy.c"
#include "engine_fixture.h"
#define AT(t,p,n) (*(t *)((BYTE *)(p)+(n)))
int main(int argc,char **argv) {
  assert(argc==2);
  BYTE *game=map_engine(argv[1]);
  spot_game=(Addr)game;
  BYTE entity[0x70]={0}, math[0x38]={0}, bus[0x78]={0}, parent[0x78]={0};
  BYTE core[0x50]={0}, layout[0x50]={0}, face[0x38]={0}, regs[0xe40]={0};
  struct { unsigned pad,n; struct { void *a,*b; unsigned x,y,f,p; } e[1]; } links=
    {0,1,{{face,math,0x85694abc,0x686d1281,3,0}}};
  AT(void *,entity,0x20)=bus; AT(void *,entity,0x28)=math;
  AT(void *,entity,0x30)=math+0x20; AT(void *,entity,0x38)=entity;
  AT(unsigned,math,0x18)=1;
  AT(Addr,bus,0x68)=(Addr)core|1; AT(void *,bus,8)=parent; AT(Addr,parent,0x68)=(Addr)layout|1;
  AT(char *,core,0x10)="Gameplay/GameModes/Conquest/Conquest";
  AT(char *,layout,0x10)="Gameplay/GameModes/Conquest/Conquest_Layout";
  AT(void *,core,0x18)=links.e; AT(void *,core,0x28)=face;
  int base=1000; float scale=1.5f;
  struct { void *pad,*value; uint64_t zero; uint32_t active; } ints={NULL,&base,0,32},floats={NULL,&scale,0,32};
  void *ireader[]={&ints,NULL}, *freader[]={&floats,NULL};
  struct { uint32_t id,pad; void *reader; } ports[]={{0x0bab517d,0,freader},{0x686d1281,0,ireader}};
  AT(void *,entity,0x48)=ports; AT(void *,entity,0x50)=ports+2;
  uint32_t arg[]={1,0};
  struct { unsigned n,pad; void *v[2]; } calls={0,2,{arg+1,arg+1}};
  AT(void *,math,0x20)=calls.v;
  unsigned program[][4]={{4,0,0x686d1281,0},{66,0,0x50fecabc,0},{5,1,0x0bab517d,0},
                          {36,0,0,1},{66,0,0x7c71b5b0,1}};
  /* The PE fixture has no process startup: populate just floati/intf using
     the actual registration targets from 0x5B91A13 / 0x5B91A93. */
  struct { uint32_t id,pad; void *fn; } conversions[]={
    {0x50fecabc,0,game+0xad2d20},{0x7c71b5b0,0,game+0xad71b0}};
  DWORD old;
  void **registry=(void **)(game+0x37eaaf0);
  assert(VirtualProtect(registry,16,PAGE_WRITECOPY,&old));
  registry[0]=conversions; registry[1]=conversions+2;
  BYTE (*step)(void *,void *,void *)=(void *)(game+0xad1670);
  #define SCORE(expected) do { for(unsigned j=0;j<5;j++) assert(step(entity+0x30,program[j],regs)); \
                               assert(AT(int,regs,0xd00)==(expected)); } while(0)
  SCORE(1500);
  assert(install_conquest_score((Addr)game));
  conquest_target=1754; SCORE(2631);
  AT(char *,layout,0x10)="Gameplay/GameModes/Conquest/ConquestSmall_Layout";
  conquest_target=100000; SCORE(150000);
  conquest_target=1; scale=1; SCORE(1);
  AT(char *,layout,0x10)="Gameplay/GameModes/Domination/Domination_Layout"; SCORE(1000);
  AT(char *,layout,0x10)="Gameplay/GameModes/Conquest/Conquest_Layout";
  links.e[0].x=0; SCORE(1000);
  links.e[0].x=0x85694abc; ints.active=0; assert(!step(entity+0x30,program[0],regs));
  assert(!install_conquest_score((Addr)game)); /* no duplicate/foreign slot replacement */
  UnmapViewOfFile(game);
  puts("PASS native Conquest base score, ticket scale, both layouts, Domination and unrelated graph");
}
