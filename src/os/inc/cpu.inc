;
; BASIC-DOS CPU Driver Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; CPU manages all of memory, and there are two built-in CPU drivers, of
; which only one stays loaded: the first (386dev.asm) stores the processor
; type in CPU_HWTYPE and CPU_TYPE (see bios.inc), and stays on an 80286 or
; later that can use protected mode, where it manages memory with a table of
; PMBs (and protected-mode descriptors, too), using the 80386's features on
; an 80386 or later (unless there's a "CPU=80286" line); otherwise, the second
; (x86dev.asm) stays, and manages memory with a chain of MCBs, as DOS always
; has.  Their functions are the same, and are called through DDINT_CPU (see
; bios.inc) with a function number in AH; until CPU is loaded, DDINT_CPU
; returns with carry set.  See docs/bdtech/mmu for details.
;

;
; CPU types (CPU_TYPE and CPU_HWTYPE): CPU_TYPE is the type that BASIC-DOS
; uses, which is CPUTYPE_8086 on an 8088 or 8086, or if real mode is requested
; (eg, by a "CPU=8088" line), and otherwise the type whose features the 80386
; driver uses (CPUTYPE_80286 on an 80386 with a "CPU=80286" line), and
; CPU_HWTYPE is always the processor's own (eg, for a disassembler).
;
CPUTYPE_8086	equ	0	; 8086 or 8088 (or NEC V20 or V30)
CPUTYPE_80186	equ	1	; 80186 or 80188
CPUTYPE_80286	equ	2	; 80286
CPUTYPE_80386	equ	3	; 80386 or later

;
; CPU functions (AH)
;
; Physical addresses and lengths are 32-bit byte values: addresses are in
; DX:CX and lengths in SI:DI (high:low).  Errors return carry set and an error
; code in AX (ERR_NOMEMORY, ERR_BADADDR, or ERR_INVALID; see dosapi.inc); for
; ERR_NOMEMORY, CPU_ALLOC returns the length of the largest free block in
; DX:CX, and CPU_REALLOC the longest the block could be.  Every function works
; the same way in either mode, except that a selector in protected mode is a
; segment in real mode, and CPU_PMODE needs an 80286.  Each block that the
; 8086 driver allocates has an MCB in the paragraph before it, so CPU_ALLOC
; with MEMF_AT needs that paragraph free too.
;
; A block (DX:CX) is the address that CPU_ALLOC returned, or DX = -1 and CX =
; the selector (or segment) that it returned, which is what DOS has.
;
; With paging (on an 80386), a selector's base is the linear address of the
; physical memory it maps (C0000000h plus the physical address; see LIN_HI in
; 386dev.asm), but every function still takes and returns physical addresses.
;
CPU_GETINFO	equ	00h	; AL = CPU type, AH = CPUF_*, DX:CX = free
CPU_ALLOC	equ	01h	; AL = MEMF_*, BX = owner, SI:DI = length
CPU_FREE	equ	02h	; DX:CX = block
CPU_MAP		equ	03h	; AL = MEMF_*, DX:CX = address, SI:DI = length
CPU_UNMAP	equ	04h	; BX = selector, CX = # selectors (0 = 1)
CPU_QUERY	equ	05h	; BX = PMB # (-1 for block DX:CX); PMB to ES:DI
CPU_ALIAS	equ	06h	; AL = MEMF_*, BX = selector to alias
CPU_PMODE	equ	07h	; switch to protected mode (AX = CS data alias)
CPU_REALLOC	equ	08h	; DX:CX = block, SI:DI = new length
CPU_MOVE	equ	09h	; ES:BX -> MOVEPKT
CPU_SETBLK	equ	0Ah	; DX:CX = block, AL = type, BX = owner, ES:SI
CPU_FREEALL	equ	0Bh	; BX = owner of the blocks to free
CPU_SETLIM	equ	0Ch	; BX = selector, SI:DI = new length
CPU_SEGINFO	equ	0Dh	; AL = ADDR_SEL or 0, BX = segment or selector
CPU_RWMEM	equ	0Eh	; AL = ADDR_*, BX:SI = address, CX, ES:DI
CPU_SYSREGS	equ	0Fh	; ES:DI -> 16-byte buffer (GDTR, IDTR, ...)
CPU_SETFAULT	equ	10h	; DX:CX = fault handler (0:0 for none)
CPU_SETSTACK	equ	11h	; DX:CX = ring 0 stack (SS:SP)
CPU_SETLDT	equ	12h	; AL = LDT # (see SCB_LDT), DL = session #
CPU_V86		equ	13h	; AL = 0-9 (see v86.inc)
CPU_DEBUG	equ	14h	; AL = debug register #, DX:CX = value
CPU_MAXFUNC	equ	14h
;
; CPU_SETLDT with AL = SETLDT_VIDEO lends the video ports to session DL (the
; active session if FEh, or none if FFh), in protected mode, and returns DL =
; that session #: on an 80386, its programs can use them, and on an 80286,
; only its ring 2 code can (see vio_fault).  A session # with VIO_HELD
; lends them to no session, but holds them for that one, whose programs then
; wait for them (at wait ID SELID_WAIT:0) instead of faulting; DL = VIO_QUERY
; changes nothing, and returns DL = the active session # if they're held for
; it, or FFh.
;
; AL = SETLDT_SHARE shares them with session DL as well (or no longer, if DL
; has VIO_UNSHARE), if they're lent to the active session, until they're lent
; to another one: only one of them has the ports at a time, and another one's
; first use of a port gives them to it (see vio_take).  A session that lost
; the ports while its ring 2 code was running (eg, in one of GFX.DLL's
; functions) gets its graphics and sequencer registers back with them, but
; an EGA's can't be read, so that code must record each one that it sets at
; the bottom of its session's ring 2 stack (at SS:xx00h in ring 2 code, whose
; stack is 256 bytes), which has the value of each graphics controller
; register, by index, with the sequencer's map mask (index 2) in place of
; color compare (see VIOREC in 386dev.inc).  It must also set each register
; that it needs every time it's called.  DL = VIO_NONE takes the ports for a
; driver (which, at ring 0, can use them in any session) until some session
; uses them again, and DL = VIO_REGS is for an interrupt handler that changed
; the registers: if the code it interrupted is ring 2's (or the session that
; has the ports was in ring 2 code when it last ran), its recorded registers
; are set again.
;
SETLDT_VIDEO	equ	0FFh
VIO_HELD	equ	80h
VIO_QUERY	equ	0FDh
SETLDT_SHARE	equ	0FEh
VIO_UNSHARE	equ	80h
VIO_NONE	equ	0FFh
VIO_REGS	equ	7Fh

