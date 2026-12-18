/* Exercise the stock accuracy gate and vehicle table copy through their real
   continuations. The census sink formats the native variadic call verbatim. */
#include "proxy.c"
#include <assert.h>

enum { AX,CX,DX,R8,R9,R10,R11,SI,DI,BP,R12,R13,R14,R15,BX };
Addr frame_gpr[15],frame_entry,frame_roster,frame_manager;
float frame_xmm[16];
BYTE frame_branch;
extern void run_game_frame(void),frame_yes(void),frame_no(void);
static BYTE *mod;
static _Alignas(16) BYTE row[0x1a0];
static char line[512];
static unsigned writes;

static void capture(const char *fmt,...) {
  va_list ap;
  va_start(ap,fmt);
  vsnprintf(line,sizeof line,fmt,ap);
  va_end(ap);
  ++writes;
}

static void jump(unsigned rva,Addr target) {
  memcpy(mod+rva,"\xff\x25\0\0\0\0",6);
  memcpy(mod+rva+6,&target,8);
}

static void check_accuracy(unsigned period) {
  BYTE movement[32]={0};
  for (unsigned bot=0;bot<255;bot++) {
    for (unsigned offset=0;offset<period;offset++) {
      uint64_t tick=UINT64_C(0xffffffff)-40+offset;
      *(uint64_t *)(mod+MOD_TICK)=tick;
      frame_entry=(Addr)mod+0xbb3fd;
      frame_gpr[AX]=0x88888889;
      frame_gpr[R8]=frame_gpr[BX]=bot;
      frame_gpr[R13]=(Addr)movement;
      frame_gpr[R9]=1;
      frame_xmm[7]=1.25f; frame_xmm[1]=-1.5f;
      run_game_frame();
      assert(frame_branch==(tick%period==bot%period));
      assert(*(float *)movement==1.25f && *(float *)(movement+4)==-1.5f && movement[0x13]==1);
    }
  }
}

static void census(unsigned slot) {
  *(unsigned *)(mod+0xb80498)=slot;
  frame_gpr[BP]=(Addr)row+0x40;
  frame_gpr[R12]=1;
  frame_gpr[SI]=*(Addr *)row;
  frame_entry=(Addr)mod+0xfeaa4;
  run_game_frame();
  assert(frame_branch && *(unsigned *)(mod+0xb80498)==slot+1);
  assert(!memcmp(mod+0xb85060+slot*0x140,row,0x140));
}

int main(int argc,char **argv) {
  assert(argc==2);
  mod=VirtualAlloc(NULL,0xf00000,MEM_RESERVE|MEM_COMMIT,PAGE_EXECUTE_READWRITE);
  FILE *f=fopen(argv[1],"rb");
  assert(mod && f && fread(mod,1,0x305000,f)==0x305000);
  fclose(f);
  jump(0xbb440,(Addr)frame_yes);
  jump(0xbb4d2,(Addr)frame_no);
  jump(0xc57e0,(Addr)capture);
  jump(0xfec5d,(Addr)frame_yes);
  assert(FlushInstructionCache(GetCurrentProcess(),mod,0x305000));
  *(Addr *)row=0x12345678; *(unsigned *)(row+0x10)=3; *(unsigned *)(row+0x14)=2;
  strcpy((char *)row+0x80,"Gameplay/Vehicles/Fixture");
  float *bounds=(float *)(row+0x140);
  bounds[12]=11; bounds[13]=12; bounds[14]=13;
  bounds[16]=-1; bounds[17]=-2; bounds[18]=-3;
  bounds[20]=1; bounds[21]=2; bounds[22]=3;

  WCHAR temp[MAX_PATH];
  assert(GetModuleFileNameW(NULL,temp,MAX_PATH));
  *wcsrchr(temp,L'\\')=0; /* private fixture directory, alongside this executable */
  assert(GetTempFileNameW(temp,L"bft",0,g_logpath));
  *(Addr *)(mod+0x228260)=(Addr)GetTickCount64;
  configure_tick_clock((Addr)mod);
  tick_latency=(TickLatency){.count=1,.peak_os_ms=1090}; tick_latency_summary();
  *(uint64_t *)(mod+0xecb9e8)=1000; /* startup thread publishes after proxy installation */
  tick_latency=(TickLatency){.count=1,.peak_os_ms=1300}; tick_latency_summary();
  mod[0xc5848]^=1; configure_tick_clock((Addr)mod);
  tick_latency=(TickLatency){.count=1,.peak_os_ms=1400}; tick_latency_summary();
  mod[0xc5848]^=1;
  f=_wfopen(g_logpath,L"rb"); assert(f);
  char summary[512];
  assert(fgets(summary,sizeof summary,f) && !strstr(summary,"peak_end_runtime_ms"));
  assert(fgets(summary,sizeof summary,f) && strstr(summary," peak_end_runtime_ms=300\r\n"));
  assert(fgets(summary,sizeof summary,f) && !strstr(summary,"peak_end_runtime_ms"));
  fclose(f); assert(DeleteFileW(g_logpath)); g_logpath[0]=0;
  assert(GetTempFileNameW(temp,L"bfl",0,g_tweakpath));
  assert(WritePrivateProfileStringW(L"performance",L"sample_bot_motion_logs",L"0",g_tweakpath));
  configure_motion_log_sampling((HMODULE)mod,0xe00000);
  check_accuracy(60);
  census(0); census(0);
  assert(writes==2 && strstr(line,"team=2 seats=3 model=Gameplay/Vehicles/Fixture position=11.000,12.000,13.000 bounds=-1.00,-2.00,-3.00,1.00,2.00,3.00"));
  char original[sizeof line]; strcpy(original,line);
  assert(WritePrivateProfileStringW(L"performance",L"sample_bot_motion_logs",NULL,g_tweakpath));
  mod[0xfec42]^=1; mod[0xbb43b]^=1;
  configure_motion_log_sampling((HMODULE)mod,0xe00000);
  assert(mod[0xfec41]==0xe8 && mod[0xbb41b]==5 && mod[0xbb42f]==5);
  mod[0xfec42]^=1; mod[0xbb43b]^=1;
  configure_motion_log_sampling((HMODULE)mod,0xe00000);
  check_accuracy(120);
  census(0); census(0); census(0);
  assert(writes==3 && !strcmp(line,original));
  census_samples[0].ms-=2000; census(0);
  assert(writes==4);
  bounds[12]=14; census(0);
  assert(writes==5 && strstr(line,"position=14.000,12.000,13.000"));
  ++*(unsigned *)(mod+MOD_GENERATION); census(0);
  assert(writes==6);
  strcpy((char *)row+0x80,"Replacement"); census(0); census(0);
  assert(writes==7 && strstr(line,"model=Replacement"));
  *(unsigned *)(row+0x14)=1; census(0);
  assert(writes==8 && strstr(line,"team=1 seats=3"));
  census(1);
  assert(writes==9);
  assert(DeleteFileW(g_tweakpath));
  puts("PASS stock census count/table/variadic fields, changed rows, heartbeat, generation, opt-out, EXPECT and 255 accuracy phases");
  return 0;
}
