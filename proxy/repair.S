/* RIP-local veneers copied into the proxy's RX page. All sites enter with aligned RSP. */
.intel_syntax noprefix
.text
/* An opt-in site calls this bridge before replaying its exact native instruction.
   Its literal table follows the relay return address: bridge, callback, stack adjustment. */
.global combat_observe_frame
combat_observe_frame:
    pushfq
    push rax
    mov rax,rsp
    and rsp,-64
    sub rsp,[rip+combat_frame_bytes]
    .set co_i,1
    .irp reg,rcx,rdx,r8,r9,r10,r11,rsi,rdi,rbp,r12,r13,r14,r15,rbx
        mov [rsp+0x40+co_i*8],\reg
        .set co_i,co_i+1
    .endr
    mov [rsp+0x28],rax
    mov rdx,[rax+16]
    lea r10,[rax+24]
    add r10,[rdx+18]
    mov [rsp+0xb8],r10
    mov rcx,[rax]
    mov [rsp+0x40],rcx
    fxsave64 [rsp+0xc0]
    mov eax,[rip+combat_xmask]
    test eax,eax
    jz .Lco_saved
    xor edx,edx
    pxor xmm0,xmm0
    .irp off,0,16,32,48
        movaps [rsp+0x2c0+\off],xmm0
    .endr
    xsave64 [rsp+0xc0]
.Lco_saved:
    cld
    mov rdx,[rsp+0x28]
    mov rdx,[rdx+16]
    mov rdx,[rdx+10]
    lea rcx,[rsp+0x40]
    call combat_dispatch_frame
    mov eax,[rip+combat_xmask]
    test eax,eax
    jz .Lco_restore
    xor edx,edx
    xrstor64 [rsp+0xc0]
.Lco_restore:
    fxrstor64 [rsp+0xc0]
    .set co_i,1
    .irp reg,rcx,rdx,r8,r9,r10,r11,rsi,rdi,rbp,r12,r13,r14,r15,rbx
        mov \reg,[rsp+0x40+co_i*8]
        .set co_i,co_i+1
    .endr
    mov rsp,[rsp+0x28]
    pop rax
    popfq
    ret

.macro begin name
.global r2_\name, r2_\name\()_end, r2_\name\()_slots
r2_\name:
.endm
.macro slots name, count
r2_\name\()_slots:
.rept \count
    .quad 0
.endr
r2_\name\()_end:
.endm
/* ClientHorseHealthComponent already displayed the hit. Keep its original
   equal/unordered branch, then check the live SyncedGameSettings before
   submitting a client prediction. RAX is dead on both continuations. */
begin a5_horse_report
    ucomiss xmm7,xmm6
    je 1f
    mov rax,[rip+r2_a5_horse_report_slots]
    mov rax,[rax]
    test rax,rax
    jz 1f
    cmp byte ptr [rax+0x57],0
    je 1f
    jmp [rip+r2_a5_horse_report_slots+8]
1:  jmp [rip+r2_a5_horse_report_slots+16]
slots a5_horse_report,3

.macro save
    push rax
    push rcx
    push rdx
    push r8
    push r9
    push r10
    push r11
    sub rsp, 0x88
    movaps [rsp+0x20],xmm0
    movaps [rsp+0x30],xmm1
    movaps [rsp+0x40],xmm2
    movaps [rsp+0x50],xmm3
    movaps [rsp+0x60],xmm4
    movaps [rsp+0x70],xmm5
.endm
.macro restore keepflags=0
    movaps xmm0,[rsp+0x20]
    movaps xmm1,[rsp+0x30]
    movaps xmm2,[rsp+0x40]
    movaps xmm3,[rsp+0x50]
    movaps xmm4,[rsp+0x60]
    movaps xmm5,[rsp+0x70]
    .if \keepflags
        lea rsp,[rsp+0x88]
    .else
        add rsp,0x88
    .endif
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdx
    pop rcx
    pop rax
.endm

/* Only eligible, living allies reach this stock radius/score comparison.
   ECX is scratch after the stock eligibility test. EAX still holds reserve ammo. */
begin supply_candidate
    /* Discard out-of-range allies before looking up their identity. The stock
       MOVSS loaded a scalar radius into XMM1 and its old ECX is dead here. */
    movd ecx,xmm1
    addss xmm1,xmm1
    comiss xmm1,xmm7
    movd xmm1,ecx
    jb 2f
    save
    sub rsp,0x30
    mov [rsp+0x20],r13d           /* current server roster slot */
    mov rcx,rsi
    mov edx,eax
    mov r8,rdi
    mov r9,rbp
    call [rip+r2_supply_candidate_slots]
    add rsp,0x30
    mov [rsp+0xb0],eax
    restore
    test ecx,ecx
    js 2f
    jz 1f
    addss xmm1,xmm1
    subss xmm0,[rip+.Lsupply_bias]
1:  comiss xmm1,xmm7
    jb 2f
    jmp [rip+r2_supply_candidate_slots+8]
2:  jmp [rip+r2_supply_candidate_slots+16]
.Lsupply_bias: .float 128
slots supply_candidate,3

/* Native fixed_weapon input aggregation uses DIL as the permitted-fire bit.
   Gate only kind 1 with the native airborne target bit, before inputs are merged. */
begin aa_pause
    test dil,dil
    jz 1f
    cmp dword ptr [rbp-0x6c],1
    jne 1f
    cmp byte ptr [rbp-0x7f],0
    je 1f
    push rcx
    mov eax,[rbp-0x68]
    imul eax,eax,7
    mov rcx,[rip+r2_aa_pause_slots+8]
    add eax,[rcx]
    and eax,31
    mov rcx,[rip+r2_aa_pause_slots]
    cmp eax,[rcx]
    pop rcx
    jae 1f
    xor dil,dil
1:  mov rax,[rip+r2_aa_pause_slots+16]
    mov rax,[rax]
    jmp [rip+r2_aa_pause_slots+24]
slots aa_pause,4

/* The normal field-gun, AA and MG matches have already returned. RBP still
   points at the complete model, before the stock balloon substring scan. */
begin bl9_kind
    test rbp,rbp
    jz 2f
    mov rcx,rbp
    call [rip+r2_bl9_kind_slots]
    test al,al
    jz 1f
    mov eax,2
    jmp [rip+r2_bl9_kind_slots+16]
1:  jmp [rip+r2_bl9_kind_slots+8]
2:  xor eax,eax
    jmp [rip+r2_bl9_kind_slots+16]
slots bl9_kind,3

/* GBR_BL9's enabled AimingConstraintEntityData covers 45..85 degrees in
   pitch and +/-95 in yaw. All five callers of this stock solver share this
   block. Its weapon copy already has the live seat's pitch/speed keys. The
   native solver bounds pitch, then the caller checks yaw against XMM6. */
begin bl9_limits
    cmp edi,1
    je 1f
    cmp edi,2
    jne 2f
    lea rcx,[r14+0x80]
    call [rip+r2_bl9_limits_slots]
    test al,al
    jz 2f
    mov dword ptr [rsp+0x11c],0x3f490fdb
    mov dword ptr [rsp+0x120],0x3fbde44e
    movss xmm6,[rip+.Lbl9_yaw_limit]
    jmp [rip+r2_bl9_limits_slots+24]
