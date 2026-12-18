/* In-process synthetic player records only. No client or MSK image required. */
#define _CRT_SECURE_NO_WARNINGS
#include <windows.h>
#include <assert.h>
static unsigned reads;
static BOOL WINAPI counted_read(HANDLE h,LPCVOID src,LPVOID dest,SIZE_T n,SIZE_T *got) {
  assert(h==GetCurrentProcess());
  ++reads;
  return ReadProcessMemory(h,src,dest,n,got);
}
#define ReadProcessMemory counted_read
#include "../proxy.c"
#undef ReadProcessMemory

static Addr players[255][1024],slots[255];
static ULONGLONG now=1000;
static void roster_fixture(unsigned n) {
  Addr manager=repair_mod+0x1000;
  Addr *bots=(Addr *)(repair_mod+MSK_SITE(0x74c0840,0x75e3df0));
  *(unsigned *)(repair_mod+MSK_SITE(0x749b910,0x74af338))=n;
  *(Addr *)(repair_mod+MSK_SITE(0x74c1038,0x7a52d98))=77;
  *(Addr *)(t5_host+0x39c62e0)=repair_mod;
  *(Addr *)(repair_mod+0x68)=manager;
  t5_extra_ms=10000;
  t5_global_driver=true;
  for (unsigned i=0;i<=n;i++) {
    Addr p=slots[i]=(Addr)players[i];
    *(unsigned *)(p+0x1d08)=i;
    *(Addr *)(p+0x38)=i ? T5_BOT_BASE+(n-i+1) : 77;
    *(unsigned *)(p+0x1c34)=1+(i&1);
    *(Addr *)(p+0x1d18)=p+0x400;
    if (i) bots[n-i]=p;
  }
  t5_update_world(manager,(Addr)slots,n+1,now+=400);
  assert(t5_human==slots[0]);
  for (unsigned i=0;i<n;i++) {
    assert(t5_samples[i].player==bots[i] && t5_samples[i].body==bots[i]+0x400);
    assert(t5_samples[i].team==1+((n-i)&1));
  }
  LARGE_INTEGER hz,start,end;
  QueryPerformanceFrequency(&hz);
  reads=0;
  QueryPerformanceCounter(&start);
  for (unsigned k=0;k<100;k++) t5_update_world(manager,(Addr)slots,n+1,now+=400);
  QueryPerformanceCounter(&end);
  printf("%s n=%u reads=%.1f us=%.2f\n",alpha_solo ? "alpha" : "test5",n,
         reads/100.,(end.QuadPart-start.QuadPart)*1e4/hz.QuadPart);
  assert(reads<=100*(2*n+10));
  assert(t5_human==slots[0]);
  assert(t5_cost.n==n && t5_local_slot==0);
  reads=0;
  t5_update_world(manager,(Addr)slots,n+1,now+399);
  assert(reads==1); /* world change check only */
  Addr who=bots[0];
  *(Addr *)(who+0x1d18)=0;
  t5_update_world(manager,(Addr)slots,n+1,now+=400);
  assert(t5_samples[0].detached);
  *(Addr *)(who+0x38)=123; /* second human */
  t5_update_world(manager,(Addr)slots,n+1,now+=400);
  assert(!t5_human);
  *(Addr *)(who+0x38)=T5_BOT_BASE+1;
  bots[0]=slots[0];
  t5_update_world(manager,(Addr)slots,n+1,now+=400);
  assert(!t5_human);
  bots[0]=who;
  *(unsigned *)(repair_mod+MSK_SITE(0x749b910,0x74af338))=255;
  t5_update_world(manager,(Addr)slots,n+1,now+=400);
  assert(!t5_human);
  *(unsigned *)(repair_mod+MSK_SITE(0x749b910,0x74af338))=0;
  t5_update_world(manager,(Addr)slots,1,now+=400);
  assert(t5_human==slots[0] && !t5_samples[n-1].player && !t5_samples[0].detached);
}

/* Real Windows CPU Sets on this test thread. Load samples are deterministic.
   Respect any selection already made by the caller or the test runner. */
static void simulation_fixture(void) {
  LARGE_INTEGER hz;
  QueryPerformanceFrequency(&hz);
  t5_measure_gap(1,11);
  t5_measure_gap(1+hz.QuadPart/20,11);
  t5_measure_gap(1+hz.QuadPart/20+hz.QuadPart/10,22);
  assert(t5_cadence.changes==1 && t5_cadence.over50==1 && t5_cadence.peak==hz.QuadPart/10);
  sim_init();
  if (!sim.count) {
    puts("simulation: no eligible CPU sets on test host");
    return;
  }
  ULONG ids[64],n;
  HANDLE thread=GetCurrentThread();
  assert(sim.thread_sets(thread,ids,64,&n));
  if (n) { puts("simulation: preselected test thread"); return; }
  assert(sim.process_sets(GetCurrentProcess(),ids,64,&n));
  if (n) { puts("simulation: preselected test process"); return; }
  sim_sample(0,1000);
  assert(!sim.tid);
  sim_sample(63,1400);
  assert(sim.tid==GetCurrentThreadId());
  sim_load(400,3900000);
  assert(!sim.owner);
  sim_load(400,3000000);
  assert(sim.owner && sim.thread_sets(thread,ids,64,&n) && n==sim.count);
  printf("simulation: busy thread selected %lu CPU sets, process unchanged\n",n);
  assert(sim.process_sets(GetCurrentProcess(),ids,64,&n) && !n);
  for (int i=0;i<4;i++) sim_load(400,800000);
  assert(sim.owner);
  sim_load(400,800000);
  assert(!sim.owner && sim.thread_sets(thread,ids,64,&n) && !n);
  sim_sample(180,5000);
  sim_load(400,3800000);
  sim_load(400,3800000);
  assert(sim.owner);
  sim_sample(127,5400);
  assert(sim.owner);
  sim_sample(0,5800);
  assert(!sim.owner && sim.thread_sets(thread,ids,64,&n) && !n);
  sim_sample(128,6000);
  sim_load(400,3800000);
  sim_load(400,3800000);
  assert(sim.owner && sim.select(thread,sim.ids,1));
  sim_reset();
  assert(sim.thread_sets(thread,ids,64,&n) && n==1 && ids[0]==sim.ids[0]);
  sim_sample(128,7000);
  sim_load(400,3800000);
  sim_load(400,3800000);
  assert(!sim.owner && !sim.count && sim.thread_sets(thread,ids,64,&n) && n==1);
  assert(sim.select(thread,NULL,0));
  puts("simulation: busy at 63, idle, count change, empty roster and manual selection passed");
}

