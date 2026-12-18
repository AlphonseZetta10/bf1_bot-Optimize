#include "combat_frame.h"
#include "engine_fixture.h"
#include <xmmintrin.h>

static char captured[1+CO_GROUPS*CO_LANES*CO_QUOTA][896];
static LONG published;
static void observation_sink(const char *fmt,...) {
  if (strncmp(fmt,"combat_",7)) return;
  assert(__atomic_load_n((Addr *)(p1_mod+0xeca368),__ATOMIC_ACQUIRE));
  LONG n=__atomic_load_n(&published,__ATOMIC_RELAXED);
  assert((unsigned)n<CO_ARRAY(captured));
  va_list ap;
  va_start(ap,fmt); vsnprintf(captured[n],sizeof captured[n],fmt,ap); va_end(ap);
  __atomic_store_n(&published,n+1,__ATOMIC_RELEASE);
}
static void await_observations(void) {
  unsigned wanted=1;
  for (unsigned g=0;g<CO_GROUPS;g++) for (unsigned l=0;l<CO_LANES;l++) {
    unsigned n=(unsigned)__atomic_load_n(&combat_log->used[g][l],__ATOMIC_ACQUIRE);
    wanted+=n>CO_QUOTA?CO_QUOTA:n;
  }
  DWORD start=GetTickCount();
  while ((unsigned)__atomic_load_n(&published,__ATOMIC_ACQUIRE)<wanted) {
    assert(GetTickCount()-start<5000); Sleep(1);
  }
}
static bool log_both(const char *event,const char *field) {
  await_observations();
  for (LONG i=0;i<published;i++) if (strstr(captured[i],event)&&strstr(captured[i],field)) return true;
  return false;
}
static bool log_has(const char *text) { return log_both(text,""); }

static void observer_write(Addr site,const void *buf,unsigned n) {
  MEMORY_BASIC_INFORMATION q; DWORD old,discard;
  assert(VirtualQuery((void *)site,&q,sizeof q));
  assert(VirtualProtect((void *)site,n,q.Type==MEM_IMAGE?PAGE_EXECUTE_WRITECOPY:PAGE_EXECUTE_READWRITE,&old));
  memcpy((void *)site,buf,n);
  assert(FlushInstructionCache(GetCurrentProcess(),(void *)site,n));
  assert(VirtualProtect((void *)site,n,old,&discard));
}
static void observer_stub(Addr at,Addr fn) {
  BYTE jump[14]={0xff,0x25}; memcpy(jump+6,&fn,8); observer_write(at,jump,sizeof jump);
}

#include "combat_observer_hit.inc"
#include "combat_observer_fx.inc"
#include "combat_observer_bomb.inc"

/* Deliberately clobber volatile GPR, SIMD and FP state in an observation. */
void combat_test_clobber(const CombatFrame *f) {
  assert(f->r10==0x12345678 && f->rcx==f->rsp);
  assert(f->xmm[2][0]==1 && f->xmm[2][3]==4);
  SetLastError(33); errno=ERANGE;
  _mm_setcsr(_MM_ROUND_DOWN|_MM_MASK_MASK);
  if (combat_xmask&4) __asm__ volatile("vpxor %%ymm2,%%ymm2,%%ymm2" ::: "xmm2");
  __asm__ volatile("xor %%r10d,%%r10d; pxor %%xmm2,%%xmm2; clc" ::: "r10","xmm2","cc");
}
extern int observer_abi(void);
__asm__(".intel_syntax noprefix\n.text\n.global observer_abi\nobserver_abi:\n"
  "sub rsp,40\n stmxcsr [rsp+32]\n mov r10d,0x12345678\n mov rcx,rsp\n"
  "movups xmm2,[rip+co_known]\n test dword ptr [rip+combat_xmask],4\n jz 1f\n"
  "vmovups ymm2,[rip+co_known]\n1: stc\n"
  ".byte 0xff,0x15,2,0,0,0,0xeb,24\n.quad combat_observe_frame,combat_test_clobber,0\n"
  "jnc 2f\n cmp r10d,0x12345678\n jne 2f\n cmp rcx,rsp\n jne 2f\n stmxcsr [rsp+36]\n"
  "mov eax,[rsp+32]\n cmp eax,[rsp+36]\n jne 2f\n movups xmm0,[rip+co_known]\n cmpeqps xmm0,xmm2\n"
  "movmskps eax,xmm0\n cmp eax,15\n jne 2f\n test dword ptr [rip+combat_xmask],4\n jz 3f\n"
  "vextractf128 xmm0,ymm2,1\n movups xmm1,[rip+co_known+16]\n cmpeqps xmm0,xmm1\n"
  "movmskps eax,xmm0\n vzeroupper\n cmp eax,15\n jne 2f\n3: mov eax,1\n jmp 4f\n"
  "2: xor eax,eax\n4: ldmxcsr [rsp+32]\n add rsp,40\n ret\n"
  ".p2align 5\nco_known: .float 1,2,3,4,5,6,7,8\n.att_syntax prefix");