1:  jmp [rip+r2_bl9_limits_slots+8]
2:  jmp [rip+r2_bl9_limits_slots+16]
.Lbl9_yaw_limit: .long 0x3fd43b67
slots bl9_limits,4

/* Directly after native seat aim publication. The frame has the world-space
   aim vector, solved pitch, fixed gun snapshot and owning bot index. */
begin bl9_input
    mov rcx,r13
    mov edx,[rbp-0x68]
    lea r8,[rbp+0x40]
    movss xmm3,[rbp-0x34]
    call [rip+r2_bl9_input_slots]
    mov byte ptr [rbp-0x7e],1
    jmp [rip+r2_bl9_input_slots+8]
slots bl9_input,2

/* Only the stock soldier/health-vtable branch reaches this site. The input
   selector uses its original aligned local; the stock call and HP reads stay. */
begin soldier_damage
    save
    mov rcx,r12
    lea rdx,[rsp+0x250]  /* entry RSP+0x190 after save's 0xc0 bytes */
    lea r8,[rsp+0xc0]    /* wrapper's own shooter, victim and resolved player/body */
    call [rip+r2_soldier_damage_slots]
    mov [rsp+0xa0],rax   /* restored as the native third argument R8 */
    restore
    mov rax,[rip+r2_soldier_damage_slots+8]
    mov rax,[rax]
    jmp [rip+r2_soldier_damage_slots+16]
slots soldier_damage,3

/* The stock mortar tick has just observed a magazine decrease and logged it.
   RBP points to its weapon snapshot, with the deployed model at RBP+0x340. */
begin mortar_assets
    save
    mov ecx,r13d
    mov rdx,rbx
    mov r8,rbp
    lea r9,[rbp+0x340]
    call [rip+r2_mortar_assets_slots]
    restore
    mov ecx,[rbp+0x24]
    mov rax,[rbp+0x10]
    jmp [rip+r2_mortar_assets_slots+8]
slots mortar_assets,2

/* XMM9 holds target X/Y and XMM11 holds Z. Keep the source target untouched.
   The three stock aim iterations and their obstruction checks consume this copy. */
begin mortar_scatter
    save
    mov ecx,r13d
    mov edx,[rbx+0x64]
    call [rip+r2_mortar_scatter_slots]
    movd xmm0,eax
    addss xmm9,xmm0
    shr rax,32
    movd xmm0,eax
    addss xmm11,xmm0
    restore
    movsd [rbp-0x70],xmm9
    jmp [rip+r2_mortar_scatter_slots+8]
slots mortar_scatter,2

begin grenade_decision
    save
    mov ecx,r15d
    mov rdx,rbp
    call [rip+r2_grenade_decision_slots]
    cmp eax,1
    restore 1
    je 1f
    ja 2f
    movzx ecx,byte ptr [rbp+0x108]
    jmp [rip+r2_grenade_decision_slots+8]
1:  jmp [rip+r2_grenade_decision_slots+16]
2:  jmp [rip+r2_grenade_decision_slots+24]
slots grenade_decision,4

begin wrench_kind
    test rax,rax
    jnz 1f
    lea rcx,[rsp+0xe0]
    call [rip+r2_wrench_kind_slots]
    test al,al
    jz 2f
    mov edi,4
    jmp [rip+r2_wrench_kind_slots+16]
1:  jmp [rip+r2_wrench_kind_slots+8]
2:  jmp [rip+r2_wrench_kind_slots+24]
slots wrench_kind,4

/* Only a designated mechanic bypasses the stock Support slot-5 mortar preselection. */
begin wrench_loadout
    save
    call [rip+r2_wrench_loadout_slots]
    test al,al
    restore 1
    jnz 1f
    mov rax,[rip+r2_wrench_loadout_slots+8]
    mov eax,[rax]
    jmp [rip+r2_wrench_loadout_slots+16]
1:  jmp [rip+r2_wrench_loadout_slots+24]
slots wrench_loadout,4

/* Native ray: only a non-null match of the requested target has a hull contact. */
begin wrench_surface
    jz 1f
    lea rcx,[rbp-0x40]
    mov rdx,r15
    call [rip+r2_wrench_surface_slots]
    jmp [rip+r2_wrench_surface_slots+8]
1:  jmp [rip+r2_wrench_surface_slots+16]
slots wrench_surface,3

begin wrench_pick
    jb 2f
    cmp ebx,4
    jne 1f
    save
    mov ecx,esi
    mov rdx,r13
    call [rip+r2_wrench_pick_slots]
    mov [rsp+0xb8],rax
    restore
    test rax,rax
    jz 2f
    movups xmm1,[rbp-0x60]
    movups [rbp+8],xmm1
    movsd xmm7,[rax]
    movsd xmm8,[rax+12]
    mov r9d,[rax+8]
    mov r10d,[rax+20]
    xor r8d,r8d
    xor r11d,r11d
    mov [rsp+0x50],r8
    xorps xmm9,xmm9
    jmp [rip+r2_wrench_pick_slots+24]
1:  jmp [rip+r2_wrench_pick_slots+8]
2:  jmp [rip+r2_wrench_pick_slots+16]
slots wrench_pick,4

begin wrench_tick
    cmp dword ptr [r14+0x18],4
    jne 1f
    save
    mov ecx,esi
    mov rdx,r14
    mov r8,r13
    call [rip+r2_wrench_tick_slots]
    restore
1:  cmp qword ptr [r14+8],0
    jmp [rip+r2_wrench_tick_slots+8]
slots wrench_tick,2

begin fixed_weight
    push rax
    mov rax,[rip+r2_fixed_weight_slots]
    movss xmm11,[rax]
    pop rax
    jmp [rip+r2_fixed_weight_slots+8]
slots fixed_weight,2

begin fixed_interest
    save
    mov ecx,eax
    mov edx,[rbp-0x7c]
    mov r8d,[rbp-0x74]
    cmp ecx,1
    cmove r8d,[rbp-0x78]
    mov r9d,[rsp+0x134]
    call [rip+r2_fixed_interest_slots]
    mov [rsp+0xb8],rax
    restore
    test al,al
    jz 1f
    jmp [rip+r2_fixed_interest_slots+8]
1:  jmp [rip+r2_fixed_interest_slots+16]
slots fixed_interest,3

begin supply_begin
    save
    mov rcx,r14
    mov edx,esi
    call [rip+r2_supply_begin_slots]
    restore
    call [rip+r2_supply_begin_slots+8]
    jmp [rip+r2_supply_begin_slots+16]
slots supply_begin,3

begin supply_discharge
    mov [r14+0xc8],dil
    cmp dword ptr [r14+0x18],3
    jne 1f
    save
    mov rcx,r14
    mov edx,esi
    mov r8,r13
    lea r9,[rbp-0x58]              /* live gadget magazine and reserve */
    call [rip+r2_supply_discharge_slots]
    restore
1:  jmp [rip+r2_supply_discharge_slots+8]
slots supply_discharge,2

begin promote
    cmp dword ptr [rsp+0x54],2
    jne 1f
    save
    mov ecx,r14d
    lea rdx,[rbp-0x80]
    mov r8,r13
    call [rip+r2_promote_slots]
    mov [rsp+0xb8],rax      /* displaced MOVZX also replaced RAX */
    restore
    cmp al,2
    je 3f
    test al,al
    jnz 2f
