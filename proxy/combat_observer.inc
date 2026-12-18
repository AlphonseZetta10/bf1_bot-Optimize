/* Disjoint slots let a render/physics thread publish without waiting for either
   another producer or the native runtime logger. Only the opted-in worker logs. */
enum { CO_HIT,CO_FX,CO_BOMB, CO_GROUPS,CO_LANES=8,CO_QUOTA=32 };
enum { CO_COPY,CO_CALL };
typedef struct {
  Addr rax,rcx,rdx,r8,r9,r10,r11,rsi,rdi,rbp,r12,r13,r14,r15,rbx,rsp;
  BYTE fp[160];
  float xmm[16][4];
} CombatFrame;
typedef void (*CombatCapture)(const CombatFrame *);
typedef struct { unsigned rva,len; const char *expect; CombatCapture capture; unsigned op; } CombatSite;
_Static_assert(offsetof(CombatFrame,rsp)==120 && offsetof(CombatFrame,xmm)==288,"Win64 observer frame");
extern void combat_observe_frame(void);
#include <cpuid.h>
unsigned combat_xmask;
Addr combat_frame_bytes;
static void combat_vector_layout(void) {
  unsigned a,b,c,d,bytes=512;
  combat_xmask=0;
  if (__get_cpuid(1,&a,&b,&c,&d) && (c&bit_OSXSAVE)) {
    __asm__("xgetbv" : "=a"(a), "=d"(d) : "c"(0));
    combat_xmask=a&0xe4; /* YMM upper halves; opmask and ZMM state on AVX-512 machines. */
    for (unsigned i=2;i<=7;i++) if (combat_xmask&(1u<<i)) {
      __cpuid_count(0xd,i,a,b,c,d);
      if (a+b>bytes) bytes=a+b;
    }
  }
  combat_frame_bytes=(0xc0+bytes+63u)&~63u;
}
void combat_dispatch_frame(const CombatFrame *f,CombatCapture capture) {
  DWORD err=GetLastError();
  int crt_err=errno;
  capture(f);
  errno=crt_err;
  SetLastError(err);
}

typedef struct {
  LONG ready;
  unsigned seq,gen;
  uint64_t tick,qpc;
  const char *event,*format;
  uint64_t args[24];
} CombatLine;
typedef struct {
  LONG used[CO_GROUPS][CO_LANES];
  CombatLine line[CO_GROUPS][CO_LANES][CO_QUOTA];
  HANDLE wake;
  LONG armed;
} CombatLog;
static CombatLog *combat_log;
static LONG combat_serial;
static unsigned combat_id(void) { return (unsigned)InterlockedIncrement(&combat_serial); }
/* All strings in these records are static labels. Win64 passes each variadic
   scalar in one eight-byte slot; copy the slots now and format on the writer. */
