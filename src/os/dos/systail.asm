;
; BASIC-DOS System Initialization Tail
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; This module is linked last, after the rest of sysinit (SYSINIT, SYSHELP, and
; DRVINIT), so that it holds only what sysinit still needs while it loads the
; SHELLs: by then, sysinit has given back everything before sysinit_tail
; (except its stack), so that loading a SHELL can use that memory too (eg, on
; a 64K machine).
;
	DOSPSP equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	8086.inc
	include	bios.inc
	include	devapi.inc
	include	dos.inc
	include	dosapi.inc
	include	cpu.inc

DOS	segment word public 'CODE'

	EXTBYTE	<def_drive,scb_locked,prog_user>
	EXTWORD	<scb_active,ivt_save,r3_stseg,mem_size>
	EXTLONG	<scb_table,clk_ptr>
	EXTNEAR	<dos_leave,int_enter,int_leave,next_con>

	ASSUME	CS:DOS, DS:DOS, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sysinit_tail
;
; For each SHELL definition, load the corresponding file into the next
; available SCB.  The first time through, CFG_SHELL is used as a fallback,
; so even if there are no SHELL definitions, at least one will be loaded.
;
; None of sysinit's code before this point will run again, so first we move
; our stack up to sysinit_tail and give back the memory below it (see
; init_free), so that the SHELLs can use that memory too.
;
; Inputs:
;	DS = our data (see sysinit_high)
;
; Outputs:
;	None (it starts the first session)
;
; Modifies:
;	Any
;
; Called by:
;	sysinit
;
DEFPROC	sysinit_tail,far
	mov	sp,offset sysinit_tail
	mov	ax,offset sysinit_tail - 200h
	call	init_free

	sub	sp,size SPB		; alloc SPB from the stack

	mov	es,[dos_seg]
	ASSUME	ES:DOS
;
; Lock the SCB until we're done: once a SHELL has been started, a yield in
; any DOS call we make (eg, a deferred yield on a full unlock) would switch to
; it, saving our stack in the active SCB, which could later resume it after
; we're gone.  Waits still end normally, since locked yields simply return.
;
	inc	es:[scb_locked]		; LOCK_SCB (see the end of sysinit)
	mov	al,es:[def_drive]
	mov	[boot_drive],al
	sub	dx,dx			; DX = SCB load count
	mov	bx,offset SHELL_FILE	; BX = default shell
si15:	mov	si,offset CFG_SHELL
	call	find_cfg		; look for "SHELL="
	jc	si16			; not found
	mov	bx,di
si16:	test	bx,bx			; do we still have a default?
	jnz	si16b			; yes
	jmp	si20			; no, done loading
;
; A SHELL whose file includes a drive (eg, "C:/COMMAND.COM") starts on that
; drive; otherwise, it starts on the boot drive (see init_scb).
;
si16b:	mov	es,[dos_seg]
	ASSUME	ES:DOS
	mov	al,[boot_drive]
	cmp	byte ptr [bx+1],':'	; does the SHELL specify a drive?
	jne	si16c			; no
	mov	al,[bx]
	and	al,0DFh			; upper-case the drive letter
	sub	al,'A'			; AL = drive #
si16c:	mov	es:[def_drive],al
;
; Note that during the LOAD process, the SCB is locked and active, so that
; the program file can be opened and read using the SCB's PSP.  It's unlocked
; when the load finishes, but it won't start running until after START is set.
;
	push	ss
	pop	es
	mov	di,sp			; ES:DI -> SPB on stack
	mov	ax,-1
	stosw				; SPB_ENVSEG <- -1
	xchg	ax,bx
	stosw				; SPB_CMDLINE._OFF <- BX
	mov	ax,ds
	stosw				; SPB_CMDLINE._OFF <- DS
	xchg	ax,bx			; AX = -1 again (aka SFH_NONE)
	stosb				; SPB_SFHIN  <- SFH_NONE
	stosb				; SPB_SFHOUT <- SFH_NONE
	stosb				; SPB_SFHERR <- SFH_NONE
	stosb				; SPB_SFHAUX <- SFH_NONE
	stosb				; SPB_SFHPRN <- SFH_NONE
	mov	bx,sp			; ES:BX -> SPB on stack
