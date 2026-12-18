#include "combat_frame.h"

static SpotVec solve(unsigned pct,unsigned rounds) {
  BYTE state[0xe0]={0},locals[0x220]={0};
  BYTE *fp=locals+0x100;
  SpotVec target={125,0,12};
  AT(SpotVec,state,0x28)=target;
  AT(unsigned,state,0x64)=rounds;
  AT(float,fp,0x40)=46;
  AT(float,fp,0x44)=9.81f;
  memset(frame_gpr,0,sizeof frame_gpr);
  memset(frame_xmm,0,sizeof frame_xmm);
  frame_xmm[12]=.80f; frame_xmm[13]=1.53f;
  frame_gpr[9]=(Addr)fp; frame_gpr[11]=17; frame_gpr[14]=(Addr)state;
  frame_entry=repair_mod+0x8e7bc; mortar_accuracy=pct;
  run_game_frame();
  assert(frame_branch && AT(float,state,0xc8)>0 && AT(float,state,0xcc)>0);
  assert(!memcmp(&target,state+0x28,sizeof target));
  return AT(SpotVec,state,0xbc);
}

int main(int argc,char **argv) {
  assert(argc==2); stock_frame(argv[1]);
  /* Link the captured module's CRT math to the host; the three aim iterations,
     bracket search and final shot state are the actual upstream instructions. */
  redirect(repair_mod+0x1d10a0,(Addr)hypotf); redirect(repair_mod+0x1ebbd0,(Addr)tanf);
  redirect(repair_mod+0x1ea990,(Addr)cosf); redirect(repair_mod+0x1eb560,(Addr)sinf);
  redirect(repair_mod+0x8e905,(Addr)frame_yes); redirect(repair_mod+0x8eb4d,(Addr)frame_no);
  SpotVec stock=solve(100,0);
  assert(stock.x==125 && stock.z==12);
  assert(gameplay_install(repair_mod,1,&mortar_scatter_hook,1,"dispersion"));
  SpotVec no_shift=solve(100,0);
  assert(!memcmp(&stock,&no_shift,sizeof stock));
  unsigned quadrants=0;
  for (unsigned i=0;i<48;i++) {
    SpotVec a=solve(65,i),same=solve(65,i),wide=solve(0,i);
    assert(!memcmp(&a,&same,sizeof a));
    float r=sqrtf(distance_xz2(a,stock)),r0=sqrtf(distance_xz2(wide,stock));
    assert(r>=8.999f && r<=25.001f && r0>=21.999f && r0<=64.001f);
    quadrants|=1u<<((a.x>stock.x)+2*(a.z>stock.z));
  }
  assert(quadrants==15);
  SpotVec a=solve(99,0);
  assert(distance_xz2(a,stock)>=2.19f*2.19f && distance_xz2(a,stock)<=4.61f*4.61f);
  puts("PASS dispersion survives upstream ballistic solution, all quadrants/stock/near-stock/suppression");
}