1:  mov bl,1
    movzx eax,bl
    jmp [rip+r2_promote_slots+8]
2:  xor bl,bl
    xor eax,eax
    jmp [rip+r2_promote_slots+8]
3:  jmp [rip+r2_promote_slots+16]
slots promote,3

begin wait_crew
    save
    lea rcx,[rbp-0x10]
    mov edx,[rsp+0xc0+0x54]
    call [rip+r2_wait_crew_slots]
    test al,al
    jnz 1f
    restore
    mov rdx,[rip+r2_wait_crew_slots+8]
    mov edx,[rdx]
    jmp [rip+r2_wait_crew_slots+16]
1:  restore
    jmp [rip+r2_wait_crew_slots+24]
slots wait_crew,4

/* A positive native eligibility result is an actual passenger entrance.
   Use the same successful-foot-task cleanup after confirming occupancy. */
begin board_crew
    test esi,esi
    jz 1f
    js 2f
    cmp r14d,2
    jne 2f
    save
    mov ecx,r15d
    lea rdx,[rbp-0x10]
    mov r8,[rbp-0x70]
    mov r9d,esi
    call [rip+r2_board_crew_slots]
    test al,al
    jz 3f
    restore
    xor esi,esi
    jmp [rip+r2_board_crew_slots+24]
3:  restore
2:  jmp [rip+r2_board_crew_slots+16]
1:  jmp [rip+r2_board_crew_slots+8]
slots board_crew,4

begin takeover
    save
    movzx ecx,dil
    mov edx,r14d
    call [rip+r2_takeover_slots]
    restore
    call [rip+r2_takeover_slots+8]
    jmp [rip+r2_takeover_slots+16]
slots takeover,3

begin unstick
    save
    mov rcx,rsi
    mov edx,[rbp-0x74]
    movaps xmm2,xmm15
    movaps xmm3,xmm10
    /* The native driver saves its current CrewSnapshot argument at [rbp-0x50]. */
    sub rsp,0x30
    mov rax,[rbp-0x50]
    mov [rsp+0x20],rax
    call [rip+r2_unstick_slots]
    add rsp,0x30
    movd xmm15,eax
    shr rax,32
    movd xmm10,eax
    restore
    ucomiss xmm15,xmm3
    jp 1f
    jz 2f
1:  jmp [rip+r2_unstick_slots+8]
2:  jmp [rip+r2_unstick_slots+16]
slots unstick,3

/* RBP points to the three probe angles, R14 to the native driver record. */
begin escape_angles
    mov dword ptr [rbp+8],0x3f800000
    test r12b,r12b
    jnz 2f
    push rax
    mov rax,[rip+r2_escape_angles_slots+16]
    cmp [rsp+0x120],rax       /* return to the ordinary driver's escape call */
    jne 1f
    /* The driver at 95788 vetoes forward escape while forward traffic is
       blocking. Search the stock reverse candidates once, then its last
       short reverse probe. A failed probe still follows the stock branches. */
    cmp word ptr [r14+0xd4d],0x0101
    jne 4f
    lea rax,[rbp-0x1c]       /* first full-distance direction, original RSP+34h */
    cmp r13,rax
    jne 5f
    mov bl,1
4:
    mov eax,[r14+0xd64]
    sub eax,3
    jb 1f
    mov dword ptr [rbp+8],0
    test al,2
    jnz 3f
    mov dword ptr [rbp],0x3f0ccccd
    mov dword ptr [rbp+4],0x3f800000
    jmp 1f
3:  mov dword ptr [rbp],0x3f800000
    /* Angle 2 is already 0.55 radians. The native loop tries both signs. */
1:  pop rax
2:  jmp [rip+r2_escape_angles_slots+8]
5:  lea rbx,[rbp-0x17]       /* last short-distance direction, original RSP+39h */
    mov r15b,1               /* current short probe direction: reverse */
    pop rax
    jmp [rip+r2_escape_angles_slots+24]
slots escape_angles,4

/* Both probe call sites already marshal the range, direction and angle for
   d8d50. Supply the world heading as argument 6 only for ordinary drivers. */
begin escape_probe
    test r12b,r12b
    jnz 1f
    mov rax,[rip+r2_escape_probe_slots+24]
    cmp [rsp+0x118],rax
    jne 1f
    movaps xmm0,xmm13
    addss xmm0,[rsp+0x20]
    movss [rsp+0x28],xmm0
    call [rip+r2_escape_probe_slots]
    jmp [rip+r2_escape_probe_slots+8]
1:  call [rip+r2_escape_probe_slots+16]
    jmp [rip+r2_escape_probe_slots+8]
slots escape_probe,4

/* All translational probes have already failed. The turn-only fallback would
   issue full forward throttle even with a confirmed physical wall ahead. */
begin escape_last_turn
    cmp byte ptr [rsi+0xc95],0
    jne 1f
    cmp dword ptr [rsi+0xdf8],1
    jne 1f
    xor eax,eax
    jmp [rip+r2_escape_last_turn_slots+8]
1:  call [rip+r2_escape_last_turn_slots+16]
    jmp [rip+r2_escape_last_turn_slots+8]
slots escape_last_turn,3

begin route_reply
    save
    mov rcx,rsi
    mov edx,r15d
    mov r8,r14
    mov r9d,edi
    call [rip+r2_route_reply_slots]
    restore
    cmp edi,-2
    jne 1f
    jmp [rip+r2_route_reply_slots+8]
1:  jmp [rip+r2_route_reply_slots+16]
slots route_reply,3

/* Reproduce the native fallback from last advance to start tick. Most frames
   take the short path; only an expired clock needs the latest route outcome. */
.macro route_age name,record,limit
begin \name
    mov rdx,[\record+0xd80]
    test rdx,rdx
    jnz 1f
    mov rdx,[\record+0xd78]
1:
.ifc \name,driver_age
    mov rax,r9                 /* this driver's native decision tick */
.else
    mov rax,[rip+r2_\name\()_slots+16]
    mov rax,[rax]
.endif
    sub rax,rdx
    cmp rax,\limit
    jbe 2f
    save
    mov rcx,\record
    lea r8,[rax+rdx]           /* same tick used for the expiration check */
    mov r9d,\limit
    call [rip+r2_\name\()_slots]
    mov [rsp+0xa8],rax       /* saved RDX */
    restore
2:  jmp [rip+r2_\name\()_slots+8]
slots \name,3
.endm
route_age crew_age,rcx,900
route_age driver_age,rsi,1800

begin spawn
    save
    lea rcx,[rbp+0x430]
    lea rdx,[rbp+0x30]
    mov r8d,r9d
    mov r9d,esi
    call [rip+r2_spawn_slots]
    mov esi,eax
    restore
    test esi,esi
    js 1f
    jmp [rip+r2_spawn_slots+8]
1:  jmp [rip+r2_spawn_slots+16]
slots spawn,3

/* Team 2's eligible area. Stock already computed both crowding penalties.
   A confirmed foot landing can be some distance from the area's center. */