#define CO_ARGC(_1,_2,_3,_4,_5,_6,_7,_8,_9,_10,_11,_12,_13,_14,_15,_16,_17,_18,_19,_20,_21,_22,_23,_24,N,...) N
#define combat_emit(g,l,e,fmt,...) combat_publish(g,l,e,CO_ARGC(__VA_ARGS__,24,23,22,21,20,19,18,17,16,15,14,13,12,11,10,9,8,7,6,5,4,3,2,1),fmt,__VA_ARGS__)
_Static_assert(sizeof(va_list)==sizeof(void *),"Win64 argument slots");
static void __attribute__((format(gnu_printf,5,6)))
combat_publish(unsigned group,unsigned lane,const char *event,unsigned argc,const char *fmt,...) {
  LONG *count=&combat_log->used[group][lane];
  if (__atomic_load_n(count,__ATOMIC_RELAXED)>=CO_QUOTA) return;
  unsigned n=(unsigned)InterlockedIncrement(count)-1;
  if (n>=CO_QUOTA) return;
  CombatLine *r=&combat_log->line[group][lane][n];
  LARGE_INTEGER qpc;
  QueryPerformanceCounter(&qpc);
  r->qpc=qpc.QuadPart; r->seq=combat_id();
  r->tick=__atomic_load_n((uint64_t *)(p1_mod+MOD_TICK),__ATOMIC_RELAXED);
  r->gen=__atomic_load_n((unsigned *)(p1_mod+MOD_GENERATION),__ATOMIC_RELAXED);
  r->event=event; r->format=fmt;
  va_list ap;
  va_start(ap,fmt); memcpy(r->args,ap,argc*sizeof(*r->args)); va_end(ap);
  __atomic_store_n(&r->ready,1,__ATOMIC_RELEASE);
  SetEvent(combat_log->wake);
}
static void combat_drain(void) {
  static const char *const group_names[]={"hit","fx","bomb"};
  for (unsigned g=0;g<CO_GROUPS;g++) for (unsigned l=0;l<CO_LANES;l++) {
    unsigned count=(unsigned)__atomic_load_n(&combat_log->used[g][l],__ATOMIC_ACQUIRE);
    for (unsigned i=0;i<count && i<CO_QUOTA;i++) {
      CombatLine *r=&combat_log->line[g][l][i];
      if (__atomic_load_n(&r->ready,__ATOMIC_ACQUIRE)!=1) continue;
      char fields[640];
      vsnprintf(fields,sizeof fields,r->format,(va_list)(void *)r->args);
      ((RespawnLog)(p1_mod+0xc57e0))("combat_observation category=%s event=%s seq=%u generation=%u sim_tick=%llu qpc=%llu lane=%u sample=%u %s",
        group_names[g],r->event,r->seq,r->gen,(unsigned long long)r->tick,(unsigned long long)r->qpc,l,i+1,fields);
      __atomic_store_n(&r->ready,2,__ATOMIC_RELEASE);
    }
  }
}
static DWORD WINAPI combat_writer(void *unused) {
  (void)unused;
  while (!__atomic_load_n(&combat_log->armed,__ATOMIC_ACQUIRE)) WaitForSingleObject(combat_log->wake,INFINITE);
  /* mod+C5813 silently discards calls until the upstream reporting sink opens. */
  while (!__atomic_load_n((Addr *)(p1_mod+0xeca368),__ATOMIC_ACQUIRE)) WaitForSingleObject(combat_log->wake,250);
  LARGE_INTEGER hz;
  QueryPerformanceFrequency(&hz);
  ((RespawnLog)(p1_mod+0xc57e0))("combat_capture status=armed pid=%lu qpc_hz=%llu lanes=%u lane_cap=%u category_cap=%u",
    GetCurrentProcessId(),(unsigned long long)hz.QuadPart,CO_LANES,CO_QUOTA,CO_LANES*CO_QUOTA);
  for (;;) { combat_drain(); WaitForSingleObject(combat_log->wake,INFINITE); }
  return 0;
}

#include "combat_observer_hit.inc"
#include "combat_observer_fx.inc"
#include "combat_observer_bomb.inc"

#define CO_ARRAY(a) (sizeof(a)/sizeof(*(a)))
typedef struct { Addr base; const CombatSite *sites; unsigned n; BYTE *relay; } CombatSites;
static bool combat_disp(BYTE *out,Addr next,Addr target) {
  intptr_t d=(intptr_t)(target-next);
  int32_t disp=(int32_t)d;
  if (d!=disp) return false;
  memcpy(out,&disp,4);
  return true;
}
/* The game's CALL pushes its original return address. Linear sites replay
   only the checked, position-independent instructions below. */
static bool combat_relay(BYTE *dst,Addr at,const CombatSite *s) {
  memcpy(dst,"\xff\x15\x02\x00\x00\x00\xeb\x18",8);
  Addr literals[]={(Addr)combat_observe_frame,(Addr)s->capture,s->op==CO_CALL ? 8u : 0u};
  memcpy(dst+8,literals,sizeof literals);
  BYTE *p=dst+32; Addr end=at+s->len,target=end;
  if (s->op==CO_CALL) {
    int32_t disp;
    if (s->len!=5 || (BYTE)s->expect[0]!=0xe8) return false;
    memcpy(&disp,s->expect+1,4); target+=disp;
  } else {
    memcpy(p,s->expect,s->len); p+=s->len;
  }
  *p=0xe9;
  return combat_disp(p+1,(Addr)(p+5),target);
}

