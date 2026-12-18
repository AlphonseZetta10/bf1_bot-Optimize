#include "proxy.c"
#include <assert.h>

#define AT(T,p,o) (*(T *)((BYTE *)(p)+(o)))
Addr frame_gpr[15],frame_entry,frame_roster,frame_manager;
float frame_xmm[16];
BYTE frame_branch;
extern void run_game_frame(void),frame_yes(void),frame_no(void);

static void redirect(Addr at,Addr dest) {
  memcpy((void *)at,"\xff\x25\0\0\0\0",6);
  memcpy((void *)(at+6),&dest,sizeof dest);
}
static void stock_frame(const char *image) {
  repair_mod=(Addr)VirtualAlloc(NULL,0x1000000,MEM_RESERVE|MEM_COMMIT,PAGE_EXECUTE_READWRITE);
  FILE *f=fopen(image,"rb");
  assert(repair_mod && f && fread((void *)repair_mod,1,0x304600,f)==0x304600);
  fclose(f);
}