begin defender_distance
    cmp dword ptr [r15+0x7edff8],2
    jne 1f
    cmp byte ptr [r15+rbp*8+0x85c311],0
    je 1f
    save
    lea rcx,[r15+rbp*8+0x85c304]
    mov rdx,[rsp+0x220]       /* native third argument: current front */
    movaps xmm2,xmm7           /* eligible center distance */
    call [rip+r2_defender_distance_slots]
    movaps xmm7,xmm0
    restore
    addss xmm1,xmm7
    addss xmm1,xmm0
    comiss xmm10,xmm1
    jbe 2f
    mov rbx,r14
    movaps xmm10,xmm1
    mov [rsp+0x30],rbx
    jmp [rip+r2_defender_distance_slots+16] /* publish the distance just ranked */
1:  addss xmm1,xmm7
    addss xmm1,xmm0
    jmp [rip+r2_defender_distance_slots+8]
2:  jmp [rip+r2_defender_distance_slots+24]
slots defender_distance,4

begin repush
    mov r8,rsi
    mov r9d,[rbp-0x50]
    call [rip+r2_repush_slots]
    jmp [rip+r2_repush_slots+8]
slots repush,2

/* The native recovery loop checks the ground, the segment and the team's
   combat area after choosing a heading. ECX counts directions attempted at
   this physical location. Each eight repeat the same angles. */
begin foot_recovery_radius
    movss xmm14,[r15+0x2290fc]       /* native 1.8 m step */
    cmp byte ptr [rsp+0x60],0        /* confirmed terrain obstruction */
    je 1f
    test ecx,8
    jz 1f
    movss xmm14,[r15+0x229108]        /* 3 m, within the native 3.5 m sweep */
1:  mulss xmm7,[rsp+rax*4+0x68]     /* original heading calculation */
    jmp [rip+r2_foot_recovery_radius_slots+8]
slots foot_recovery_radius,2

/* Give a validated longer step the same movement time per metre. The native
   absolute deadline and early completion on reaching the goal still apply. */
begin foot_recovery_time
    mov dword ptr [rbx+r15+0x3314e4],0x3f99999a   /* 1.2 s */
    comiss xmm14,[r15+0x2290fc]
    jbe 1f
    mov dword ptr [rbx+r15+0x3314e4],0x40000000   /* 2 s for 3 m */
1:  jmp [rip+r2_foot_recovery_time_slots+8]
slots foot_recovery_time,2

/* A cached return point has just failed the stock team-area test, or its
   retry deadline already passed with repeated path failures. The stock code
   now blacklists that point. Let this bot search under the normal budget. */
begin foot_return_retry
    mov rax,[rip+r2_foot_return_retry_slots+8]
    mov rax,[rax]                     /* original simulation tick */
    mov [rbx+0xb0],rax
    jmp [rip+r2_foot_return_retry_slots+16]
slots foot_return_retry,3

/* Optional first pass; the native legality checks and fallback passes 0/1 stay intact. */
begin crate_pass
    save
    mov ecx,r12d
    mov edx,[rsp+0xc0+0x7c]
    call [rip+r2_crate_pass_slots]
    test al,al
    jnz 2f
    restore
    xor r14d,r14d
    jmp 1f
2:  restore
    mov r14d,-1
1:  mov [rsp+0x4c],r14d
    jmp [rip+r2_crate_pass_slots+8]
slots crate_pass,2

begin crate_filter
    cmp r14d,-1
    je 3f
    test r14d,r14d
    jne 1f
    test al,al
    jnz 1f
2:  jmp [rip+r2_crate_filter_slots+16]
3:  save
    lea rcx,[rbp+0x540]
    mov edx,r12d
    mov r8d,[rsp+0xc0+0x7c]
    call [rip+r2_crate_filter_slots]
    test al,al
    jz 4f
    restore
1:  jmp [rip+r2_crate_filter_slots+8]
4:  restore
    jmp 2b
slots crate_filter,3

/* Weapon candidates for AI infantry loadouts. Slot 0/1 are the primary and
   the sidearm; the remaining slots carry grenades, gadgets and melee. A veto
   branches to the same next-candidate path as a stock veto. The C side decides
   per slot, so the stock branch layout is preserved when no rule applies. */
/* Test 5 offline bot builder. Data stays in the current build frame.
   The native forced-kit path reaches the map selector without visiting here. */
/* Only the Test 5 deployment selector reaches these four branches. */
.macro t5_point name,row,key
begin \name
    save
    mov rcx,\row
    .ifc \key,horse
      xor edx,edx
    .else
      mov rdx,\key
    .endif
    call [rip+r2_\name\()_slots]
    test al,al
    restore 1
    jz 1f
    .ifc \name,t5_marine
      mov r15d,[rsp+0x30]
    .else
      mov r15,[rsp+0x48]
    .endif
    jmp [rip+r2_\name\()_slots+8]
1:  jmp [rip+r2_\name\()_slots+16]
slots \name,3
.endm
t5_point t5_horse,rbx,horse
t5_point t5_tank,r14,rdi
t5_point t5_plane,rdi,rsi
t5_point t5_marine,r14,rbp

begin t5_correction
    mov r8d,[rdi+0x20]
    mov rcx,r15
    call [rip+r2_t5_correction_slots]
    jmp [rip+r2_t5_correction_slots+8]
slots t5_correction,2

begin t5_interest
    save
    mov rcx,rbp
    mov edx,eax
    mov r8d,[rsp+0xc0+0x5c]
    mov r9d,[rsp+0xc0+0x58]
    call [rip+r2_t5_interest_slots]
    test al,al
    restore 1
    jz 1f
    jmp [rip+r2_t5_interest_slots+8]
1:  jmp [rip+r2_t5_interest_slots+16]
slots t5_interest,3

/* Alpha 5 host simulation. Preserve both arguments to the stock manager. */
begin a5_host_tick
    save
    call [rip+r2_a5_host_tick_slots]
    restore
    movaps xmm6,xmm1
    mov rdi,rcx
    jmp [rip+r2_a5_host_tick_slots+8]
slots a5_host_tick,2

/* This copy belongs to a live soldier that passed the game damage filter.
   R15 and R14 are the resolved source player and victim soldier. */
begin a5_host_hit
    mov r8,r15
    mov r9,r14
    call [rip+r2_a5_host_hit_slots]
    jmp [rip+r2_a5_host_hit_slots+8]
slots a5_host_hit,2

begin a5_host_hp
    save
    mov rcx,rsi
    call [rip+r2_a5_host_hp_slots]
    restore
    mov rax,rdi
    lea r11,[rsp+0xc0]
    jmp [rip+r2_a5_host_hp_slots+8]
slots a5_host_hp,2

/* ServerExplosionEntity has accepted its first activation. Keep both
   outgoing arguments and replay the two displaced stores. */
begin a5_host_smoke
    save
    mov rcx,rdi
    mov rdx,rsi
    call [rip+r2_a5_host_smoke_slots]
    restore
    mov [rsp+0x28],r8
    mov [rsp+0x30],r9
    jmp [rip+r2_a5_host_smoke_slots+8]
slots a5_host_smoke,2

/* Only the verified MSK caller has this loadout frame. Its stack starts
   eight bytes above the return address. RDI, RBX and R12B are the kit,
   appearance and special-class flag consumed by the next host event. */