static bool combat_engine_ready(Addr mod,Addr game) {
  return spot_ptr(mod+0xeca360)==game && spot_ptr(game+SPOT_TYPEINFO)==game+SPOT_TYPEDATA;
}
static DWORD WINAPI combat_after_unpack(void *module);
static unsigned combat_install(Addr mod,Addr game,bool startup) {
  CombatSites groups[]={
    {mod,hit_mod_sites,CO_ARRAY(hit_mod_sites),NULL},{game,hit_game_sites,CO_ARRAY(hit_game_sites),NULL},
    {mod,fx_mod_sites,CO_ARRAY(fx_mod_sites),NULL},{game,fx_game_sites,CO_ARRAY(fx_game_sites),NULL},
    {game,bomb_game_sites,CO_ARRAY(bomb_game_sites),NULL}
  };
  SYSTEM_INFO si; GetSystemInfo(&si);
  unsigned pages=0,total=0;
  for (unsigned g=0;g<CO_ARRAY(groups);g++) total+=groups[g].n;
  WritablePage writable[2*total];
  for (unsigned g=0;g<CO_ARRAY(groups);g++) {
    CombatSites *set=&groups[g];
    for (unsigned i=0;i<set->n;i++) {
      const CombatSite *s=set->sites+i;
      if (s->len<5 || s->len>24 || !spot_bytes(set->base+s->rva,s->expect,s->len)) {
        /* The DLL can unpack before the EXE. Never install a partial set in that interval. */
        if (startup && set->base==game && spot_host_is_bf1offline() && !combat_engine_ready(mod,game)) {
          HANDLE job=CreateThread(NULL,0,combat_after_unpack,(void *)mod,0,NULL);
          if (job) { CloseHandle(job); plog("combat_observer waiting for game unpack"); return 0; }
        }
        plog("combat_observer EXPECT failed image=%s rva=0x%X; no probes installed",set->base==mod?"mod":"game",s->rva);
        return 0;
      }
    }
  }
  for (unsigned g=0;g<CO_ARRAY(groups);g++) {
    CombatSites *set=&groups[g];
    set->relay=spot_relay(set->base,set->n*64);
    if (!set->relay) goto failed;
    for (unsigned i=0;i<set->n;i++) {
      const CombatSite *s=set->sites+i;
      Addr at=set->base+s->rva,mask=~((Addr)si.dwPageSize-1);
      BYTE *relay=set->relay+64*i;
      BYTE jump[4];
      if (!combat_relay(relay,at,s) || !combat_disp(jump,at+5,(Addr)relay) ||
          !allow_page(writable,&pages,(BYTE *)(at&mask),si.dwPageSize) ||
          !allow_page(writable,&pages,(BYTE *)((at+s->len-1)&mask),si.dwPageSize)) goto failed;
    }
    DWORD old;
    if (!VirtualProtect(set->relay,set->n*64,PAGE_EXECUTE_READ,&old) ||
        !FlushInstructionCache(GetCurrentProcess(),set->relay,set->n*64)) goto failed;
  }
  combat_vector_layout();
  __atomic_store_n(&combat_log,calloc(1,sizeof(*combat_log)),__ATOMIC_RELEASE);
  if (!combat_log || !(combat_log->wake=CreateEventW(NULL,FALSE,FALSE,NULL))) goto failed;
  HANDLE writer=CreateThread(NULL,0,combat_writer,NULL,0,NULL);
  if (!writer) goto failed;
  CloseHandle(writer);
  for (unsigned g=0;g<CO_ARRAY(groups);g++) for (unsigned i=0;i<groups[g].n;i++) {
    const CombatSite *s=groups[g].sites+i;
    BYTE patch[24],*at=(BYTE *)groups[g].base+s->rva;
    memset(patch,0x90,s->len); patch[0]=s->op==CO_CALL?0xe8:0xe9;
    combat_disp(patch+1,(Addr)(at+5),(Addr)(groups[g].relay+64*i));
    memcpy(at,patch,s->len);
    FlushInstructionCache(GetCurrentProcess(),at,s->len);
  }
  restore_pages(writable,pages,si.dwPageSize);
  __atomic_store_n(&combat_log->armed,1,__ATOMIC_RELEASE);
  SetEvent(combat_log->wake);
  plog("combat_observer installed=%u output=runtime_log",total);
  return total;
failed:
  restore_pages(writable,pages,si.dwPageSize);
  for (unsigned g=0;g<CO_ARRAY(groups);g++) if (groups[g].relay) VirtualFree(groups[g].relay,0,MEM_RELEASE);
  if (combat_log) { if (combat_log->wake) CloseHandle(combat_log->wake); free(combat_log); combat_log=NULL; }
  plog("combat_observer setup failed; no probes installed");
  return 0;
}
static DWORD WINAPI combat_after_unpack(void *module) {
  for (unsigned i=0;i<600 && !combat_engine_ready((Addr)module,spot_game);i++) Sleep(250);
  combat_install((Addr)module,spot_game,false); /* One full EXPECT check, including on timeout. */
  return 0;
}
static unsigned configure_combat_observer(const WCHAR *ini,Addr mod,Addr game) {
  if (profile_uint_setting(ini,L"diagnostics",L"observe_combat",0,1)!=1) return 0;
  p1_mod=mod;
  return combat_install(mod,game,true);
}