;
; Every SHELL has a console (see next_con), so skip the SHELL of a console
; that couldn't be opened (see si11).
;
	shr	[con_fails]._SEG,1
	rcr	[con_fails]._OFF,1
	jc	si17			; its console failed
	mov	si,ss:[bx].SPB_CMDLINE._OFF
	call	shell_env		; env_seg = its environment
	mov	cx,0FFh			; CL = invalid SCB # (for errors),
					; CH = no programs follow
	jc	si18
	push	dx
	mov	dx,[env_seg]		; DX = its environment (see scb_load)
	DOSUTIL	LOAD,0			; load specified SHELL into an SCB
	pop	dx
	jc	si18
	push	ax
	DOSUTIL	START			; CL = SCB # (from the LOAD call)
	pop	ax			; must be valid, so no error checking
	inc	dx
	test	ax,ax			; any program data to cache?
	jz	si17			; no
	mov	si,bx			; SI = its offset
	mov	bx,di			; BX = its segment (or selector)
	call	cache_free		; free the previous alias, if any
	cmp	es:[prog_user],0	; ring 3 programs?
	je	si16a			; no
;
; A ring 3 program's selectors are in its session's LDT, which isn't active
; while another session's SHELL loads (see scb_load), so cache_int21 needs a
; GDT alias of the data, which we make with the loaded session's LDT active
; (whose # is the session's; see init_scb).
;
	push	ax
	push	dx
	mov	al,cl			; AL = the loaded session's LDT #
	mov	dl,cl			; DL = its session #
	mov	ah,CPU_SETLDT
	call	far ptr DDINT_CPU	; make its LDT active
	sub	al,al			; AL = MEMF_* for a DPL 0 data alias
	mov	ah,CPU_ALIAS
	call	far ptr DDINT_CPU	; AX = an alias of the selector in BX
	pop	dx
	xchg	bx,ax			; BX = the alias (carry unchanged)
	pop	ax
	jnc	si16a
	sub	si,si			; no alias, so no cache
si16a:	mov	[cbCacheData],ax
	mov	[pCacheData]._OFF,si
	mov	[pCacheData]._SEG,bx

si17:	sub	bx,bx			; no default shell now
	jmp	si15

si18:	mov	si,sp			; SS:SI -> SPB
	mov	si,ss:[si].SPB_CMDLINE._OFF
;
; Print the error on the console of the session we tried to load (CL), if
; any; since there's no PSP yet, PRINTF would always use SFH 1 (ie, the first
; session's console), so we use HPRINTF with that session's SFHOUT instead.
;
	push	ax			; save error code
	mov	al,size SCB
	mul	cl
	push	es
	mov	es,[dos_seg]
	ASSUME	ES:DOS
	add	ax,es:[scb_table]._OFF
	xchg	bx,ax			; BX -> SCB
	mov	al,1			; default to SFH 1
	cmp	bx,es:[scb_table]._SEG	; valid SCB?
	jae	$+6			; no
	mov	al,es:[bx].SCB_SFHOUT	; (4 bytes)
	pop	es
	ASSUME	ES:NOTHING
	xchg	bx,ax			; BL = SFH
	pop	ax			; AX = error code
;
; The only ERR_BADFORMAT that loading a SHELL returns is load_command's
; "tail too long" error, which leaves the whole SHELL line intact, so show
; the start of it.
;
	cmp	ax,ERR_BADFORMAT	; SHELL line too long?
	jne	si19			; no
	ECCALL	DOS_UTL_HPRINTF,<"SHELL line too long: %.40s...">,<13,10>,ax,si
	jmp	si17
si19:	ECCALL	DOS_UTL_HPRINTF,<"Unable to load %s">,<13,10>,ax,si
	jmp	si17
;
; Although it may appear every SCB was started immediately after loading,
; nothing can ACTUALLY run until we obtain access to the CLOCK device and
; re-vector all the hardware interrupt handlers that drive our scheduler.
;
si20:	add	sp,size SPB		; free SPB on the stack
					; (somewhat moot, but let's stay tidy)
	call	env_free		; the last SHELL's environment, if any
	call	cache_free		; and the cache data's alias, if any
	mov	cx,dx			; CX = SCB load count
	lds	dx,[pCacheInt21]	; restore INT 21h vector
	mov	ax,(DOS_MSC_SETVEC SHL 8) OR 21h
	int	21h
	push	ss
	pop	ds

	test	cx,cx			; if no SCBs loaded, that's not good
	jnz	si20a
	mov	dx,offset HALTED+2	; (the errors were reported; see si18)
	jmp	fe1
si20a:
;
; Utility functions like SLEEP need access to the clock device, so we save
; its address in clk_ptr.  While we could open the device normally and obtain
; a system file handle, that would require the utility functions to use SFB
; interfaces (sfb_get, sfb_read, etc) with no benefit.
;
	mov	dx,offset CLK_DEVICE
	DOSUTIL	GETDEV
	jnc	$+5
	jmp	open_error
	mov	ds,[dos_seg]
	mov	[clk_ptr]._OFF,di
	mov	[clk_ptr]._SEG,es
;
; "Revector" DDINT_ENTER and DDINT_LEAVE to int_enter and int_leave.
;
	mov	ax,BIOS
	mov	es,ax
	ASSUME	ES:BIOS
	cli
	mov	di,offset DDINT_ENTER + DDINT_BIAS
	mov	ax,offset int_enter
	call	set_ddint
	mov	ax,offset int_leave
	call	set_ddint
	ASSUME	ES:NOTHING
;
; Now that every SHELL has been loaded, free the memory containing our code
; and stack (which CPU merges with the free block before it, if any).
; Interrupts are off, and nothing will allocate memory until we're gone.
;
	sub	ax,ax
	call	init_free
;
; Save the vectors that programs commonly hook directly (00h, 01h, 03h, 04h,
; 08h, 09h, 12h, 1Bh, 1Ch, 21h, and 2Fh), now that the drivers have hooked
; theirs (see psp_restvec).
;
	mov	si,offset ivt_save	; DS:SI -> vector #s and saved vectors
iv1:	lodsb				; AL = vector #
	test	al,al			; end of the list (-1)?
	js	iv2			; yes
	call	far ptr DDINT_GETVEC	; DX:CX = vector
	mov	[si]._OFF,cx
	mov	[si]._SEG,dx
	add	si,4
	jmp	iv1
iv2:
;
; Activate and start running the first session.  We must mimic scb_switch
; rather than calling it, because we're not switching SCBs (sysinit is not
; a session).
;
; The end of sysinit used to just turn on interrupts and spin, knowing that
; the first scb_yield would never return here, but that required us to also
; zero scb_active and include "null SCB" tests in scb_yield and scb_switch;
; this approach eliminates the need for those special tests.
;
; Interrupts are still off, so we can release our SCB lock (see si15) without
; scb_release; any deferred yield will occur on the session's next unlock.
;
	dec	[scb_locked]
	mov	bx,[scb_table]._OFF	; BX -> the first SCB
	mov	[scb_active],bx		; make it active (for consistency)
;
; With a ring 3 first program, make its session's LDT active and set its ring
; 0 stack now (as scb_switch would), since this first start doesn't go through
; scb_switch, and the processor needs the stack the moment the program's first
; interrupt arrives.  We use CPU directly, rather than near calls to r3_setldt
; and r3_sp0, which aren't in this block (see sysinit_high).
;
	cmp	[prog_user],0		; ring 3 programs?
	je	stt1			; no
	mov	al,[bx].SCB_LDT		; DS:BX -> the first SCB
	mov	dl,[bx].SCB_NUM
	push	ax
	mov	ah,CPU_SETLDT
	call	far ptr DDINT_CPU	; load the first session's LDT
	pop	ax
	mov	cx,[bx].SCB_SP0
	mov	dx,[r3_stseg]		; DX:CX = the session's ring 0 stack
	mov	ah,CPU_SETSTACK
	call	far ptr DDINT_CPU
stt1:	mov	ss,[bx].SCB_STACK._SEG
	mov	sp,[bx].SCB_STACK._OFF
	push	cs:[dos_code]		; (the kernel's code segment, not DS)
	mov	ax,offset dos_leave
	push	ax
	ret				; we let dos_leave turn interrupts on
ENDPROC	sysinit_tail

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fatal_error (print halt message and halt)
;
; Inputs:
;	None
;
; Outputs:
;	None (system halted)
;
	DEFLBL	fatal_error,near
	mov	dx,offset HALTED
fe1:	mov	ah,DOS_TTY_PRINT
	int	21h
	sti				; (so that a COM console can finish)
	jmp	$			; "halt"

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_ddint
;
; Stores a far jump to a kernel routine (eg, for DDINT_ENTER and DDINT_LEAVE).
;
; Inputs:
;	AX = offset of the target in the kernel (see dos_code)
;	ES:DI -> where to store a far jump to it
;
; Outputs:
;	ES:DI -> just past the far jump
;
; Modifies:
;	AX, DI
;
; Called by:
;	set_call5, sysinit, sysinit_tail
;
DEFPROC	set_ddint
	push	ax
	mov	al,OP_JMPF
	stosb
	pop	ax
	stosw
	mov	ax,cs:[dos_code]
	stosw
	ret
ENDPROC	set_ddint


;
; Initialization variables (these follow sysinit_tail, since they're used
; until we're done).
;
	DEFWORD	dos_seg
	DEFWORD	dos_code		; kernel's code segment (or selector)
	DEFWORD	cfg_data
	DEFWORD	cfg_size

	DEFPTR	pCacheInt21
	DEFPTR	pCacheData
	DEFWORD	cbCacheData
	DEFPTR	pCacheFile
	DEFPTR	pCacheActive
	DEFWORD	cbCacheActive

	DEFLONG	con_fails,0		; bits for consoles that failed
	DEFWORD	env_seg,0		; a SHELL's environment (see shell_env)
	DEFBYTE	boot_drive		; default drive for each SHELL

CFG_SHELL	db	6,"SHELL="
CLK_DEVICE	db	"CLOCK:",0
SHELL_FILE	db	"\BD\BIN\COMMAND.COM",0	; default SHELL file
HALTED		db	13,10,"System halted",13,10,'$'

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_cfg
;
; Search for length-prefixed string at CS:SI in CFG_FILE, and if found,
; set DI to 1st character after match.
;
; Inputs:
;	CS:SI -> length-prefixed string, followed by its default value
;
; Outputs:
;	Carry clear on success (DI -> 1st character after match)
;	Carry set on failure (AX = default value following string at SI)
;
; Modifies:
;	AX, SI, DI
;
; Called by:
;	open_dev, set_fault, sysinit, sysinit_tail
;
DEFPROC	find_cfg
	ASSUME	DS:NOTHING, ES:NOTHING
	push	bx
	push	cx
	push	es
	push	ss			; (our data; see sysinit_high)
	pop	es
	ASSUME	ES:DOS
	mov	bx,si
	mov	di,[cfg_data]		; DI points to CFG_FILE data
fc1:	lods	byte ptr cs:[si]	; 1st byte at CS:SI is length
	cbw
	xchg	cx,ax			; CX = length of string to find
	cli				; avoid 8086 string interrupt errata
	repe	cmps byte ptr cs:[si],es:[di]
	sti
	jne	fc2
	mov	es:[di-1],cl		; zap the CFG match to prevent reuse
	jmp	short fc9		; found it!
fc2:	add	si,cx			; move SI forward to the minimum value
	call	next_line
	jc	fc8			; ran out
	mov	si,bx
	jmp	fc1
fc8:	mov	ax,cs:[si]		; return the minimum value at SI
fc9:	pop	es
	ASSUME	ES:NOTHING
	pop	cx
	pop	bx
	ret
ENDPROC	find_cfg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; next_line
;
; Advances DI to the next line of CFG_FILE data.
;
; Inputs:
;	ES:DI -> current position in CFG_FILE data (ES = our data)
;
; Outputs:
;	Carry clear if there's another line (DI -> its 1st character)
;	Carry set if not
;
; Modifies:
;	AL, CX, DI
;
; Called by:
;	cnt_devices, find_cfg, load_devices, next_con, shell_env
;
DEFPROC	next_line
	ASSUME	DS:NOTHING, ES:DOS
	mov	cx,[cfg_data]
	add	cx,[cfg_size]
	sub	cx,di			; CX = bytes left to search
	jb	nl9			; ran out
	mov	al,0			; (CR and LF are now nulls)
	repne	scasb
	jne	nl8			; couldn't find another line
	repe	scasb			; skip any more nulls (eg, CR+LF)
	je	nl8			; ran out
	dec	di			; DI -> 1st character of next line
	clc
	ret
nl8:	stc
nl9:	ret
ENDPROC	next_line

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; shell_env
;
; Gives a SHELL the variables that BDCONF set before its line, which
; multi_cfg puts on the lines after it, as environment strings that start
; with "$" (eg, "$PATH=A:\"), in an environment block of their own (env_seg),
; after freeing the previous SHELL's.  The SHELL gets a copy of the block (see
; load_program), so it's freed when the next SHELL is loaded (or at si20).
;
; Inputs:
;	DS:SI -> the SHELL's program (on its SHELL line, or SHELL_FILE)
;	DS = ES = SS = our data (see sysinit_high)
;
; Outputs:
;	If successful, carry clear, env_seg = the block (zero if none)
;	If error, carry set, AX = error code
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	sysinit_tail
;
DEFPROC	shell_env
	ASSUME	DS:DOS, ES:DOS
	call	env_free
	cmp	si,offset SHELL_FILE	; the default SHELL?
	je	se9			; yes, so no variables (carry clear)
	mov	di,si
	call	next_line		; DI -> the line after the SHELL line
	mov	si,di			; SI -> its 1st variable, if any
se1:	jc	se2			; no more lines
	cmp	byte ptr [di],'$'	; another variable?
	jne	se2			; no
	call	next_line
	jmp	se1
se2:	mov	cx,di
	sub	cx,si			; CX = length of the variable lines
	jz	se9			; there are none (carry clear)
	push	bx
	mov	bx,cx
	add	bx,16			; (room for the final null)
	push	cx
	mov	cl,4
	shr	bx,cl			; BX = paras
	pop	cx
	mov	ax,(DOS_MEM_ALLOC SHL 8) OR MCBTYPE_EBLK OR MCBTYPE_HIGH
	int	21h			; AX = environment segment
	pop	bx
	jc	se9
	mov	[env_seg],ax
	push	es
	mov	es,ax
	ASSUME	ES:NOTHING
	sub	di,di			; ES:DI -> environment
;
; Copy the lines, dropping the "$" that starts each one (and the nulls of any
; empty lines), and end the environment with a null.
;
	mov	al,0
se3:	mov	ah,al			; AH = previous character
	lodsb
	test	ah,ah			; is AL the start of a line?
	jz	se4			; yes, so drop it
	stosb
se4:	loop	se3
	mov	al,0
	stosb				; (carry clear)
	pop	es
	ASSUME	ES:DOS
se9:	ret
ENDPROC	shell_env

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; env_free
;
; Frees the environment block that shell_env allocated, if any.
;
; Inputs:
;	DS = our data (see sysinit_high)
;
; Outputs:
;	env_seg = 0
;
; Modifies:
;	AX, CX
;
; Called by:
;	shell_env, sysinit_tail
;
DEFPROC	env_free
	ASSUME	DS:DOS, ES:NOTHING
	sub	cx,cx
	xchg	cx,[env_seg]		; CX = the block (and env_seg = 0)
	jcxz	ef9			; there isn't one
	push	es
	mov	es,cx
	mov	ah,DOS_MEM_FREE
	int	21h
	pop	es
ef9:	ret
ENDPROC	env_free

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; def_sessions
;
; Without a "SESSIONS=" line, there's a session for each console (one for
; each "SHELL=" line in CFG_FILE, or just one without any; see next_con), plus
; 4 for the filters of pipelines, unless the PIPE driver isn't loaded (eg,
; SKIP=PIPE), or only 1 with 64K of memory or less (enough for a pipeline
; like "DIR | MORE"), plus 4 more with more than 256K of memory (eg, for START
; and MEMTESTS), since each one costs only about 80 bytes of the kernel's block
; (plus a ring 0 stack at ring 3).
;
; Inputs:
;	DS = our data (see sysinit_high)
;
; Outputs:
;	AX = default number of sessions
;
; Modifies:
;	AX, DI
;
; Called by:
;	sysinit
;
DEFPROC	def_sessions
	ASSUME	DS:NOTHING, ES:NOTHING
	push	bx
	push	dx
	push	es
	sub	bx,bx
ds1:	call	next_con		; another SHELL line?
	inc	bx			; (carry unchanged)
	jnc	ds1			; yes
	dec	bx			; BX = number of SHELL lines
	jnz	ds3
	inc	bx			; but there's always one console
ds3:	mov	ax,BIOS
	mov	es,ax
	ASSUME	ES:BIOS
	les	di,[DD_LIST]
	ASSUME	ES:NOTHING
ds4:	cmp	di,-1			; end of device list?
	je	ds8			; yes, so PIPE isn't loaded
	cmp	word ptr es:[di].DDH_NAME,4950h
	jne	ds5			; it doesn't start with "PI"
	cmp	word ptr es:[di].DDH_NAME+2,4550h
	je	ds7			; and it continues with "PE"
ds5:	les	di,es:[di]		; on to the next device
	jmp	ds4
ds7:	inc	bx			; 1 for a pipeline's filter
	cmp	ds:[mem_size],64	; 64K or less?
	jbe	ds8a			; yes, so that's all
	add	bx,3			; no, so 3 more
ds8:	cmp	ds:[mem_size],256	; more than 256K of memory?
	jbe	ds8a			; no
	add	bx,4			; yes, so 4 more sessions
ds8a:	xchg	ax,bx			; AX = number of sessions
	cmp	ax,MAX_SESSIONS		; more than the limit?
	jbe	ds9			; no
	mov	ax,MAX_SESSIONS
ds9:	pop	es
	pop	dx
	pop	bx
	ret
ENDPROC	def_sessions

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cache_int21
;
; The sole purpose of this function is to intercept OPEN and READ requests
; that occur during our DOSUTIL LOAD operations, which we also know will be
; completely sequential (and therefore our caching logic can be very simple).
;
; This allows us to preload multiple copies of COMMAND.COM into memory without
; having to reread the file from disk every time.  Since we run on the caller's
; stack, we get our data segment (or selector) from init_data.
;
; Inputs:
;	AH = DOS function #
;
; Outputs:
;	Varies (function-specific)
;
; Modifies:
;	AX, DX (or what the function passed on modifies)
;
; Called by:
;	sysinit (installs it)
;
DEFPROC	cache_int21,FAR
	cmp	ah,DOS_HDL_OPEN
	jne	ci2

	push	ax
	push	cx
	push	si
	push	di
	push	es
	mov	si,dx
	DOSUTIL	STRLEN			; AX = length of string at DS:SI
	xchg	cx,ax			; CX = length
	les	di,[pCacheFile]		; ES:DI -> previous filename, if any
	sub	ax,ax			; AX = 0 (no active cache data)
	test	di,di			; is there a previous filename?
	jz	ci1			; no
	repe	cmpsb			; does previous filename match current?
	jne	ci1			; no
	mov	ax,[pCacheData]._OFF	; yes, init active cache data
ci1:	mov	es,cs:[init_data]
	ASSUME	ES:DOS
	mov	[pCacheActive]._OFF,ax
	mov	ax,[pCacheData]._SEG
	mov	[pCacheActive]._SEG,ax
	mov	ax,[cbCacheData]
	mov	[cbCacheActive],ax
	mov	[pCacheFile]._OFF,dx	; in any case, remember this filename
	mov	[pCacheFile]._SEG,ds
	pop	es
	ASSUME	ES:NOTHING
	pop	di
	pop	si
	pop	cx
	pop	ax
	jmp	ci9

ci2:	cmp	ah,DOS_HDL_SEEK
	jne	ci4
	cmp	[pCacheActive]._OFF,0	; is the cached file open?
	je	ci9			; no
;
; Only SEEK_BEG and SEEK_END are supported (with offsets in DX), since those
; are the only methods load_program uses.
;
	push	bx
	push	es
	mov	es,cs:[init_data]
	ASSUME	ES:DOS
	mov	bx,dx			; BX = offset
	sub	al,SEEK_END
	cmp	al,1			; carry set if SEEK_END
	sbb	ax,ax
	and	ax,[cbCacheData]
	add	bx,ax			; BX = new position
	mov	ax,[pCacheData]._OFF
	add	ax,bx
	mov	[pCacheActive]._OFF,ax
	mov	ax,[cbCacheData]
	sub	ax,bx
	mov	[cbCacheActive],ax
	xchg	ax,bx			; DX:AX = new position
	sub	dx,dx
	pop	es
	ASSUME	ES:NOTHING
	pop	bx
	jmp	short ci10		; (carry is clear)

ci4:	cmp	ah,DOS_HDL_READ
	jne	ci9

	push	cx
	push	si
	push	di
	push	ds
	push	es
	push	ds
	pop	es
	mov	di,dx			; ES:DI -> destination
	lds	si,[pCacheActive]	; DS:SI -> source data
	test	si,si			; does any source data exist?
	stc
	jz	ci8			; no
	mov	ax,cx			; AX = # bytes to copy
	cmp	ax,[cbCacheActive]	; do we have as much data as requested?
	jbe	ci3			; yes
	mov	ax,[cbCacheActive]	; no
ci3:	mov	cx,ax
	rep	movsb
	mov	es,cs:[init_data]
	ASSUME	ES:DOS
	sub	[cbCacheActive],ax
	add	[pCacheActive]._OFF,ax
	ASSERT	NC
	ASSUME	ES:NOTHING
ci8:	pop	es
	pop	ds
	pop	di
	pop	si
	pop	cx
	jnc	ci10

ci9:	pushf
	call	[pCacheInt21]
ci10:	ret	2
ENDPROC	cache_int21

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; open_error (print an open error and halt)
;
; Inputs:
;	AX = error code
;	DX -> device setting (eg, "COM2:9600,N,8,1")
;
	DEFLBL	open_error,near
	EPRINTF	<"Unable to open %s">,,ax,dx
	jmp	fatal_error

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cache_free (free the cache data's GDT alias, if any; see si16a)
;
; Outputs:
;	ES = DOS data segment (all other registers are preserved, since
;	the SHELL loop still needs AX, CX, and DX, which CPU_UNMAP changes)
;
	DEFLBL	cache_free,near
	mov	es,[dos_seg]
	cmp	es:[prog_user],0	; ring 3 programs (so an alias)?
	je	cf9			; no
	push	ax
	push	bx
	push	cx
	push	dx
	mov	bx,[pCacheData]._SEG
	test	bx,bx			; is there one yet?
	jz	cf8			; no
	sub	cx,cx			; CX = 0 (one selector)
	mov	ah,CPU_UNMAP
	call	far ptr DDINT_CPU	; free it
cf8:	pop	dx
	pop	cx
	pop	bx
	pop	ax
cf9:	ret

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; init_free
;
; Frees the block that move_init allocated, or with AX nonzero, gives back
; only the memory before offset AX (rounded down to a paragraph), by freeing
; it and claiming the rest again.  This runs in that block (SS = its data).
;
; Inputs:
;	AX = new offset of the start (or zero)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	sysinit_tail
;
DEFPROC	init_free
	push	ax
	mov	cx,cs:[init_addr].LW
	mov	dx,cs:[init_addr].HW
	mov	ah,CPU_FREE
	call	far ptr DDINT_CPU
	ASSERT	NC
	pop	ax
	test	ax,ax
	jz	if9
	and	al,0F0h
	sub	ax,cs:[init_base]	; AX = bytes to give back
	add	ss:[init_base],ax
	sub	ss:[init_len],ax
	add	ss:[init_addr].LW,ax
	adc	ss:[init_addr].HW,0
	mov	cx,ss:[init_addr].LW
	mov	dx,ss:[init_addr].HW
	sub	si,si
	mov	di,ss:[init_len]	; SI:DI = length
	mov	bx,MCBOWNER_SYSTEM
	mov	ax,(CPU_ALLOC SHL 8) OR MEMF_AT OR MEMF_NONE
	call	far ptr DDINT_CPU
	ASSERT	NC
if9:	ret
ENDPROC	init_free

	DEFWORD	init_base,0		; offset of the start of our block
	DEFWORD	init_len,0		; and its length
	DEFLONG	init_addr,0		; and its address
	DEFWORD	init_data,0		; and its data segment (or selector)

	DEFLBL	sysinit_end

DOS	ends

	end