begin a5_host_kit
    mov r8,rsi
    mov r9,rsp
    sub rsp,0x38
    mov [rsp+0x20],rax
    mov [rsp+0x28],rdx
    mov [rsp+0x30],rcx
    mov rcx,rax
    call [rip+r2_a5_host_kit_slots]
    test rax,rax
    jz 1f
    mov rdi,[rax]
    mov rbx,[rax+8]
    mov r12b,[rax+16]
1:  mov rax,[rsp+0x20]
    mov rdx,[rsp+0x28]
    mov rcx,[rsp+0x30]
    add rsp,0x38
    cmp rdx,rcx
    je 2f
    mov [rax+0x1db0],rdx
    jmp [rip+r2_a5_host_kit_slots+8]
2:  jmp [rip+r2_a5_host_kit_slots+16]
slots a5_host_kit,3

/* The two entry sequences have saved, but not yet modified, their
   nonvolatile registers. Restore the incoming stack for the C handler.
   Recreate the native frame only when it calls the original function. */
begin a5_host_permission
    add rsp,0x28
    mov r8,[rsp]
    lea r9,[rip+1f]
    jmp [rip+r2_a5_host_permission_slots]
1:  mov [rsp+0x18],rbp
    push rsi
    sub rsp,0x20
    cmp byte ptr [rcx+0xc0],0
    mov rbp,rdx
    mov rsi,rcx
    jmp [rip+r2_a5_host_permission_slots+8]
slots a5_host_permission,2

begin a5_host_deploy
    add rsp,0x38
    mov r8,[rsp]
    lea r9,[rip+1f]
    jmp [rip+r2_a5_host_deploy_slots]
1:  push rbp
    push rsi
    push rdi
    push r12
    push r13
    push r14
    push r15
    lea rbp,[rsp-0x16b0]
    jmp [rip+r2_a5_host_deploy_slots+8]
slots a5_host_deploy,2

/* Both native frames already reserve shadow space and save the argument
   registers below. The original return address is at RSP + 0x78. */
begin a5_host_name
    mov rbp,r8
    mov r14,rdx
    mov r13,rcx
    mov r9,[rsp+0x78]
    call [rip+r2_a5_host_name_slots]
    mov rcx,r13
    mov rdx,r14
    mov r8,rbp
    lea rax,[rsp+0x78]
    jmp [rip+r2_a5_host_name_slots+8]
slots a5_host_name,2

begin a5_host_driver
    mov ebp,r8d
    mov rsi,rdx
    mov rbx,rcx
    mov r9,[rsp+0x78]
    call [rip+r2_a5_host_driver_slots]
    test al,al
    jz 1f
    mov rcx,rbx
    mov rdx,rsi
    mov r8d,ebp
    jmp [rip+r2_a5_host_driver_slots+8]
1:  jmp [rip+r2_a5_host_driver_slots+16]
slots a5_host_driver,3

/* Three native game-mode handlers pass a manual switch flag in R8B.
   Give a verified human request the same path as an explicit transfer.
   Preserve the original flag for AI, initial assignments and other calls. */
.macro manual_switch site
    save
    mov rcx,rdx
    call [rip+r2_\site\()_slots]
    test al,al
    restore 1
    jz 1f
    mov r8b,1
1:
.endm
begin a5_team_a
    manual_switch a5_team_a
    movzx r15d,r9b
    movzx edi,r8b
    jmp [rip+r2_a5_team_a_slots+8]
slots a5_team_a,2

begin a5_team_b
    manual_switch a5_team_b
    movzx edi,r9b
    mov rcx,[rax+0x28]
    movzx ebx,r8b
    jmp [rip+r2_a5_team_b_slots+8]
slots a5_team_b,2

begin a5_team_c
    manual_switch a5_team_c
    movzx r12d,r9b
    movzx r14d,r8b
    jmp [rip+r2_a5_team_c_slots+8]
slots a5_team_c,2

/* Entry + 15. Only pushes and a local allocation precede this point.
   AL=2 means continue normally, including the nested native transfer. */
begin a5_team_request
    save
    mov r9,[rsp+0xc0+0x1a8]
    call [rip+r2_a5_team_request_slots]
    mov [rsp+0xb8],rax
    restore
    cmp al,2
    je 1f
    add rsp,0x1a8
    ret
1:  mov qword ptr [rsp+0x28],-2
    jmp [rip+r2_a5_team_request_slots+8]
slots a5_team_request,2

/* MSK's soldier handler saves the resolved attacker and victim before
   reusing the registers. R13 may already point at its private hit copy. */
begin t5_damage
    save
    mov rcx,r13
    lea rdx,[rbp+0x270]
    mov r8,[rbp-0x48]
    mov r9,[rbp-0x78]
    call [rip+r2_t5_damage_slots]
    mov [rsp+0xa0],rax
    restore
    mov rax,[rip+r2_t5_damage_slots+8]
    mov rax,[rax]
    jmp [rip+r2_t5_damage_slots+16]
slots t5_damage,3

/* MSK's soldier HP pair is XMM8/XMM7, or -1 for an unverified entity. */
begin t5_hp
    save
    lea rcx,[rbp+0x270]
    movaps xmm1,xmm8
    movaps xmm2,xmm7
    call [rip+r2_t5_hp_slots]
    restore
    mov r12d,1
    jmp [rip+r2_t5_hp_slots+8]
slots t5_hp,2

/* The visible candidate has passed native checks. A full cavalry target
   returns MSK's normal unsuccessful result so it can test other candidates. */
begin t5_engage
    save
    mov rcx,r14
    mov rdx,[rsi+0x28]
    mov edx,[rdx]
    call [rip+r2_t5_engage_slots]
    test al,al
    restore 1
    jz 1f
    xor eax,eax
    mov [rbp-0x49],rax
    jmp [rip+r2_t5_engage_slots+8]
1:  jmp [rip+r2_t5_engage_slots+16]
slots t5_engage,3

/* The native infantry decision has written the trigger and smoothed angles. */
begin t5_fire
    save
    mov rcx,r15
    mov edx,[rsp+0xc0+0x74]
    lea r8,[rsi+r14]
    movaps xmm3,xmm12
    call [rip+r2_t5_fire_slots]
    restore
    cmp byte ptr [rsi+r14+0x70b],0
    jmp [rip+r2_t5_fire_slots+8]
slots t5_fire,2

begin t5_permission
    call [rip+r2_t5_permission_slots]
    test al,al
    jmp [rip+r2_t5_permission_slots+8]
slots t5_permission,2

/* MSK has just matched the selected infantry point with the bound point.
   A deferred build uses the same epilogue as MSK's own no-point path. */
begin t5_infantry
    mov r9,rax
    mov r8d,[rbp+0x38]
    mov rdx,r15
    call [rip+r2_t5_infantry_slots]
    bt rax,32
    jc 1f
    mov r14d,eax
    jmp [rip+r2_t5_infantry_slots+8]
1:  jmp [rip+r2_t5_infantry_slots+16]
slots t5_infantry,3

/* Keep MSK's three build arguments and pass its original builder in R9. */
begin t5_build_kit
    mov r9,[rip+r2_t5_build_kit_slots+8]
    call [rip+r2_t5_build_kit_slots]
    jmp [rip+r2_t5_build_kit_slots+16]
slots t5_build_kit,3