;
; CPU_ALIAS with just MEMF_CODE, for the selector that CPU_ALLOC returned for a
; block, returns that block's code alias, which the 80386 driver creates only
; once (keeping it in PMB_CODE) and frees with the block, so it must not be
; freed with CPU_UNMAP (in real mode, a segment is its own alias).  The alias
; has the DPL of the block's selector, and with MEMF_CONFORM as well, it's
; conforming code (eg, a shared library's code, which programs at any ring
; can call, but only the kernel can write).
;
; With MEMF_SHARE as well (protected mode only), the block's code alias maps
; the memory of another block instead, whose own selector is in DX: code that
; several programs share (see load_program), which each of them can execute and
; read but not write.  PMB_SHARE records the block that's shared, and when the
; last block that shares it is freed, so is it.
;
; With MEMF_RING2 instead (protected mode only), the block's code alias is
; non-conforming, with DPL 2 (eg, an IOPL segment's; see ne_sel), and the
; first such alias gives each session a ring 2 stack, which a call gate to
; ring 2 switches to (the TSS's SS2:SP2; see CPU_SETLDT).  CPU_ALIAS with
; MEMF_GATE (protected mode only, and MEMF_USER for DPL 3) creates a call
; gate to BX:DX instead, which copies CL parameter words, and returns only
; its selector (AX); CPU_UNMAP frees it.
;
; CPU_SETBLK sets a block's owner (BX, which must be non-zero), its type (AL =
; MCBTYPE_*), and its name (8 characters at ES:SI, or SI = 0 for none), for
; DOS (see PMB_MCBTYPE and PMB_NAME); CPU_FREE and CPU_FREEALL clear them.
;
; An owner (for CPU_ALLOC, CPU_SETBLK, and CPU_FREEALL) is a PSP (or a driver's
; segment, or MCBOWNER_SYSTEM), which the 80386 driver stores as an owner ID
; (PMB_OWNER): in protected mode, a ring 3 program's PSP is an LDT selector,
; which a program with another LDT can share, so its ID is 80h plus its LDT #
; (see CPU_SETLDT) in the high byte and its LDT index in the low byte (eg,
; 8000h for session 0's COMMAND.COM); any other owner is its own ID.
;
; CPU_MAP with MEMF_LDT returns the same kind of ID for its selector in DX, so
; that a driver can change the memory that the selector maps later, from any
; session, with CPU_MAP and MEMF_REMAP (BX = the ID), or free it, with
; CPU_UNMAP (BX = the ID).  A remapped selector covers the new address and
; length (as CPU_SETLIM allows), and a length of zero makes it not present; a
; program that then loads it (or returns to DOS with it in DS or ES) waits for
; wait ID SELID_WAIT:ID, so the driver ends that wait (DOS_UTL_ENDWAIT, until
; it returns carry, since each call ends one) once the selector is present
; again.
; A segment register that already holds the selector keeps what it had until
; it's loaded again, so a driver changes it only for a session that isn't
; running (eg, VKD takes away a console's video memory while another console
; on the same adapter is in another mode; see IOCTL_GETMODE).
;
SELID_WAIT	equ	0FFFFh	; segment of a selector ID's wait ID
;
; The segment (and offset) of VKD's wait ID for a session that can't change its
; console's mode until another session's program gives up the screen (see
; wait_mode), which DOS_UTL_QRYSCB returns as is.  No request packet or
; context has this segment.
;
WAITID_MODE	equ	1
;

;
; CPU_SEGINFO, CPU_RWMEM, and CPU_SYSREGS are for debuggers, so they never
; change CPU's state, and work even when CPU itself was interrupted (eg, at
; a breakpoint).  An address (segment:offset) is in real-mode form unless
; ADDR_SEL is set, in which case its segment is a protected-mode selector
; (which only the 80386 driver accepts), in either mode, or ADDR_PHYS is set,
; in which case it's a physical address (the "segment" holds bits 16-31, and
; with the 8086 driver, it must be below 1Mb), or (in protected mode, with the
; 80386 driver) ADDR_LDT is set, in which case the "segment" is an LDT # (see
; CPU_SETLDT), and the segment is that LDT, whose limit is FFFFh if it's empty,
; or (likewise) ADDR_V86 is set, in which case the address is a real-mode one
; in the V86 machine (see v86.inc) whose memory's first selector is in the
; active LDT (an error if there's none), where only the pages of its memory
; that have been touched, its video memory, and the ROMs are mapped, so the
; limit ends where they do (and the address is in the machine's window, not
; physical memory, unless ADDR_PHYS is set as well, in which case the limit
; ends with the last physically consecutive page of the same 64K, eg, for a
; DMA transfer), or ADDR_LIN is set, in which
; case it's a linear address (the "segment" holds bits 16-31, and the offset
; is in SI, even for CPU_SEGINFO), which is the same as a physical address
; unless paging is on (in protected mode, with the 80386's features), when
; it's translated through the current page directory (CR3), so the limit ends
; with its page (and a page that isn't present is an error); with ADDR_SEL,
; CPU_SEGINFO returns the selector's base as a linear address, too:
;
;	CPU_SEGINFO returns the segment's base address in DX:CX and its limit
;	in AX (FFFFh for a real-mode segment), or with ADDR_RIGHTS, a
;	selector's access rights byte in AL and its descriptor's extended byte
;	(the 80386 flags and limit bits 16-19) in AH (zero for a real-mode
;	segment); for a gate, DX:CX is its selector and AX its offset.
;
;	CPU_RWMEM copies CX bytes from BX:SI to ES:DI, or from ES:DI to BX:SI
;	if ADDR_WRITE is set, even if BX:SI is in a code segment (eg, to store
;	a breakpoint); the bytes must be within the segment's limit, and in
;	real mode, below 1Mb.
;
;	CPU_SYSREGS stores the GDTR and IDTR (as SGDT and SIDT do) at ES:DI,
;	and then the address (offset and selector) that the handler of a
;	hardware interrupt from a V86 machine returns to, so that a debugger
;	that stops there knows that it interrupted that handler, and can get
;	or change the machine's registers (see CPU_V86 in v86.inc); it returns
;	the MSW in AX, the LDTR in CX, and the TR in DX (both zero in real
;	mode); the 8086 driver returns ERR_INVALID instead.
;
; CPU_SETFAULT sets the handler that a fatal protected-mode exception goes to
; (eg, a debugger's), before the 80386 driver reports it and stops the
; machine, unless it occurred in CPU or in the handler's own code, and
; returns the previous handler in DX:CX.  The handler is entered with the
; registers as they were, interrupts disabled, and SS:SP -> a far return
; address, the vector, the error code, and an interrupt frame for the
; faulting instruction: for a software interrupt with no handler, its vector
; (0FFh if unknown), the caller's AX, and the INT itself.  A handler that
; can't handle the exception declines it by returning (RETF) with the
; registers and stack as they were, and then CPU reports it ("CPU fault vv
; (EC=xxxx) at cccc:iiii" and "System halted").  A handler that passes the
; exception on to the previous one can replace the return address with its
; own, to see whether it was declined.  Before stopping the machine, CPU
; offers the halt to the handler, as the same exception with FAULT_HALTED in
; the vector's high byte: a debugger can accept it by never returning (eg,
; by keeping control with interrupts disabled), and any other handler must
; decline it.  The 8086 driver keeps the handler too, but never calls it,
; since real-mode exceptions go through the vectors.
;
FAULT_HALTED	equ	80h	; CPU_SETFAULT: vector's high byte for a halt

;
; CPU_DEBUG is for a debugger's hardware breakpoints, which only an 80386 has
; (it returns ERR_INVALID on anything else, as the 8086 driver always does):
; it returns DR6's bits 0-15 in AX, and clears DR6; and unless AL is 6, it
; first sets debug register AL (0-3 or 7) to DX:CX, which for DR0-DR3 is a
; linear address (see ADDR_LIN).  A debugger whose own breakpoint didn't cause
; a debug exception passes it on, and one that reaches CPU with any of DR6's
; B0-B3 set (and not BS, a single-step trap) is ignored (see exc_common), so a
; ring 3 debugger's breakpoint (see DOS_UTL_MAPSEG) can't stop the kernel.
;

;
; CPU_SETSTACK sets the ring 0 stack (SS:SP) that the processor switches to
; when an interrupt takes ring 3 code to ring 0, and returns the previous one
; in DX:CX.  The 80386 driver keeps it in its TSS, which CPU_PMODE loads;
; until a caller sets one, there's none (0:0), so nothing can run at ring 3.
; Only INT 0 (eg, FPU signals a divide error with it), INT 03h and 04h, DOS's
; vectors (20h-2Fh, eg, INT 21h), the mouse (33h), and the user vectors
; (60h-67h) have DPL 3 gates, so ring 3 code can issue them; BIOS interrupts,
; other exceptions, and IRQs have DPL 0 gates (see pm_setvec).  The 8086
; driver returns ERR_INVALID, since there's no ring 3 in real mode.
;

ADDR_SEL	equ	01h	; the segment is a selector
ADDR_WRITE	equ	02h	; CPU_RWMEM: copy from ES:DI to BX:SI
ADDR_PHYS	equ	04h	; the "segment" is bits 16-31 of an address
ADDR_RIGHTS	equ	08h	; CPU_SEGINFO: AX = access rights, not limit
ADDR_LDT	equ	10h	; the "segment" is an LDT #
ADDR_V86	equ	20h	; the address is in the active LDT's machine
ADDR_LIN	equ	40h	; the "segment" is bits 16-31 of a linear address

;
; In protected mode, a PSP's CALL 5 (a far call to PSP_FCSEG:PSP_SIZE) can't
; use the real-mode segment that reaches 0:00C0h, so PSP_FCSEG is SEL_CALL5,
; a call gate (which ignores the offset) to the far jump at 0:00C0h, with DPL
; 3, so that ring 3 programs can use it too (see r3_call5).
;
SEL_CALL5	equ	60h	; call gate for CALL 5 (see psp_setmem)

;
; CPU_MOVE copies MV_LEN bytes from MV_SRC to MV_DST (physical addresses),
; correctly even if they overlap.
;
MOVEPKT		struc
MV_SRC		dd	?	; source address
MV_DST		dd	?	; destination address
MV_LEN		dd	?	; length
MOVEPKT		ends

;
; CPU_GETINFO flags (AH)
;
CPUF_PM		equ	01h	; processor is in protected mode
CPUF_PMOK	equ	02h	; protected-mode self-test passed
CPUF_HWTYPE	equ	0C0h	; CPU_HWTYPE (in bits 6-7)

;
; Memory flags (AL) for CPU_ALLOC, CPU_MAP, and CPU_ALIAS
;
; In protected mode, CPU_ALLOC and CPU_MAP return the first selector in AX; a
; block larger than 64K is mapped by consecutive selectors (each 8 more than
; the last), each covering the next 64K.  CPU_ALIAS returns a new selector for
; the same memory as an existing one (eg, a code selector for a block of
; generated code, or for a COM program's PSP block; see docs/bdtech/mmu), with
; its base address in DX:CX; CPU_UNMAP frees it.  CPU_SETLIM changes the
; length that a selector covers (eg, to fit a driver's selectors to what it
; keeps after its initialization), without changing the selector: up to 64K,
; or when CPU_TYPE is CPUTYPE_80386, any length, so that one selector covers
; a larger block (beyond 1Mb, with 4K granularity, rounding the length down
; to a multiple of 4K).  Code that reads such a limit with a 16-bit LSL gets
; only bits 15-0, and CPU_SEGINFO reports FFFFh.  CPU_REALLOC refits a
; block's selectors to 64K each.  In real mode, the same functions return
; the segment of the memory instead (a segment is its own alias, and there's
; nothing to unmap or change), so callers needn't check the mode.
;
; CPU_ALLOC allocates from the first free block that's big enough, or with
; MEMF_HIGH, the top of the last one, anywhere in memory (conventional or
; extended), unless MEMF_LOW (below 1Mb) or MEMF_AT is set.
;
; CPU_REALLOC grows a block into the free block after it; in protected mode,
; if that isn't free (or long enough), a block with selectors moves to the
; first free block that is (below 1Mb, if it was), and every code or data
; descriptor that maps it gets its new address, so only its address changes.
;
; MEMF_CONFORM (with MEMF_CODE) makes conforming code, which code at any ring
; can call, and which runs at the caller's ring (eg, FPU's functions, which
; the kernel calls at ring 0 and programs at ring 3).
;
; CPU_MAP with MEMF_TILE (protected mode only) maps a tile: an LDT index that
; is reserved in every LDT, so that its selector can name memory of each
; LDT's own (eg, a shared library's data for each session, which the
; library's shared code names by that one selector; see ne_inst).  BX = 0
; reserves a new tile, at an index that's free in every LDT, and BX = a tile
; selector maps one that's reserved but not mapped in the active LDT; either
; way, AX returns the tile's selector, mapping DX:CX in the active LDT.  An
; LDT whose tile isn't mapped has a descriptor that can't be loaded or
; allocated (ACC_TILE).  CPU_UNMAP of a tile selector unmaps it in the
; active LDT, and once no LDT maps it, frees the tile.
;
MEMF_LDT	equ	01h	; LDT selector(s) (otherwise GDT)
MEMF_CODE	equ	02h	; code (execute/read), not data (read/write)
MEMF_NONE	equ	04h	; CPU_ALLOC only: no selector (AX = 0)
MEMF_CONFORM	equ	04h	; CPU_MAP and CPU_ALIAS only: conforming code
MEMF_RDONLY	equ	08h	; read-only data (or execute-only code)
MEMF_USER	equ	10h	; DPL 3, for programs (otherwise DPL 0)
MEMF_LOW	equ	20h	; CPU_ALLOC only: below 1Mb (eg, for real mode)
MEMF_SHARE	equ	20h	; CPU_ALIAS only: alias block DX's memory
MEMF_HIGH	equ	40h	; CPU_ALLOC only: from the top
MEMF_RING2	equ	40h	; CPU_ALIAS only: DPL 2 (non-conforming code)
MEMF_TILE	equ	40h	; CPU_MAP only: map tile BX (0 = a new one)
MEMF_AT		equ	80h	; CPU_ALLOC only: at address DX:CX
MEMF_REMAP	equ	80h	; CPU_MAP only: change selector ID BX
MEMF_GATE	equ	80h	; CPU_ALIAS only: call gate to BX:DX

;
; The vectors that are free for ring 3 programs to issue and hook.
;
R3_USERINT	equ	60h	; first of the user vectors
R3_USERMAX	equ	67h	; and the last

;
; Physical Memory Block (PMB)
;
; The 80386 driver's arena is a table of PMBs, in address order, describing
; all memory from address 0 to the end of extended memory; the last PMB has
; signature PMBSIG_LAST.  Unlike DOS MCBs, PMBs aren't stored in the memory
; they describe, so blocks need no header, and the arena can describe memory
; that isn't RAM (eg, adapter memory and ROMs).  Like an MCB, a PMB also has
; a block type (MCBTYPE_*) and a name, for MEM.  CPU_QUERY returns a PMB from
; either driver (the 8086 driver's describe its MCBs, and PMB_SEL is each
; block's segment).
;
; For debuggers that can't call CPU (eg, the PCjs Debugger's "d dos"
; command), the driver that stays stores the real-mode address of its arena
; in CPU_ARENA (see bios.inc): the 8086 driver's first MCB, or the 80286
; driver's PMB table, which is in the system area (a nonzero offset tells
; them apart, since an MCB's offset is always zero).
;
PMB		struc
PMB_SIG		db	?	; 00h: PMBSIG_NEXT or PMBSIG_LAST
PMB_TYPE	db	?	; 01h: PMBTYPE_*
PMB_OWNER	dw	?	; 02h: owner ID (see CPU_SETBLK), or 0
PMB_ADDR	dd	?	; 04h: physical address
PMB_LEN		dd	?	; 08h: length, in bytes
PMB_SEL		dw	?	; 0Ch: first selector, if any
PMB_NSEL	dw	?	; 0Eh: number of selectors
PMB_MCBTYPE	db	?	; 10h: MCBTYPE_*, or 0
PMB_FLAT	db	?	; 11h: nonzero for a flat machine's context
PMB_CODE	dw	?	; 12h: code alias (see CPU_ALIAS), or 0
PMB_V86		dw	?	; 14h: V86 machine's page # (see v86.inc), or 0
PMB_SHARE	dw	?	; 16h: block it shares (see MEMF_SHARE), or 0
PMB_NAME	db	8 dup(?); 18h: name of process (zero if none)
PMB		ends

PMBSIG_NEXT	equ	'M'
PMBSIG_LAST	equ	'Z'

PMBTYPE_FREE	equ	0	; free memory
PMBTYPE_USED	equ	1	; allocated with CPU_ALLOC
PMBTYPE_SYS	equ	2	; CPU system area (descriptor tables and PMBs)
PMBTYPE_RSVD	equ	3	; not RAM (eg, video memory and ROMs)