static DWORD WINAPI fill_quotas(void *arg) {
  for (unsigned n=0;n<60;n++) for (unsigned g=0;g<CO_GROUPS;g++)
    for (unsigned l=0;l<CO_LANES;l++) combat_emit(g,l,"fixture_cap","sender=%u",(unsigned)(Addr)arg);
  return 0;
}
static void expect_sites(Addr base,const CombatSite *sites,unsigned count,bool on) {
  for (unsigned i=0;i<count;i++) {
    const CombatSite *s=sites+i;
    if (on) assert(*(BYTE *)(base+s->rva)==(s->op==CO_CALL?0xe8:0xe9));
    else assert(!memcmp((const void *)(base+s->rva),s->expect,s->len));
  }
}
static void all_sites(bool on) {
  expect_sites(p1_mod,hit_mod_sites,CO_ARRAY(hit_mod_sites),on);
  expect_sites(spot_game,hit_game_sites,CO_ARRAY(hit_game_sites),on);
  expect_sites(p1_mod,fx_mod_sites,CO_ARRAY(fx_mod_sites),on);
  expect_sites(spot_game,fx_game_sites,CO_ARRAY(fx_game_sites),on);
  expect_sites(spot_game,bomb_game_sites,CO_ARRAY(bomb_game_sites),on);
}
int main(int argc,char **argv) {
  assert(argc==3); stock_frame(argv[1]); p1_mod=repair_mod;
  spot_game=(Addr)map_engine(argv[2]); AT(Addr,p1_mod,0xeca360)=spot_game;
  observer_stub(p1_mod+0xc57e0,(Addr)observation_sink);
  WCHAR dir[MAX_PATH],ini[MAX_PATH];
  assert(GetTempPathW(MAX_PATH,dir) && GetTempFileNameW(dir,L"cob",0,ini));
  assert(!configure_combat_observer(ini,p1_mod,spot_game) && !combat_log); all_sites(false);
  assert(WritePrivateProfileStringW(L"diagnostics",L"observe_combat",L"0",ini));
  assert(!configure_combat_observer(ini,p1_mod,spot_game) && !combat_log);
  assert(WritePrivateProfileStringW(L"diagnostics",L"observe_combat",L"1",ini));
  Addr site=spot_game+bomb_game_sites[0].rva; BYTE original=*(BYTE *)site,bad=~original;
  wcscpy(g_exepath,L"BF1OFFLINE.exe");
  Addr ti=spot_game+SPOT_TYPEDATA;
  observer_write(spot_game+SPOT_TYPEINFO,&ti,sizeof ti);
  observer_write(site,&bad,1);
  assert(!configure_combat_observer(ini,p1_mod,spot_game) && !combat_log);
  observer_write(site,&original,1); all_sites(false);
  /* A late unpack defers all 35 hooks, independently of gameplay/auto-spot hooks. */
  __atomic_store_n((Addr *)(p1_mod+0xeca360),0,__ATOMIC_RELEASE);
  observer_write(site,&bad,1);
  assert(!configure_combat_observer(ini,p1_mod,spot_game) && !combat_log);
  observer_write(site,&original,1); all_sites(false);
  __atomic_store_n((Addr *)(p1_mod+0xeca360),spot_game,__ATOMIC_RELEASE);
  DWORD start=GetTickCount();
  for (;;) {
    CombatLog *log=__atomic_load_n(&combat_log,__ATOMIC_ACQUIRE);
    if (log && __atomic_load_n(&log->armed,__ATOMIC_ACQUIRE)) break;
    assert(GetTickCount()-start<5000); Sleep(1);
  }
  DeleteFileW(ini); all_sites(true);
  combat_emit(CO_FX,7,"fixture_startup","sampled_while_closed=%u",1u);
  __atomic_store_n((Addr *)(p1_mod+0xeca368),1,__ATOMIC_RELEASE); SetEvent(combat_log->wake);
  assert(log_has("combat_capture status=armed") && strstr(captured[0],"status=armed"));
  assert(log_both("event=fixture_startup","sampled_while_closed=1"));
  errno=EDOM; SetLastError(87);
  assert(observer_abi() && GetLastError()==87 && errno==EDOM);
  test_hit_observer(); test_fx_observer(); test_bomb_observer();
  HANDLE writers[4];
  for (unsigned i=0;i<4;i++) { writers[i]=CreateThread(NULL,0,fill_quotas,(void *)(Addr)i,0,NULL); assert(writers[i]); }
  assert(WaitForMultipleObjects(4,writers,TRUE,10000)==WAIT_OBJECT_0);
  for (unsigned i=0;i<4;i++) CloseHandle(writers[i]);
  await_observations();
  unsigned hits=0,fx=0,bomb=0;
  for (LONG i=0;i<published;i++) {
    hits+=!!strstr(captured[i]," category=hit "); fx+=!!strstr(captured[i]," category=fx "); bomb+=!!strstr(captured[i]," category=bomb ");
  }
  assert(hits==256 && fx==256 && bomb==256);
  puts("PASS opt-in atomic EXPECT, original native combat paths, register/FP/last-error preservation, 256 rows/category");
}