static void final_slots(void) {
  Addr p=(Addr)players[0];
  Addr good[3]={[2]=(Addr)"Test/Group/ItemA"},bad[3]={[2]=(Addr)"Test/Group/ItemB"};
  Addr rows[10][12]={0};
  for (int i=0;i<10;++i) rows[i][1]=(Addr)good;
  Addr start=(Addr)rows,end=start+sizeof rows;
  t5_plan[0].player=p;
  weapon_count=1;
  strcpy(banned_weapons[0],"ItemB");
  strcpy(banned_gadgets[0],"ItemB");
  rows[9][1]=(Addr)bad;
  reads=0;
  assert(t5_confirm(p,0,start,end));
  assert(reads<12 && t5_primary[0]==(Addr)good);
  rows[1][1]=(Addr)bad;
  assert(!t5_confirm(p,0,start,end));
  weapon_count=0;
  gadget_count=1;
  assert(!t5_confirm(p,0,start,end));
  assert(t5_confirm(p,0,start,end-sizeof rows[0]));
  assert(t5_confirm(p,0,start,start+sizeof rows[0]));
  gadget_count=0;
  puts("simulation: final checks cover slot 1 and last gadget independently");
}

static void repeated_lists(void) {
  Addr a[3]={[2]=(Addr)"Test/Group/ItemA"},b[3]={[2]=(Addr)"Test/Group/ItemB"};
  Addr entries[2]={(Addr)a,(Addr)b};
  weapon_count=1;
  strcpy(banned_weapons[0],"ItemA");
  for (unsigned i=0;i<128;i++) {
    Addr p=(Addr)players[i];
    t5_plan[i].player=p;
    T5Pool list={.bot=i,.entries=(Addr)entries,.count=2};
    t5_filter(p,1,0,&list);
    assert(list.count==1 && *(Addr *)list.entries==(Addr)b && entries[0]==(Addr)a);
  }
  T5Pool src={.entries=(Addr)entries,.count=2},list=src;
  entries[0]=(Addr)b;
  t5_filter((Addr)players[0],1,0,&list);
  assert(list.count==2);
  b[2]=(Addr)"Test/Group/ItemA";
  __atomic_add_fetch(&t5_list_epoch,1,__ATOMIC_RELAXED);
  list=src;
  t5_filter((Addr)players[0],1,0,&list);
  assert(!list.count);
  b[2]=(Addr)"Test/Group/ItemB";
  t5_lists[1][0].expires=0;
  list=src;
  t5_filter((Addr)players[0],1,0,&list);
  assert(list.count==2);
  entries[0]=(Addr)a;
  a[2]=(Addr)"Test/Smoke/ItemA";
  gadget_count=1;
  strcpy(banned_gadgets[0],"ItemC");
  t5_plan[0].smoke=true;
  list=src;
  t5_filter((Addr)players[0],1,6,&list);
  assert(list.count==1 && *(Addr *)list.entries==(Addr)a);
  t5_plan[0].smoke=false;
  list=src;
  t5_filter((Addr)players[0],1,6,&list);
  assert(list.count==2); /* Same pointers, different preference. */
  t5_plan[0].smoke=true;
  list=src;
  t5_filter((Addr)players[0],1,6,&list);
  assert(list.count==1);
  list=src;
  t5_filter((Addr)players[0],1,5,&list);
  assert(list.count==2);
  puts("simulation: 128 repeated lists, changed inputs, invalidation and expiration passed");
}

int main(void) {
  repair_mod=(Addr)VirtualAlloc(NULL,0x7b90000,MEM_COMMIT|MEM_RESERVE,PAGE_READWRITE);
  assert(repair_mod);
  t5_host=repair_mod;
  const unsigned sizes[]={63,100,128,180,254};
  for (int layout=0;layout<2;layout++) {
    alpha_solo=layout!=0;
    for (unsigned i=0;i<ARRAYSIZE(sizes);i++) roster_fixture(sizes[i]);
  }
  assert(VirtualFree((void *)repair_mod,0,MEM_RELEASE));
  final_slots();
  repeated_lists();
  simulation_fixture();
  return 0;
}
