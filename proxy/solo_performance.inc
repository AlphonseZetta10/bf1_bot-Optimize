/* Alpha solo only. The roster callback is serialized by the simulation.
   Never give an entire job pool (or a rotating callback) a CPU preference. */
static struct {
  ULONG ids[64], count;
  ULONGLONG process_mask;
  GetDefaultSets process_sets, thread_sets;
  SetCpuSets select;
  HANDLE owner;
  DWORD tid;
  CpuSample previous;
  unsigned busy, idle;
} sim;

static void sim_init(void) {
  HMODULE k=GetModuleHandleW(L"kernel32.dll");
  GetCpuSets query=(GetCpuSets)GetProcAddress(k,"GetSystemCpuSetInformation");
  sim.process_sets=(GetDefaultSets)GetProcAddress(k,"GetProcessDefaultCpuSets");
  sim.thread_sets=(GetDefaultSets)GetProcAddress(k,"GetThreadSelectedCpuSets");
  sim.select=(SetCpuSets)GetProcAddress(k,"SetThreadSelectedCpuSets");
  TopoInput in;
  if (!query || !sim.process_sets || !sim.thread_sets || !sim.select || !topo_collect(&in)) {
    plog("solo simulation unavailable: CPU topology or CPU Sets");
    return;
  }
  in.mode=TOPO_SOFT;
  TopoDecision d=topo_decide(&in);
  /* The same topology policy also covers CPUs with uniform performance
     classes but unequal L3 domains. Symmetric domains have no preference. */
  if (!d.applied) {
    plog("solo simulation system scheduling: %s",d.reason);
    return;
  }
  HANDLE process=GetCurrentProcess();
  ULONG bytes=0;
  query(NULL,0,&bytes,process,0);
  BYTE *buf=bytes ? malloc(bytes) : NULL;
  if (!buf || !query((PSYSTEM_CPU_SET_INFORMATION)buf,bytes,&bytes,process,0)) {
    free(buf);
    plog("solo simulation cannot enumerate CPU Sets");
    return;
  }
  unsigned n=cpu_ids(buf,bytes,d.mask,sim.ids);
  free(buf);
  if (n!=d.lps) {
    plog("solo simulation system scheduling: reserved cores");
    return;
  }
  sim.count=n;
  sim.process_mask=in.proc_mask;
  plog("solo simulation ready sets=%u topology=%s trigger=busy",n,d.mode);
}

static void sim_reset(void) {
  if (sim.owner) {
    ULONG ids[64],n=0;
    if (WaitForSingleObject(sim.owner,0)==WAIT_TIMEOUT) {
      /* Do not erase a subsequent user/OS scheduling change. */
      if (!sim.thread_sets(sim.owner,ids,ARRAYSIZE(ids),&n)) {
        plog("solo simulation query failed win32=%lu",GetLastError());
      } else {
        bool ours=n==sim.count;
        for (ULONG i=0;ours && i<n;i++) {
          ULONG j=0;
          while (j<n && ids[j]!=sim.ids[i]) ++j;
          ours=j<n;
        }
        if (ours && !sim.select(sim.owner,NULL,0))
          plog("solo simulation restore failed win32=%lu",GetLastError());
        else plog("solo simulation release tid=%lu restored=%u",sim.tid,ours);
      }
    }
    CloseHandle(sim.owner);
    sim.owner=NULL;
  }
  sim.previous=(CpuSample){0};
  sim.tid=sim.busy=sim.idle=0;
}

static void sim_select(void) {
  HANDLE process=GetCurrentProcess(),thread=GetCurrentThread();
  GROUP_AFFINITY affinity;
  ULONG ids[64],np,nt;
  if (!GetThreadGroupAffinity(thread,&affinity) ||
      !sim.process_sets(process,ids,ARRAYSIZE(ids),&np) ||
      !sim.thread_sets(thread,ids,ARRAYSIZE(ids),&nt)) {
    plog("solo simulation query failed win32=%lu",GetLastError());
    sim.count=0;
    return;
  }
  if (np || nt || affinity.Group || affinity.Mask!=sim.process_mask) {
    plog("solo simulation keeping existing CPU selection");
    sim.count=0;
    return;
  }
  HANDLE owner;
  if (!DuplicateHandle(process,thread,process,&owner,THREAD_QUERY_LIMITED_INFORMATION |
        THREAD_SET_LIMITED_INFORMATION | SYNCHRONIZE,FALSE,0)) {
    plog("solo simulation handle failed win32=%lu",GetLastError());
    sim.count=0;
    return;
  }
  if (!sim.select(owner,sim.ids,sim.count)) {
    plog("solo simulation selection failed win32=%lu",GetLastError());
    CloseHandle(owner);
    sim.count=0;
    return;
  }
  sim.owner=owner;
  plog("solo simulation selected tid=%lu sets=%lu",sim.tid,sim.count);
}

/* Two busy samples to enter, five quiet samples to leave. */
static void sim_load(ULONGLONG elapsed,ULONGLONG cpu) {
  if (!sim.owner) {
    sim.busy=cpu>=elapsed*7000 ? sim.busy+1 : 0;
    if (sim.busy==2) sim_select();
  } else {
    sim.idle=cpu<elapsed*4000 ? sim.idle+1 : 0;
    if (sim.idle==5) sim_reset();
  }
}

/* Use the measured work on this CPU, not a machine-specific bot count.
   A different owner, an empty roster or a map transition resets the sample. */
static void sim_sample(unsigned registered,ULONGLONG now) {
  if (!sim.count) return;
  DWORD tid=GetCurrentThreadId();
  if (!registered || tid!=sim.tid || now-sim.previous.at_ms>2000) sim_reset();
  if (!registered) return;
  FILETIME created,exited,kernel,user;
  if (!GetThreadTimes(GetCurrentThread(),&created,&exited,&kernel,&user)) {
    plog("solo simulation timing failed win32=%lu",GetLastError());
    sim_reset();
    sim.count=0;
    return;
  }
  ULARGE_INTEGER k={.LowPart=kernel.dwLowDateTime,.HighPart=kernel.dwHighDateTime};
  ULARGE_INTEGER u={.LowPart=user.dwLowDateTime,.HighPart=user.dwHighDateTime};
  CpuSample sample={now,k.QuadPart+u.QuadPart},prev=sim.previous;
  sim.tid=tid;
  sim.previous=sample;
  if (!prev.at_ms || sample.cpu_100ns<prev.cpu_100ns) return;
  sim_load(now-prev.at_ms,sample.cpu_100ns-prev.cpu_100ns);
}
