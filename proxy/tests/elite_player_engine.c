/* Pass BF1OFFLINE-runtime.pe, or a 5161504 sample followed by --alpha5.
   Map the image as data. Exercise the selection routines against a fixture
   world without loading its entry point, engine, map or networking. */
#include <windows.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>

#define AT(type,p,offset) (*(type *)((BYTE *)(p)+(offset)))
typedef struct { unsigned pad, count; void *items[1]; } List;
static BYTE kit_type[0x30], visual_type[0x30];
static void *kit_info(void *self) { (void)self; return kit_type; }
static void *visual_info(void *self) { (void)self; return visual_type; }

int main(int argc, char **argv) {
  int alpha5=argc==3 && !strcmp(argv[2],"--alpha5");
  assert(argc==2 || alpha5);
  HANDLE file=CreateFileA(argv[1],GENERIC_READ,FILE_SHARE_READ,NULL,OPEN_EXISTING,0,NULL);
  HANDLE map=CreateFileMappingW(file,NULL,PAGE_READONLY|SEC_IMAGE,0,0,NULL);
  BYTE *game=MapViewOfFile(map,FILE_MAP_READ,0,0,0);
  unsigned receiver=alpha5 ? 0xdc4540 : 0xdc1bc0;
  assert(game && !memcmp(game+receiver,"\x48\x8b\xc4",3));
  if (alpha5) {
    assert(!memcmp(game+0xdc459c,"\x80\x7a\x48\x00\x74\x19\x49\x8b\xcf\xe8\xe6\x3e\xf3\xff",14));
    assert(!memcmp(game+0x1582614,"\x83\x7b\x58\x00\x75\xed\xb8\x01\x00\x00\x00",11));
    assert(!memcmp(game+0x18bf8d2,"\x83\x7e\x58\x00\x0f\x85\xa7\x00\x00\x00",10));
  }
  BYTE world[0x38]={0}, level[0x120]={0}, team[0x20]={0}, team_data[0x30]={0};
  BYTE player[0x3000]={0}, msg[0x78]={0}, kit[0x70]={0}, menu[0x20]={0}, part[0x30]={0}, spawn[0x40]={0};
  BYTE connections[0x80]={0}, spawn_data[0x30]={0}; /* Foot spawn: no vehicle binding. */
  void *kit_vt[]={kit_info}, *visual_vt[]={visual_info}, *visual=visual_vt;
  List kits={.count=1,.items={kit}}, parts={.count=1,.items={part}}, options={.count=1,.items={&visual}}, empty={0};
  void *teams[]={NULL,team}, *server_choices[1]={0};
  BYTE *extent=player+AT(unsigned,game,alpha5 ? 0x3494f10 : 0x3497f10);
  DWORD old;
  void **world_slot=(void **)(game+(alpha5 ? 0x39c62e0 : 0x39c92e0));
  assert(VirtualProtect(world_slot,sizeof(*world_slot),PAGE_WRITECOPY,&old));
  *world_slot=world;
  AT(void *,world,0x30)=level+0xf0; AT(void *,level,0x110)=teams;
  AT(void *,team,0x18)=team_data; AT(void *,team_data,0x28)=kits.items;
  AT(void *,kit,0)=kit_vt; AT(WORD,kit_type,0x28)=AT(WORD,game,alpha5 ? 0x3ef6c78 : 0x3ef9b18);
  AT(WORD,visual_type,0x28)=AT(WORD,game,alpha5 ? 0x3e511b8 : 0x3e541b8);
  AT(void *,kit,0x30)=menu; AT(void *,menu,0x10)=parts.items; AT(void *,part,0x20)=options.items;
  AT(unsigned,player,0x1c34)=1;
  AT(void *,spawn,0x28)=connections+8; AT(void *,spawn,0x30)=spawn_data;
  AT(void *,extent,8)=server_choices; AT(void *,extent,0x18)=server_choices+1;
  AT(void *,msg,0x48)=kit; AT(void *,msg,0x50)=AT(void *,msg,0x60)=empty.items;

  void (*receive)(void *,void *)=(void *)(game+receiver);
  void *(*selected)(void *)=(void *)(game+(alpha5 ? 0xcf4e50 : 0xcf14a0));
  BYTE (*accepts_class)(void *,void *,void *)=(void *)(game+(alpha5 ? 0x15825b0 : 0x157f270));
  /* Before/after the player export: same Default card and team, different host policy. */
  AT(unsigned,kit,0x58)=0;
  receive(extent,msg);
  assert(!selected(player) && !accepts_class(NULL,spawn,player));
  assert(server_choices[0]==&visual);
  BYTE previous[0x70]={0};
  AT(void *,player,0x11a8)=previous;
  receive(extent,msg);
  assert(selected(player)==previous);
  AT(void *,player,0x11a8)=NULL;
  AT(BYTE,kit,0x48)=1;
  receive(extent,msg);
  assert(selected(player)==kit && accepts_class(NULL,spawn,player));
  AT(unsigned,kit,0x58)=1; /* A Hero-only card is still ineligible for an ordinary foot spawn. */
  assert(!accepts_class(NULL,spawn,player));

  /* This is the UI decision table in the PE, not a reimplementation of the switch. */
  const unsigned *cases=(const unsigned *)(game+(alpha5 ? 0x1800f94 : 0x1801914));
  assert(cases[5-1]==(alpha5 ? 0x1800f3a : 0x18018ba) && AT(unsigned,game,cases[5-1]+2)==0x8202b1f8);
  assert(cases[10-1]==(alpha5 ? 0x1800f42 : 0x18018c2) && AT(unsigned,game,cases[10-1]+2)==0xb8058851);
  UnmapViewOfFile(game); CloseHandle(map); CloseHandle(file);
  puts("PASS host class selection, faction visual, foot-spawn class and distinct deploy responses");
}