begin t5_bl9
    mov rcx,rsi
    mov edx,[rbp-0x7c]
    lea r8,[rbp+0x48]
    movss xmm3,[rbp-0x3c]
    call [rip+r2_t5_bl9_slots]
    mov byte ptr [rbp-0x6b],1
    jmp [rip+r2_t5_bl9_slots+8]
slots t5_bl9,2

/* MSK has filtered out friendlies, dead targets and the minimum
   distance. Fold the old range and score checks into this single pass. */
begin t5_air
    test sil,sil
    jz 1f
    test r15b,r15b
    jz 1f
    cmp byte ptr [rdi+0x49],0
    jne 1f
    save
    mov rcx,[rbx+0x50]
    mov rdx,r14
    mov r8,[rbx]
    mov r8d,[r8]
    movaps xmm3,xmm6
    call [rip+r2_t5_air_slots]
    test al,al
    restore 1
    jz 1f
    subss xmm6,[rip+.Lt5_bonus]
    jmp [rip+r2_t5_air_slots+8]
1:  comiss xmm6,xmm1
    ja 2f
    jmp [rip+r2_t5_air_slots+8]
2:  jmp [rip+r2_t5_air_slots+16]
.Lt5_bonus: .float 500
slots t5_air,3

/* Only the friendly-neighbour part of deployment cost is changed.
   Keep EFLAGS from the candidate-presence test and the other score terms. */
begin t5_ops
    pushfq
    push rax
    mov rax,[rip+r2_t5_ops_slots]
    cmp byte ptr [rax],0
    je 1f
    cvtsi2ss xmm1,esi
    addss xmm1,xmm1
    minss xmm1,[rip+.Lt5_cap]
    jmp 2f
1:  mov rax,[rip+r2_t5_ops_slots+16]
    minss xmm1,[rax]
2:  pop rax
    popfq
    jmp [rip+r2_t5_ops_slots+8]
.Lt5_cap: .float 40
slots t5_ops,3

begin t5_aim
    save
    mov rcx,rax
    lea rdx,[rsi+r14]
    mov r8d,[rsp+0xc0+0x74]
    lea r9,[rsp+0xc0]
    call [rip+r2_t5_aim_slots]
    restore
    mov rdx,[rsi+r14+0x4e0]
    jmp [rip+r2_t5_aim_slots+8]
slots t5_aim,2

begin t5_cloud
    mov byte ptr [rsi+rdi*8+0x38],1
    save
    lea rcx,[rsi+rdi*8]
    mov edx,[rbp-0x28]
    call [rip+r2_t5_cloud_slots]
    restore
    jmp [rip+r2_t5_cloud_slots+8]
slots t5_cloud,2

begin t5_aa
    test dil,dil
    jz 1f
    cmp dword ptr [rbp-0x78],1
    jne 1f
    cmp byte ptr [rbp-0x80],0
    je 1f
    push rcx
    mov eax,[rbp-0x7c]
    imul eax,eax,7
    mov rcx,[rip+r2_t5_aa_slots+8]
    add eax,[rcx]
    and eax,31
    mov rcx,[rip+r2_t5_aa_slots]
    cmp eax,[rcx]
    pop rcx
    jae 1f
    xor dil,dil
1:  mov rax,[rip+r2_t5_aa_slots+16]
    mov rax,[rax]
    jmp [rip+r2_t5_aa_slots+24]
slots t5_aa,4

begin t5_spread
    save
    mov ecx,[rsp+0xc0+0x1b0]
    mov edx,[rdi+0x64]
    call [rip+r2_t5_spread_slots]
    movd xmm0,eax
    addss xmm9,xmm0
    shr rax,32
    movd xmm0,eax
    addss xmm10,xmm0
    restore
    subss xmm10,[r14+0x30]
    subss xmm9,[r14+0x28]
    jmp [rip+r2_t5_spread_slots+8]
slots t5_spread,2

begin test5_team
    mov rdx,r12
    call [rip+r2_test5_team_slots]
    jmp [rip+r2_test5_team_slots+8]
slots test5_team,2

begin test5_kit
    save
    mov rcx,r13
    mov edx,[rsp+0xc0+0x40]
    mov r8,rsi
    mov r9d,[rsp+0xc0+0x54]
    call [rip+r2_test5_kit_slots]
    mov ebx,eax
    mov r12d,eax
    and ebx,0xff
    shr r12d,8
    mov [rsp+0xc0+0x54],ebx
    restore
    jmp [rip+r2_test5_kit_slots+8]
slots test5_kit,2

/* Both the specialist and general selectors consume this same candidate list. */
begin test5_pool
    save
    mov rcx,r13
    mov edx,[rsp+0xc0+0x54]
    mov r8d,r15d
    lea r9,[rsp+0xc0+0x40]
    call [rip+r2_test5_pool_slots]
    mov edi,[rsp+0xc0+0x4c]
    mov rsi,[rsp+0xc0+0x70]
    restore
    test r15d,r15d
    jnz 1f
    jmp [rip+r2_test5_pool_slots+8]
1:  jmp [rip+r2_test5_pool_slots+16]
slots test5_pool,3

begin test5_result
    save
    mov rcx,rdi
    mov edx,[rsp+0xc0+0x40]
    mov r8,r14
    mov r9,r15
    call [rip+r2_test5_result_slots]
    mov r12b,al
    restore
    jmp [rip+r2_test5_result_slots+8]
slots test5_result,2

/* Alpha v0.5 changed the builder frame, result registers, deployment
   arguments, AA flags, crew snapshot and fixed-gun height comparison.
   Keep the original forced-kit branch and restore every saved register. */
begin a5_kit
    save
    mov rcx,r13
    mov edx,[rsp+0xc0+0x50]
    mov r8,r14
    mov r9d,[rsp+0xc0+0x60]
    call [rip+r2_a5_kit_slots]
    mov ebx,eax
    mov r12d,eax
    and ebx,0xff
    shr r12d,8
    mov [rsp+0xc0+0x60],ebx
    restore
    jmp [rip+r2_a5_kit_slots+8]
slots a5_kit,2

begin a5_pool
    save
    mov rcx,r13
    mov edx,[rsp+0xc0+0x60]
    mov r8d,r15d
    lea r9,[rsp+0xc0+0x50]
    call [rip+r2_a5_pool_slots]
    mov edi,[rsp+0xc0+0x5c]
    mov rsi,[rsp+0xc0+0x80]
    restore
    test r15d,r15d
    jnz 1f
    jmp [rip+r2_a5_pool_slots+8]
1:  jmp [rip+r2_a5_pool_slots+16]
slots a5_pool,3

begin a5_result
    save
    mov rcx,r13
    mov edx,[rsp+0xc0+0x50]
    /* RSI is the selected 0x60-byte row array. R12/R14 now delimit
       a different array of pointers. MSK saved the row count at RBP-50. */
    mov r8,rsi
    imul r9,qword ptr [rbp-0x50],0x60
    add r9,rsi
    call [rip+r2_a5_result_slots]
    mov r15b,al
    restore
    jmp [rip+r2_a5_result_slots+8]
slots a5_result,2

begin a5_infantry
    mov r9,rax
    mov r8d,[rsp+0x30]
    mov rdx,r15
    call [rip+r2_a5_infantry_slots]
    bt rax,32
    jc 1f
    mov r14d,eax
    jmp [rip+r2_a5_infantry_slots+8]
1:  jmp [rip+r2_a5_infantry_slots+16]
slots a5_infantry,3

begin a5_aa
    test bl,bl
    jz 1f
    cmp dword ptr [rbp-0x7c],1
    jne 1f
    cmp byte ptr [rbp-0x80],0
    je 1f
    push rcx
    mov eax,[rbp-0x78]
    imul eax,eax,7
    mov rcx,[rip+r2_a5_aa_slots+8]
    add eax,[rcx]
    and eax,31
    mov rcx,[rip+r2_a5_aa_slots]
    cmp eax,[rcx]
    pop rcx
    jae 1f
    xor bl,bl
1:  mov rax,[rip+r2_a5_aa_slots+16]
    mov rax,[rax]
    jmp [rip+r2_a5_aa_slots+24]
slots a5_aa,4

begin a5_bl9
    mov rcx,rsi
    mov edx,[rbp-0x78]
    lea r8,[rbp+0x48]
    movss xmm3,[rbp-0x3c]
    call [rip+r2_a5_bl9_slots]
    mov byte ptr [rbp-0x6b],1
    jmp [rip+r2_a5_bl9_slots+8]
slots a5_bl9,2

begin a5_interest
    save
    lea rcx,[rbp+0x10]
    mov edx,eax
    mov r8d,[rsp+0xc0+0x5c]
    mov r9d,[rsp+0xc0+0x58]
    call [rip+r2_a5_interest_slots]
    test al,al
    restore 1
    jz 1f
    jmp [rip+r2_a5_interest_slots+8]
1:  jmp [rip+r2_a5_interest_slots+16]
slots a5_interest,3

begin a5_weight
    push rax
    mov rax,[rip+r2_a5_weight_slots]
    movss xmm1,[rax]
    pop rax
    jmp [rip+r2_a5_weight_slots+8]
slots a5_weight,2

begin weapon_filter
    save
    lea rcx,[rbp+0x540]                 /* asset path */
    mov edx,r12d                        /* weapon slot */
    mov r8d,[rsp+0xc0+0x7c]             /* chosen infantry class */
    call [rip+r2_weapon_filter_slots]
    test al,al
    jnz 3f
    restore
    cmp r12d,2
    je 1f
    jmp [rip+r2_weapon_filter_slots+16]
3:  restore
    jmp [rip+r2_weapon_filter_slots+24]
1:  jmp [rip+r2_weapon_filter_slots+8]
slots weapon_filter,4

begin weapon_verify
    save
    mov rcx,rsi
    mov rdx,rbx
    mov r8d,[rsp+0xc0+0x40]
    mov r9d,[rsp+0xc0+0x7c]
    call [rip+r2_weapon_verify_slots]
    mov r14b,al
    restore
    jmp [rip+r2_weapon_verify_slots+8]
slots weapon_verify,2

/* At f68d0, EAX holds the EBX choice count before the native <=256 check.
   The previously submitted kit is still in the current native message. */
begin player_menu_count
    test r12d,r12d
    jnz 1f
    cmp dword ptr [rsp+0x7c],2
    jne 1f
    cmp eax,5
    jb 1f
    save
    mov rcx,[rsp+0xc0+0x60]
    mov edx,[rsp+0xc0+0x40]
    mov r8,[rbp+0x648]
    mov r9d,eax
    call [rip+r2_player_menu_count_slots]
    mov [rsp+0xb8],rax
    restore
1:  xor ecx,ecx
    cmp eax,0x100
    jmp [rip+r2_player_menu_count_slots+8]
slots player_menu_count,2

/* RAX is the actual server primary at f7147. Keep the native non-null and
   blocked checks. A support bot cannot retain one of the added player items. */
begin player_menu_equipped
    test rax,rax
    jz 2f
    cmp dword ptr [rsp+0x7c],2
    jne 1f
    save
    mov rcx,[rsp+0xc0+0x60]
    mov edx,[rsp+0xc0+0x40]
    mov r8,[rbp+0x648]
    mov r9,rax
    call [rip+r2_player_menu_equipped_slots]
    test al,al
    jz 3f
    restore
1:  jmp [rip+r2_player_menu_equipped_slots+8]
3:  restore
2:  jmp [rip+r2_player_menu_equipped_slots+16]
slots player_menu_equipped,3

/* Original mounted AI exit decision. A confirmed human request goes to the
   existing exit-key emitter, past only the autonomous cooldown comparison. */
begin player_yield
    save
    mov ecx,r14d
    mov rdx,r13
    mov r8,rsi
    mov r9d,edi
    call [rip+r2_player_yield_slots]
    mov [rsp+0xb8],rax          /* RAX is overwritten on both native paths */
    restore
    test al,al
    jnz 1f
    test bl,bl
    jz 3f
    mov rax,[rip+r2_player_yield_slots+8]
    jmp 2f
1:  mov bl,1
    mov rax,[rip+r2_player_yield_slots+8]
    add rax,7                 /* 85aef: after CMP [last exit], JB */
2:  mov rcx,[rip+r2_player_yield_slots+24]
    mov rcx,[rcx]
    jmp rax
3:  jmp [rip+r2_player_yield_slots+16]
slots player_yield,4

begin p1_call
    call [rip+r2_p1_call_slots]
    jmp [rip+r2_p1_call_slots+8]
slots p1_call,2

/* The native census row is complete. All nine floating arguments and the
   model string are already in the caller's outgoing stack arguments. */
begin census_log
    lea rcx,[rbp-0x40]
    call [rip+r2_census_log_slots]
    test al,al
    jz 1f
    mov rcx,[rip+r2_census_log_slots+8]
    mov rdx,rsi
    mov r8d,[rbp-0x2c]
    mov r9d,[rbp-0x30]
    call [rip+r2_census_log_slots+16]
1:  jmp [rip+r2_census_log_slots+24]
slots census_log,4

/* The statistics handler saves R14 and reserves 0x20 bytes. At its original
   message-ID read the caller's return address is at rsp+0x28. */
begin respawn_message
    mov rdx,rdi
    mov r8,[rsp+0x28]
    call [rip+r2_respawn_message_slots]
    jmp [rip+r2_respawn_message_slots+8]
slots respawn_message,2

begin respawn_syringe
    save
    mov rcx,[rdi+8]
    mov rdx,r14
    call [rip+r2_respawn_syringe_slots]
    restore
    movaps xmm9,[rsp+0xa0]
    jmp [rip+r2_respawn_syringe_slots+8]
slots respawn_syringe,2

/* Both sites replace an original call in the offline bot's own update. */
begin respawn_health
    mov edx,esi
    mov r8,r12
    mov r9,r15
    call [rip+r2_respawn_health_slots]
    jmp [rip+r2_respawn_health_slots+8]
slots respawn_health,2

begin respawn_permission
    mov r9d,edi
    call [rip+r2_respawn_permission_slots]
    test al,al
    jmp [rip+r2_respawn_permission_slots+8]
slots respawn_permission,2

begin path_step
    mov r9,[rdi+0x1570]
    call [rip+r2_path_step_slots]
    jmp [rip+r2_path_step_slots+8]
slots path_step,2

.macro deployment name, row
begin \name
    mov rdx,\row
    call [rip+r2_\name\()_slots]
    jmp [rip+r2_\name\()_slots+8]
slots \name,2
.endm
deployment p1_tank,rbx
deployment p1_plane,r14

/* These are BF1BOT's own candidate loops. A skipped point/option continues
   the stock search; the bot can still choose an infantry class or passenger. */
begin claim_tank
    mov r9,rbx
    call [rip+r2_claim_tank_slots]
    jmp [rip+r2_claim_tank_slots+8]
slots claim_tank,2

.macro claim_option name,row,key,bot
begin \name
    save
    mov rcx,\row
    mov rdx,\key
    .ifc \bot,stack
      mov r8d,[rsp+0xc0+0x34] /* unshifted bot index in the aircraft loop */
    .else
      mov r8d,\bot
    .endif
    call [rip+r2_\name\()_slots]
    test al,al
    jz 1f
    restore
    .ifc \name,claim_marine
      mov ebp,[rsp+0x30]
      mov rax,[rip+r2_\name\()_slots+24] /* stock bot deployment plans */
    .else
      mov r9,[rsp+0x48]
    .endif
    jmp [rip+r2_\name\()_slots+8]
1:  restore
    jmp [rip+r2_\name\()_slots+16]
    .ifc \name,claim_marine
      slots \name,4
    .else
      slots \name,3
    .endif
.endm
claim_option claim_horse,rbx,r15,r12d
claim_option claim_plane,r14,rbx,stack
claim_option claim_marine,r14,rsi,r13d

/* The behemoth and large naval planners have the same snapshot, seat and
   roster-index locations. Island transport stores them in a smaller frame. */
.macro claim_occupant name,snapshot,seat,bot
begin \name
    lea rdx,[rsp+\snapshot]
    mov r8d,\seat
    mov r9d,\bot
    call [rip+r2_\name\()_slots]
    jmp [rip+r2_\name\()_slots+8]
slots \name,2
.endm
claim_occupant claim_crew,0x50,edi,r12d
claim_occupant claim_boat,0x30,ebx,edi

begin claim_seat_correction
    mov rcx,r15
    call [rip+r2_claim_seat_correction_slots]
    jmp [rip+r2_claim_seat_correction_slots+8]
slots claim_seat_correction,2

begin claim_coastal_entry
    mov r8d,r14d
    call [rip+r2_claim_coastal_entry_slots]
    jmp [rip+r2_claim_coastal_entry_slots+8]
slots claim_coastal_entry,2

begin p1_reserved
    lea r9,[rdi+0x38]
    call [rip+r2_p1_reserved_slots]
    test al,al
    jmp [rip+r2_p1_reserved_slots+8]
slots p1_reserved,2

/* Stock wanted count, remaining bot slots and player manager capacity. */
begin p1_room
    save
    mov edx,ecx
    mov ecx,r12d
    mov r8d,r13d
    lea r9,[rbp-0x40]      /* native roster census indexed by team */
    call [rip+r2_p1_room_slots]
    mov r12d,eax
    restore
    jmp [rip+r2_p1_room_slots+8]
slots p1_room,2

/* Stock capture returns a boolean. A local admission that will answer later
   returns 2. Clear both copies to skip this original dispatch and fallback. */
begin p1_dispatch
    cmp bl,2
    je 1f
    mov rdx,r14
    mov rcx,r15
    jmp [rip+r2_p1_dispatch_slots+8]
1:  xor ebx,ebx
    mov byte ptr [rsp+0x20],bl
    jmp [rip+r2_p1_dispatch_slots+16]
slots p1_dispatch,3

/* No owned front: keep the real ranking distance but not the front's 120 m
   ceiling. Enemy proximity, finite distance and bounds were already checked. */
begin conquest_squad_range
    cmp qword ptr [rbp-0x60],0
    je 1f
    comiss xmm0,xmm12
    jb 2f
1:  jmp [rip+r2_conquest_squad_range_slots+8]
2:  jmp [rip+r2_conquest_squad_range_slots+16]
slots conquest_squad_range,3

/* BF1 Math VM opcode InputI. Its native frame already reserves Win64 home
   space; RBX/RDI/RSI hold the instruction, register file and evaluator. */
begin conquest_score
    cmp dword ptr [rbx+8],0x686d1281
    jne 1f
    mov rcx,[rsi+8]
    call [rip+r2_conquest_score_slots]
    mov rdx,rbx
    test eax,eax
    jz 1f
    movsxd rcx,dword ptr [rbx+4]
    mov r8,rdi
    jmp [rip+r2_conquest_score_slots+16]
1:  jmp [rip+r2_conquest_score_slots+8]
slots conquest_score,3

begin door_state
    cmp [rdi+0x88],r13d
    je 1f
    save
    mov rcx,rdi
    call [rip+r2_door_state_slots]
    restore
1:  mov [rdi+0x88],r13d
    jmp [rip+r2_door_state_slots+8]
slots door_state,2

begin door_probe
    movss [rbp+0x38],xmm3
    save
    mov rcx,rdi
    lea rdx,[rbp+0x40]
    lea r8,[rbp+0x30]
    xor r9d,r9d
    call [rip+r2_door_probe_slots]
    restore
    jmp [rip+r2_door_probe_slots+8]
slots door_probe,2

begin door_castle_probe
    movss [rbp-0x50],xmm1
    save
    mov rcx,rsi
    lea rdx,[rbp-0x68]
    lea r8,[rbp-0x58]
    mov r9d,1
    call [rip+r2_door_castle_probe_slots]
    restore
    jmp [rip+r2_door_castle_probe_slots+8]
slots door_castle_probe,2

begin door_retry
    mov rdx,rdi
    mov r8d,r14d
    mov r9,r13
    call [rip+r2_door_retry_slots]
    jmp [rip+r2_door_retry_slots+8]
slots door_retry,2

begin door_floor
    mov rdx,rdi
    lea r8,[rbp-0x38]
    mov r9d,r12d
    call [rip+r2_door_floor_slots]
    jmp [rip+r2_door_floor_slots+8]
slots door_floor,2

begin door_turn
    save
    mov rcx,rdi
    mov rdx,r14
    mov r8,r13
    mov r9,r12
    call [rip+r2_door_turn_slots]
    test al,al
    jz 1f
    restore
    xor r15d,r15d
    lea rax,[r14+0x30]
    jmp [rip+r2_door_turn_slots+8]
1:  restore
    jmp [rip+r2_door_turn_slots+16]
slots door_turn,3

begin door_mate
    movsd [rbp-0x60],xmm0
    save
    mov rcx,rdi
    mov rdx,r13
    mov r8,rbx
    mov r9d,[rbp-0x7c]
    call [rip+r2_door_mate_slots]
    restore
    jmp [rip+r2_door_mate_slots+8]
slots door_mate,2

begin door_vault
    test al,al
    jz 2f
    save
    mov ecx,r13d
    lea rdx,[rbp-0x40]
    mov r8,r15
    call [rip+r2_door_vault_slots]
    test al,al
    jz 1f
    restore
    jmp [rip+r2_door_vault_slots+8]
1:  restore
    jmp [rip+r2_door_vault_slots+24] /* ally moved: don't blacklist the navigation edge */
2:  jmp [rip+r2_door_vault_slots+16]
slots door_vault,4
