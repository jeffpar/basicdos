;
; BASIC-DOS Device Driver Initialization Code
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DISKIOCTL equ 1
	include	macros.inc
	include	8086.inc
	include	bios.inc
	include	disk.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	cpu.inc
	include	cdc.inc

DV_BUFLEN	equ	1024		; scratch buffer size (see DDPI_BUFPTR)
DV_SLACK	equ	32		; after DOS_FILE and CFG_FILE (see i9b)

DEV	segment para public 'CODE'

	EXTNEAR	<multi_cfg>
	EXTBYTE	<mc_end>

;
; Because this is the last module appended to DEV_FILE, we must include
; a fake device header, so that the BOOT code will stop looking for drivers.
; It must also be a DWORD, because the BOOT code assumes that our entry
; point is CS:0004.
;
	DEFWORD	EOD,-1
	db	OP_IRET,OP_NOP

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; devinit
;
; Device driver initialization: initializes each driver (with SKIP= and the
; chosen configuration's CFG_FILE lines applied), links the ones that remain,
; and then has CPU move DOS_FILE after them and "return" to it.
;
; Inputs:
;	DS = ES = 0
;	DI = end of drivers (which start at BIOS_END)
;	DS:SI -> boot BPB, followed by DEV_FILE, DOS_FILE, and CFG_FILE info
;	BX = offset of the boot code's read_file (in segment 0)
;
; Outputs:
;	None (we have CPU move DOS_FILE after the drivers and "return" to
;	it, in either mode; see i9)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP
;
; Called by:
;	part2 (in the boot sector, see boot.asm)
;
        ASSUME	CS:DEV, DS:NOTHING, ES:NOTHING, SS:NOTHING

DEFPROC	devinit,far
;
; Runtime driver ASSERTs (and DBGBRKs) execute INT 3s that we don't want to
; crash (the original IBM PC did NOT initialize all the low interrupt vectors),
; so install a temporary INT_BP handler; sysinit will initialize it properly.
;
	IFDEF	DEBUG
	mov	word ptr ds:[INT_BP*4]._OFF,offset devinit - 2
	mov	word ptr ds:[INT_BP*4]._SEG,cs
	ENDIF	; DEBUG
;
; Perform some preliminary BIOS data initialization; in particular, stubs for
; the DDINT_ENTER and DDINT_LEAVE entry points for hardware interrupt
; handlers, the DDINT_UTIL entry point for driver WAIT and ENDWAIT requests,
; and the DDINT_CPU, DDINT_GETVEC, and DDINT_SETVEC entry points, which CPU
; sets when it initializes (or switches to protected mode), before any other
; driver initializes and reads or writes an interrupt vector.
;
	push	ds
	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS
	mov	ax,(OP_RETF SHL 8) OR OP_STC
	mov	word ptr ds:[DDINT_ENTER],ax
	mov	byte ptr ds:[DDINT_LEAVE],OP_IRET
	mov	word ptr ds:[DDINT_UTIL],ax
	mov	word ptr ds:[DDINT_CPU],ax
	mov	word ptr ds:[DDINT_GETVEC],ax
	mov	word ptr ds:[DDINT_SETVEC],ax
	sub	ax,ax
	mov	[FDD_DEVICE]._SEG,ax	; no FDD driver yet
	mov	[CLOCK_DEVICE]._SEG,ax	; and no CLOCK driver yet
	mov	[FDD_UNITS],al
	mov	[HDD_UNITS],al		; and no HDD volumes yet
	mov	[CDD_UNITS],al		; and no CD-ROM drives yet
	mov	[HOT_KEY],al		; and no HOTKEY setting (see sysinit)
	mov	[DOS_CPU],al		; and not BASDOS32 yet (see pick_dos)
	pop	ds
	ASSUME	DS:NOTHING
	call	pc_boot			; boot PCBOOT.BIN instead, if asked
;
; To honor any "SKIP=" line, we need CFG_FILE now, so we load it just beyond
; this code, using the boot code's read_file function; once CPU is loaded,
; we copy it to the end of DOS_FILE (see chk_cpu), for sysinit.  Drivers also
; get the CFG_FILE data (see DDP_PTR below), which is empty if there's no
; CFG_FILE.
;
; The data is only the lines of the chosen configuration (see multi_cfg),
; which follow multi_cfg's copy of CFG_FILE, so we copy them to devinit_end,
; over multi_cfg.  That copy starts at mc_end, but we read the file at the
; next sector boundary first (see sec_align), and then move it down.
;
	push	di
	push	cs
	pop	es
	ASSUME	ES:DEV			; (read_file preserves ES)
	mov	es:[rd_addr],bx		; (see rd_file)
	mov	es:[dv_data],cs		; our data segment (see chk_cpu)
	mov	es:[dv_addr],di		; and our address (end of drivers)
	mov	di,offset devinit_end	; DI -> CFG_FILE data
	lea	bx,[si+BOOT_CFGFILE]	; BX -> CFG_FILE DIR info
	mov	es:[cfg_info],bx
	cmp	byte ptr [bx],0		; was CFG_FILE found?
	jne	d1			; no, so leave it empty
	mov	di,offset mc_end
	call	sec_align
	push	di
	call	rd_file			; ES:DI -> end of the file's data
	pop	si
	push	ds
	push	cs
	pop	ds
	mov	cx,di
	sub	cx,si			; CX = its length
	mov	di,offset mc_end
	rep	movsb
	call	multi_cfg		; DS:SI -> lines to keep, CX = length
	mov	di,offset devinit_end
	rep	movsb
	pop	ds
d1:	mov	byte ptr es:[di],0	; null-terminate the CFG_FILE data
	mov	ax,di
	sub	ax,offset devinit_end
	mov	es:[cfg_size],ax
	inc	di
	mov	si,offset devinit_end	; look for the first "SKIP=" line
	call	find_skip
	jc	d2
	mov	es:[skip_list],si	; CS:SI -> list of driver names
d2:	mov	es:[buf_off],di		; scratch buffer follows CFG_FILE data
	pop	di			; DI = end of drivers again
	push	ds
	pop	es
	ASSUME	ES:NOTHING
;
; Initialize each device driver.
;
	mov	si,offset BIOS_END + BIOS_DATA
					; DS:SI -> first driver
;
; Create a DDPI packet on the stack.
;
	sub	sp,DDP_MAXSIZE
	mov	bp,sp
	DBGINIT	STRUCT,[bp],DDP
	mov	word ptr [bp].DDP_LEN,size DDP
	mov	[bp].DDP_CMD,DDC_INIT
	mov	[bp].DDP_STATUS,0
	mov	[bp].DDP_PTR._OFF,offset devinit_end
	mov	[bp].DDP_PTR._SEG,cs	; DDP_PTR -> CFG_FILE data

i1:	cmp	si,di		; reached the end of drivers?
	jb	i2		; no
	jmp	i9		; yes
i2:	call	chk_cpu		; claim our memory once CPU is loaded
	mov	[bp].DDPI_END._OFF,0
;
; Memory beyond the end of this code (and our copy of CFG_FILE) is free until
; we return, so it serves as a scratch buffer for any driver that needs one
; (eg, to read a hard disk's MBR).  Note that the end of all the drivers (DI)
; is where this code begins.
;
	mov	cx,cs:[buf_off]
	mov	[bp].DDPI_BUFPTR._OFF,cx
	push	cs:[dv_data]
	pop	[bp].DDPI_BUFPTR._SEG
;
; A driver that's skipped gets no selectors; any other gets a code selector
; and a data selector (or its segment), which fit_sels fits to whatever the
; driver keeps (or frees, if it keeps nothing) when its INIT returns.
;
	call	chk_skip	; is this driver on the SKIP list?
	mov	ax,0
	cwd			; AX = DX = 0 (no selectors)
	jc	i2s		; yes (and DDPI_END is zero)
	call	get_sels	; AX = code selector, DX = data selector
	mov	[si].DDH_DATA,dx	; the driver's data segment/selector
	mov	[bp].DDPI_END._SEG,dx
i2s:	push	dx		; save the data selector
	push	ax		; and the code selector (or segment)
	mov	dx,[si]		; DX = original size of this driver
	test	ax,ax		; was it skipped?
	jz	i2a		; yes
	push	ss
	pop	es
	ASSUME	ES:NOTHING
	mov	bx,bp		; ES:BX -> packet
	push	[si].DDH_REQUEST
;
; Just as in dev_request, we no longer force drivers to preserve all registers.
;
	push	dx
	push	si
	push	di
	push	bp
	push	ds
	DEFLBL	dv_init,near	; (a breakpoint here precedes each INIT)
	call	dword ptr [bp-6]; far call to DDH_REQUEST

	pop	ds
	pop	bp
	pop	di
	pop	si
	pop	dx
	pop	ax		; toss DDH_REQUEST address

i2a:	mov	bx,[bp].DDPI_END._OFF
	add	bx,15
	and	bx,0FFF0h
;
; Whereas SI was the original (paragraph-aligned) address of the driver,
; and SI+DX was the end of the driver, SI+BX is the new end of driver. So,
; if DX == BX, there's nothing to move; otherwise, we have CPU move
; everything from SI+DX through DI to SI+BX (CPU_MOVE handles overlap, in
; case the driver *increased* its footprint), and update DX and DI (new end
; of drivers).
;
	cmp	dx,bx
	je	i4
	push	bx
	mov	es,cs:[dv_data]
	ASSUME	ES:DEV
	lea	ax,[si+bx]
	mov	es:[mv_pkt].MV_DST.LW,ax
	add	dx,si
	mov	es:[mv_pkt].MV_SRC.LW,dx
	sub	di,dx
	mov	es:[mv_pkt].MV_LEN.LW,di
	add	di,ax			; DI = new end of drivers
	mov	bx,offset mv_pkt	; ES:BX -> MOVEPKT
	mov	ah,CPU_MOVE
	call	far ptr DDINT_CPU
	ASSUME	ES:NOTHING
	jnc	i3
;
; If CPU isn't loaded yet, the first driver (the 80386 CPU) just unloaded
; itself, and the 8086 CPU is next, so we move the drivers down ourselves;
; this is the only memory we move without CPU.
;
	push	si
	push	di
	mov	si,cs:[mv_pkt].MV_SRC.LW
	mov	di,cs:[mv_pkt].MV_DST.LW
	mov	cx,cs:[mv_pkt].MV_LEN.LW
	push	ds
	pop	es
	rep	movsb			; (moving down, so forward is fine)
	pop	di
	pop	si
i3:	pop	bx
	mov	dx,bx

i4:	pop	ax		; recover the driver's code selector
	pop	bx		; and its data selector
	call	fit_sels
	test	dx,dx
	jz	i8		; jump if driver not required
	mov	cx,BIOS
	mov	es,cx
	ASSUME	ES:BIOS
	sub	cx,cx		; AX:CX -> driver header
;
; If this is the FDD driver (ie, the first block device), then we need to
; extract DDPI_UNITS from the request packet and update FDD_UNITS and
; FDD_DEVICE in the BIOS segment.  Similarly, the HDD driver (ie, the next
; block device) updates HDD_UNITS and HDD_SEG, and the CDD driver (the last,
; whose name starts with "CD") updates CDD_UNITS and CDD_SEG, even if the HDD
; driver isn't needed (sysinit's drive numbers are the same either way, and
; SYSINFO's CD-ROM drive comes from CDD_UNITS; see scb_query).
;
	test	[si].DDH_ATTR,DDATTR_CHAR
	jnz	i7
	push	ax
	cmp	[FDD_DEVICE]._SEG,0	; FDD driver already found?
	jne	i5			; yes
	mov	[FDD_DEVICE]._OFF,cx
	mov	[FDD_DEVICE]._SEG,ax
	mov	al,[bp].DDPI_UNITS
	mov	[FDD_UNITS],al
	call	tmp_ddbuf
	jmp	short i6
i5:	cmp	word ptr [si].DDH_NAME,'DC'	; the CDD driver ("CD...")?
	je	i5a			; yes
	mov	[HDD_SEG],ax
	mov	al,[bp].DDPI_UNITS
	mov	[HDD_UNITS],al
	jmp	short i6
i5a:	mov	[CDD_SEG],ax
	mov	al,[bp].DDPI_UNITS
	mov	[CDD_UNITS],al
i6:	pop	ax
;
; Link the driver into the chain.  I originally chained them in reverse:
;
;	xchg	[DD_LIST]._OFF,cx
;	mov	[si].DDH_NEXT_OFF,cx
;	xchg	[DD_LIST]._SEG,ax
;	mov	[si].DDH_NEXT_SEG,ax
;
; because it's simpler, but later decided to keep the list in memory order.
;
i7:	test	[si].DDH_ATTR,DDATTR_CLOCK
	jz	i7c
	mov	[CLOCK_DEVICE]._OFF,cx	; record the CLOCK driver (see CLKX)
	mov	[CLOCK_DEVICE]._SEG,ax
i7c:	push	di
	lea	di,[DD_LIST]
i7a:	cmp	es:[di].DDH_NEXT_OFF,-1
	je	i7b
	les	di,es:[di]
	mov	es,es:[di].DDH_DATA	; (so that we can update the link)
	jmp	i7a
i7b:	mov	es:[di].DDH_NEXT_OFF,cx
	mov	es:[di].DDH_NEXT_SEG,ax
	mov	[si].DDH_NEXT_OFF,-1
	pop	di

i8:	add	si,dx		; SI -> next driver, after adding original size
	jmp	i1

i9:	add	sp,DDP_MAXSIZE
;
; Every driver is initialized, and they end at DI.  We shrink the drivers'
; block to fit them, and in real mode, where chk_cpu doesn't load DOS_FILE
; (so that drivers that unloaded or shrank are gone first, which matters with
; little memory, eg, 64K), we move down to the end of the drivers and load it
; now (see dv_down and load_dos).  Then we free our own block and the block
; we loaded DOS_FILE into, and allocate DOS_FILE's new home, which is the
; first free block, right after the drivers.
;
; In protected mode, FDD's buffer goes right after the drivers, now that they
; can't grow, in place of our own code (nothing uses the buffer until DOS_FILE
; does), so we free our own block first.  The buffer is a block that FDD owns,
; and DOS_FILE's new home, which follows it, must start in the first 64K, too,
; so if there isn't room for all of the buffer, it holds fewer sectors (which
; only makes diskettes slower).
;
; That home overlaps our block, and the 8086 CPU puts a free MCB at the end of
; it, so the block must reach devinit_end at least, or that MCB could land on
; code or data we still need.  We allocate that much first, to learn the
; block's address, and then lengthen it to hold DOS_FILE (see i9b).
;
	push	di
	mov	cx,cs:[drv_addr]
	sub	di,cx			; DI = length of the drivers
	mov	ah,CPU_REALLOC
	call	cpu_blk
	pop	di
	cmp	cs:[dos_end],0		; did chk_cpu load DOS_FILE?
	je	i9r			; no
	call	dv_free			; yes (protected mode)
	mov	ax,16
	push	ax			; (any length will do; see i9b)
	mov	bx,cs:[fdd_buf]
	test	bx,bx			; is there an FDD driver?
	jz	i9a			; no
	add	bx,cs:[fdd_addr]	; DS:BX -> its FDDBUF
	mov	cx,di			; CX = end of the drivers
	mov	ax,-16
	sub	ax,cx
	shr	ah,1			; AH = # sectors there's room for
	cmp	ah,[bx].FB_SECS		; enough?
	jae	i9p			; yes
	mov	[bx].FB_SECS,ah		; no
i9p:	call	set_ddbuf		; BX = FDD's data selector, DI = length
	sub	dx,dx			; DX:CX = address
	sub	si,si			; SI:DI = length
	mov	ax,(CPU_ALLOC SHL 8) OR MEMF_AT OR MEMF_NONE
	call	cpu_chk
	jmp	short i9a
i9r:	push	di
	call	dv_down			; no (real mode), so load it now
	call	load_dos
	pop	di			; DI = end of the drivers again
	mov	ax,cs:[dv_addr]
	add	ax,offset devinit_end
	sub	ax,di
	push	ax			; AX = length through devinit_end
	call	dv_free
i9a:	mov	cx,cs:[dos_pkt].MV_SRC.LW
	mov	dx,cs:[dos_pkt].MV_SRC.HW
	mov	ah,CPU_FREE
	call	cpu_chk
	pop	di			; DI = length (from above)
	mov	ax,(CPU_ALLOC SHL 8) OR MEMF_LOW OR MEMF_NONE
	call	cpu_blk			; DX:CX = address (in the first 64K)
;
; With little memory (eg, 64K), DOS_FILE's new home overlaps the block we
; loaded it into, and a free MCB at the end of its home would land inside the
; data we're about to move, and be moved with it.  So if the two overlap (or
; nearly do), the home extends past the end of that data instead, where the
; MCB lands in the slack that chk_cpu left; sysinit resizes the block before
; it needs the memory (see dos_size).
;
	mov	bx,cs:[dos_pkt].MV_LEN.LW
	mov	ax,cs:[dos_pkt].MV_SRC.LW
	mov	dx,cs:[dos_pkt].MV_SRC.HW
	sub	ax,cx
	sbb	dx,0			; DX:AX = how far DOS_FILE moves
	jnz	i9b			; too far to overlap
	lea	si,[bx+DV_SLACK]
	cmp	ax,si			; does the MCB land before the data?
	jae	i9b			; yes
	add	bx,ax			; no, so BX = length through the data
i9b:	cmp	bx,di			; is the block long enough already?
	jbe	i9c			; yes
	mov	di,bx
	push	cx
	mov	ah,CPU_REALLOC
	call	cpu_blk
	pop	cx			; CX = address of the block again
i9c:	mov	es,cs:[dv_data]
	ASSUME	ES:DEV
	mov	es:[dos_pkt].MV_DST.LW,cx
	mov	si,cx
	push	si			; address of DOS_FILE
	call	get_sels		; AX = code selector, DX = data
;
; Then we push sysinit's inputs (see sysinit, which also gets DOS_FILE's
; address, pushed above) and its entry point, and jump to CPU_MOVE, so that
; CPU moves DOS_FILE (over this code) and "returns" to it.
;
	mov	bx,cs:[cfg_info]
	sub	bx,BOOT_CFGFILE
	push	bx			; offset of the BPB
	push	cs:[cfg_size]		; size of CFG_FILE data
	push	dx			; DOS_FILE's data selector
	push	cs:[dos_end]		; offset of CFG_FILE data
	push	ax
	mov	ax,2			; (skip DOS_FILE's fake INT 20h)
	push	ax			; far "return" address -> DOS_FILE
	mov	bx,offset dos_pkt	; ES:BX -> MOVEPKT
	mov	ah,CPU_MOVE
	DEFLBL	dv_jump,near		; (a breakpoint here precedes sysinit)
	jmp	far ptr DDINT_CPU
ENDPROC	devinit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pc_boot
;
; If ESC was pressed at a hard disk's boot message (the boot code saves it in
; BOOT_KEY only then), and the root directory of the boot volume has a
; PCBOOT.BIN file whose first sector ends with a boot signature (eg, the
; volume's original boot sector, which SYS /D saves), we copy that sector to
; BOOT_SECTOR and jump to it, with DL = the boot drive, as if the ROM had
; loaded it.  BOOT_KEY is cleared first, since sysinit (which normally clears
; it) won't run.
;
; The sector is read into the buffer that CFG_FILE is read into later, rather
; than into BOOT_SECTOR, where the drivers are, since we still need them if
; we return.  devinit calls this once DDINT_ENTER's stub is set (which
; boot_call relies on), and before anything else changes.
;
; Inputs:
;	DS = ES = 0
;	DS:SI -> boot BPB
;
; Outputs:
;	None (it returns only if there's no PCBOOT.BIN to boot)
;
; Modifies:
;	AX, CX, DX, BP
;
; Called by:
;	devinit
;
DEFPROC	pc_boot
	cmp	byte ptr ds:[BOOT_KEY+BIOS_DATA],CHR_ESCAPE
	jne	pb9			; ESC wasn't pressed
	push	bx
	push	di
	push	es
	push	cs
	pop	es
	ASSUME	ES:DEV
	mov	bx,offset pcb_file
	mov	di,offset mc_end	; ES:DI -> buffer
	call	find_root		; ES:DI -> DIRENT
	jc	pb8
	mov	ax,es:[di].DIR_CLN	; AX = PCBOOT.BIN's first cluster
	lea	bp,[si+BOOT_GETLBA]
	call	boot_call		; DX:AX = LBA (or carry, if no cluster)
	jc	pb8
	mov	di,offset mc_end
	lea	bp,[si+BOOT_RDSECT]
	call	boot_call		; read PCBOOT.BIN's first sector
	jc	pb8
	cmp	word ptr es:[di+510],0AA55h
	jne	pb8			; it has no boot signature
	sub	ax,ax
	mov	ds:[BOOT_KEY+BIOS_DATA],ax
	mov	al,ds:[CRT_MODE+BIOS_DATA]
	int	INT_VIDEO		; AH = 00h (SET MODE) clears the screen
	mov	dl,[si].BPB_DRIVE	; DL = boot drive
	push	ds
	pop	es
	ASSUME	ES:NOTHING
	push	cs
	pop	ds
	mov	si,di			; DS:SI -> PCBOOT.BIN's first sector
	mov	di,BOOT_SECTOR		; ES:DI -> BOOT_SECTOR
	push	es
	push	di			; far "return" address -> BOOT_SECTOR
	mov	cx,256
	rep	movsw
	push	es
	pop	ds			; DS = ES = 0
	db	OP_RETF			; "jump" to the sector
pb8:	pop	es
	pop	di
	pop	bx
pb9:	ret
ENDPROC	pc_boot

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_root
;
; Finds a file in the boot volume's root directory.
;
; Inputs:
;	CS:BX -> name (as in a DIRENT)
;	DS:SI -> boot BPB
;	ES:DI -> sector buffer
;
; Outputs:
;	If found, carry clear, ES:DI -> DIRENT (in the buffer)
;	Otherwise, carry set
;
; Modifies:
;	AX, CX, DX, BP, DI
;
; Called by:
;	pc_boot, pick_dos
;
DEFPROC	find_root
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	dx,[si].BPB_LBAROOT	; DX = root directory LBA
fr1:	cmp	dx,[si].BPB_LBADATA	; past the end of the root directory?
	cmc
	jc	fr9			; yes
	mov	ax,dx
	lea	bp,[si+BOOT_RDSECT]
	push	dx
	cwd				; DX:AX = LBA (always below 32K)
	call	boot_call		; read the root directory sector
	pop	dx
	jc	fr9
	inc	dx			; DX = next LBA
	mov	ax,512 / size DIRENT	; AX = # DIRENTs
fr2:	cmp	byte ptr es:[di],0	; end of the directory?
	stc
	je	fr9			; yes
	push	si
	push	di
	mov	si,bx
	mov	cx,size DIR_NAME
	repe	cmps byte ptr cs:[si],es:[di]
	pop	di
	pop	si
	je	fr9			; found it (and carry is clear)
	add	di,size DIRENT
	dec	ax
	jnz	fr2
	sub	di,512
	jmp	fr1
fr9:	ret
ENDPROC	find_root

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pick_dos
;
; On an 80386 (or better), if the boot volume's root directory has a
; BASDOS32.COM, we load it instead of BASDOS.COM, by replacing DOS_FILE's DIR
; info, and set DOS_CPU, so that the HDD driver knows that the kernel supports
; large volumes.  A FAT32 volume's boot code always finds BASDOS32.COM (it
; doesn't look for BASDOS.COM), so its DIR info is already there.
;
; Inputs:
;	DS = 0, ES = DEV
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	chk_cpu
;
DEFPROC	pick_dos
	ASSUMES	<DS,NOTHING>,<ES,DEV>
	cmp	ds:[CPU_HWTYPE+BIOS_DATA],CPUTYPE_80386
	jb	pd9			; not an 80386
	push	si
	push	di
	push	bp
	mov	si,es:[cfg_info]
	sub	si,BOOT_CFGFILE		; DS:SI -> BPB
	cmp	[si].BPB_FATSECS,0	; is it a FAT32 volume?
	je	pd7			; yes
	mov	bx,offset dos_file32
	mov	di,es:[buf_off]
	call	sec_align		; ES:DI -> scratch buffer
	call	find_root		; ES:DI -> DIRENT
	jc	pd8			; there's no BASDOS32.COM
	mov	bx,es:[cfg_info]
	sub	bx,size DIR_NAME	; DS:BX -> DOS_FILE DIR info
	mov	ax,es:[di].DIR_CLN
	mov	[bx+2],ax
	mov	ax,es:[di].DIR_SIZE.LW
	mov	[bx+4],ax
	mov	ax,es:[di].DIR_SIZE.HW
	mov	[bx+6],ax
pd7:	mov	ds:[DOS_CPU+BIOS_DATA],CPUTYPE_80386
pd8:	pop	bp
	pop	di
	pop	si
pd9:	ret
ENDPROC	pick_dos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_cpu
;
; Once CPU has initialized, it manages all memory, so we claim what we're
; using: a block for the drivers that remain (SI through DI), and a block for
; our code, CFG_FILE data, and scratch buffer.  Then, if protected mode is
; available, we load DOS_FILE while we're still in real mode and can use the
; boot code's read_file (see load_dos); otherwise, i9 loads it, once the
; drivers that unloaded or shrank have made room.
;
; Either way, the first driver has unloaded itself or shrunk, moving the
; drivers after it down, so we move, too, to the end of the drivers, plus a
; paragraph for our MCB and room for the CDD driver to grow by a sector (see
; ddcdd_init), since the drivers before it may not have shrunk by that much;
; the room is part of the drivers' block, which i9 fits to them.  Our new
; address must be in the first 64K (tools/misc/chkdev.js checks that).
;
; Finally, if protected mode is available, we switch to it for good (see
; CPU_PMODE): our CS, DS, ES, and SS become selectors, and we give the link to
; each driver initialized so far (ie, CPU) one, too; the rest get selectors
; as they're initialized (see get_sels).  In real mode, they're relinked the
; same way, with their own segments.
;
; Inputs:
;	DS = ES = SS = the first 64K
;	DS:SI -> next driver, DI = end of drivers
;	SS:BP -> DDPI
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, ES
;
; Called by:
;	devinit
;
DEFPROC	chk_cpu
	cmp	cs:[drv_addr],0		; did we claim our memory already?
	jne	cu0			; yes
	mov	ah,CPU_GETINFO
	call	far ptr DDINT_CPU	; AH = CPUF_* flags
	jnc	cu1			; CPU is loaded
cu0:	ret
cu1:	push	si
	push	di
	push	ax
	push	bp
	push	cs
	pop	es
	ASSUME	ES:DEV
	mov	es:[drv_addr],si
	push	ax
	call	pick_dos		; BASDOS.COM or BASDOS32.COM?
	pop	ax
	add	di,CD_SECBYTES
	call	dv_move			; (and continue with the copy)
	mov	[bp].DDP_PTR._SEG,cs	; (protected mode replaces it)
	mov	cx,si
	sub	di,si			; DI = length of the drivers left
	call	claim
	mov	cx,es:[dv_addr]
	mov	di,es:[buf_off]
	add	di,DV_BUFLEN		; DI = length of our block
	call	claim
	pop	bp
	pop	ax			; AH = CPUF_* flags
	test	ah,CPUF_PMOK		; is protected mode available?
	jz	cu5			; no (so i9 loads DOS_FILE)
	push	bp
	call	load_dos
	pop	bp
	push	ds
	pop	es
	ASSUME	ES:NOTHING
	mov	ah,CPU_PMODE
	call	far ptr DDINT_CPU	; AX = data selector for our CS
;
; The 80386 CPU stays only if it can switch to protected mode, and it fills
; DDINT_GETVEC and DDINT_SETVEC only when it does, so a failure is fatal.
;
	jc	$			; halt
	mov	es,ax
	ASSUME	ES:DEV
	mov	es:[dv_data],ax
	mov	[bp].DDP_PTR._SEG,ax	; DDP_PTR -> CFG_FILE data
;
; The only driver initialized so far is CPU (see get_sels), so we relink it.
;
cu5:	mov	si,offset BIOS_END + BIOS_DATA
	call	get_sels		; AX = code selector, DX = data
	mov	[si].DDH_DATA,dx
	mov	bx,dx
	mov	dx,cs:[drv_addr]
	sub	dx,si			; DX = length of CPU (ie, up to us)
	call	fit_sels
	mov	dx,BIOS
	mov	es,dx
	ASSUME	ES:BIOS
	mov	es:[DD_LIST]._SEG,ax
	pop	di
	pop	si
	ret
ENDPROC	chk_cpu

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dv_move
;
; Moves our code and CFG_FILE data to DI + 16 (the 8086 CPU puts our MCB
; at DI) and continues with the copy, which has our new address.  The copy can
; overlap this code, so CPU_MOVE returns to the copy, not here.
;
; Inputs:
;	DI = end of the drivers
;	ES = DEV
;
; Outputs:
;	CS = DEV = our new address
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	chk_cpu, dv_down
;
	ASSUME	CS:DEV, DS:NOTHING, ES:DEV, SS:NOTHING
DEFPROC	dv_move
	mov	cx,es:[dv_addr]
	mov	es:[mv_pkt].MV_SRC.LW,cx
	lea	cx,[di+16]
	mov	es:[mv_pkt].MV_DST.LW,cx
	mov	es:[dv_addr],cx		; (the copy has our new address)
	mov	cx,es:[buf_off]		; CX = our code and CFG_FILE length
	mov	es:[mv_pkt].MV_LEN.LW,cx
	mov	ax,es:[dv_addr]
	mov	cl,4
	shr	ax,cl
	push	ax
	mov	ax,offset dvm1
	push	ax			; far "return" address -> the copy
	mov	bx,offset mv_pkt	; ES:BX -> MOVEPKT
	mov	ah,CPU_MOVE
	jmp	far ptr DDINT_CPU
dvm1:	push	cs
	pop	es
	mov	es:[dv_data],cs
	ret
ENDPROC	dv_move

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dv_down
;
; Does what dv_move does, for i9, in real mode, once the drivers' block fits
; them: it frees our block first, and then claims the new one (with the
; scratch buffer), so that DOS_FILE's block can start that much lower (see
; load_dos).
;
; Inputs:
;	DI = end of the drivers
;
; Outputs:
;	CS = ES = DEV = our new address
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	devinit
;
	ASSUME	CS:DEV, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	dv_down
	push	di
	call	dv_free
	pop	di
	push	cs
	pop	es
	ASSUME	ES:DEV
	call	dv_move
	mov	cx,es:[dv_addr]
	mov	di,es:[buf_off]
	add	di,DV_BUFLEN		; DI = length of our block
	jmp	claim
ENDPROC	dv_down

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dv_free
;
; Frees our own block (we can still run in it until something else uses it).
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	devinit, dv_down
;
DEFPROC	dv_free
	mov	cx,cs:[dv_addr]
	mov	ah,CPU_FREE
	jmp	cpu_blk
ENDPROC	dv_free

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tmp_ddbuf
;
; In protected mode, FDD's buffer will follow the last driver (see i9), but
; the HDD driver needs a sector of it to read MBRs, so until then, FDD uses
; the last sector of the room that chk_cpu left for the drivers to grow (only
; CDD needs that room, and it doesn't use the buffer).
;
; Inputs:
;	DS:SI -> FDD driver (DS = the first 64K)
;	SS:BP -> DDPI, with the offset of the driver's FDDBUF in DDP_CONTEXT
;
; Outputs:
;	In protected mode, fdd_addr and fdd_buf set (see set_ddbuf)
;
; Modifies:
;	AX, BX
;
; Called by:
;	devinit
;
	ASSUME	CS:DEV, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	tmp_ddbuf
	mov	bx,[bp].DDP_CONTEXT
	cmp	[si+bx].FB_SECS,0	; protected mode?
	je	tb9			; no
	push	cx
	push	dx
	push	di
	push	es
	mov	es,cs:[dv_data]
	ASSUME	ES:DEV
	mov	es:[fdd_addr],si
	mov	es:[fdd_buf],bx
	mov	cx,es:[dv_addr]
	sub	cx,16 + 512
	call	set_ddbuf
	pop	es
	ASSUME	ES:NOTHING
	pop	di
	pop	dx
	pop	cx
tb9:	ret
ENDPROC	tmp_ddbuf

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_ddbuf
;
; Tells the FDD driver where its buffer is, in protected mode: the driver
; addresses the buffer with its own data selector, so we also change that
; selector's length to include the buffer.
;
; Inputs:
;	CX = address of the buffer
;	DS = the first 64K
;	fdd_addr and fdd_buf set
;
; Outputs:
;	BX = FDD's data selector, DI = length of the buffer
;
; Modifies:
;	AX, BX, DX, DI
;
; Called by:
;	devinit, tmp_ddbuf
;
DEFPROC	set_ddbuf
	push	si
	mov	si,cs:[fdd_addr]
	mov	bx,cs:[fdd_buf]
	mov	di,cx
	sub	di,si			; DI = buffer's offset in the driver
	mov	[si+bx].FB_PTR._OFF,di
	mov	ah,[si+bx].FB_SECS
	mov	al,0
	shl	ax,1			; AX = length of the buffer
	push	cx
	push	ax
	add	di,ax			; DI = new length for the selector
	mov	bx,[si].DDH_DATA
	sub	si,si			; SI:DI = length
	mov	ah,CPU_SETLIM
	call	cpu_chk
	pop	di
	pop	cx
	pop	si
	ret
ENDPROC	set_ddbuf

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_dos
;
; Loads DOS_FILE into a block at the top of conventional memory with the boot
; code's read_file (so we must still be in real mode), followed by a copy of
; the CFG_FILE data, for sysinit (see i9): chk_cpu calls it if protected mode
; is available (before switching to it), and i9 otherwise.
;
; Inputs:
;	DS = the first 64K (the boot code's segment), ES = DEV
;
; Outputs:
;	dos_pkt's source and length, and dos_end (nonzero), set
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP, ES
;
; Called by:
;	chk_cpu, devinit
;
	ASSUME	CS:DEV, DS:NOTHING, ES:DEV, SS:NOTHING
DEFPROC	load_dos
	mov	si,es:[cfg_info]
	lea	bx,[si-(size DIR_NAME)]	; DS:BX -> DOS_FILE DIR info
	sub	si,BOOT_CFGFILE		; DS:SI -> BPB
	mov	di,[bx+4]
	add	di,511
	and	di,not 511		; DI = DOS_FILE size, in whole sectors
	add	di,es:[cfg_size]	; plus CFG_FILE data
;
; The block also has room for a free MCB (see i9b), and its length is a whole
; number of sectors, so that it starts at a sector boundary below the top of
; memory, and no sector that read_file reads into it crosses a 64K boundary,
; which the ROM can't do (eg, with 80K or 144K of memory).
;
	add	di,DV_SLACK + 511
	and	di,not 511
	push	bx
	push	si
	sub	si,si			; SI:DI = length
	mov	bx,MCBOWNER_SYSTEM
	mov	ax,(CPU_ALLOC SHL 8) OR MEMF_LOW OR MEMF_HIGH
	call	cpu_chk			; AX = segment, DX:CX = address
	mov	es:[dos_pkt].MV_SRC.LW,cx
	mov	es:[dos_pkt].MV_SRC.HW,dx
	pop	si
	pop	bx
	mov	es,ax
	ASSUME	ES:NOTHING
	sub	di,di			; ES:DI -> DOS_FILE's block
	call	rd_file			; ES:DI -> end of DOS_FILE
	mov	dx,di
	mov	si,offset devinit_end
	mov	cx,cs:[cfg_size]
	push	ds
	push	cs
	pop	ds
	rep	movsb			; copy CFG_FILE data after it
	pop	ds
	push	cs
	pop	es
	ASSUME	ES:DEV
	mov	es:[dos_end],dx
	mov	es:[dos_pkt].MV_LEN.LW,di
	ret
ENDPROC	load_dos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_sels
;
; Returns a code selector and a data selector (with 64K limits) for a driver
; (or DOS_FILE) at the given address, from CPU (see CPU_MAP and CPU_ALIAS);
; in real mode, they're its segment.  Until CPU is loaded, the only driver
; is CPU itself, at BIOS_END, so we return its segment.
;
; Inputs:
;	SI = address (a multiple of 16, in the first 64K)
;
; Outputs:
;	AX = code selector (or segment), DX = data selector (or segment)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	chk_cpu, devinit
;
DEFPROC	get_sels
	mov	ax,(BIOS_END - RS232_BASE + BIOS_DATA) SHR 4
	mov	dx,ax
	cmp	cs:[drv_addr],0		; is CPU loaded yet?
	jne	gs1			; yes
	ASSERT	Z,<cmp si,offset BIOS_END + BIOS_DATA>
	ret
gs1:	push	bx
	push	si
	push	di
	mov	cx,si
	sub	dx,dx			; DX:CX = address
	mov	si,1
	sub	di,di			; SI:DI = 64K
	mov	ax,CPU_MAP SHL 8	; AL = 0 (a GDT data selector)
	call	cpu_chk			; AX = data selector
	push	ax
	xchg	bx,ax
	mov	ax,(CPU_ALIAS SHL 8) OR MEMF_CODE
	call	cpu_chk			; AX = code selector
	pop	dx
	pop	di
	pop	si
	pop	bx
	ret
ENDPROC	get_sels

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fit_sels
;
; Fits the selectors that get_sels returned for a driver to the length that
; it keeps (CPU_SETLIM), or frees them if it keeps nothing (CPU_UNMAP); in
; real mode, CPU has nothing to do.  Until CPU is loaded, the only driver
; is CPU itself, whose selectors chk_cpu fits.
;
; Inputs:
;	AX = code selector (zero if none), BX = data selector, DX = length
;
; Outputs:
;	None
;
; Modifies:
;	BX, CX
;
; Called by:
;	chk_cpu, devinit
;
DEFPROC	fit_sels
	test	ax,ax			; any selectors?
	jz	fs9			; no
	cmp	cs:[drv_addr],0		; is CPU loaded yet?
	je	fs9			; no
	push	ax
	push	dx
	push	si
	push	di
	push	bx			; save the data selector
	xchg	bx,ax			; BX = code selector
	mov	di,dx
	sub	si,si			; SI:DI = length
	sub	cx,cx			; CX = 0 (one selector, for CPU_UNMAP)
	mov	ah,CPU_SETLIM
	test	di,di			; does the driver keep anything?
	jnz	fs1			; yes
	mov	ah,CPU_UNMAP		; no, so free its selectors
fs1:	push	ax
	call	cpu_chk			; the code selector
	pop	ax
	pop	bx			; and the data selector
	sub	cx,cx
	call	cpu_chk
	pop	di
	pop	si
	pop	dx
	pop	ax
fs9:	ret
ENDPROC	fit_sels

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; claim
;
; Allocates the block at CX (in the first 64K) of length DI from CPU, for
; the system; its cpu_blk entry calls CPU function AH with that block, and
; its cpu_chk entry calls CPU function AH with any inputs.  Failures
; shouldn't happen, but an INT 3 stops the machine in protected mode (see
; cpu_fatal).
;
; Inputs:
;	CX = address (claim and cpu_blk)
;	DI = length (claim and cpu_blk)
;	AH = CPU function (cpu_blk and cpu_chk), and its other inputs
;
; Outputs:
;	As for the CPU function (see cpu.inc)
;
; Modifies:
;	AX, BX, CX, DX, SI (except cpu_chk), DI (as for the CPU function)
;
; Called by:
;	chk_cpu, devinit (via cpu_blk, via cpu_chk),
;	dv_down, dv_free (via cpu_blk), fit_sels (via cpu_chk),
;	get_sels (via cpu_chk), load_dos (via cpu_chk),
;	set_ddbuf (via cpu_chk)
;
DEFPROC	claim
	mov	ax,(CPU_ALLOC SHL 8) OR MEMF_AT OR MEMF_NONE
	DEFLBL	cpu_blk,near
	sub	dx,dx			; DX:CX = address
	sub	si,si			; SI:DI = length
	mov	bx,MCBOWNER_SYSTEM	; BX = owner (for CPU_ALLOC)
	DEFLBL	cpu_chk,near
	call	far ptr DDINT_CPU
	jnc	cm9
	int	3
cm9:	ret
ENDPROC	claim

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rd_file
;
; "Calls" the boot code's read_file, in segment 0, which returns with a near
; RET, so we give it a near return address that holds a RETF (the second
; byte of DDINT_ENTER's stub).  Its boot_call entry calls the boot code
; function at BP the same way (eg, read_sector; see pc_boot).
;
; Inputs:
;	DS:BX -> file's DIR info, DS:SI -> BPB (DS = 0), ES:DI -> buffer
;	BP = offset of the boot code function (boot_call), and its inputs
;
; Outputs:
;	ES:DI -> end of the file's data (or as for the boot code function)
;
; Modifies:
;	AX, CX, DX, BP, DI (or CX, and as for the boot code function)
;
; Called by:
;	devinit, find_root (via boot_call), load_dos, pc_boot (via boot_call)
;
DEFPROC	rd_file
	mov	bp,cs:[rd_addr]
	DEFLBL	boot_call,near
	push	cs
	mov	cx,offset rf9
	push	cx			; far return address -> rf9
	mov	cx,offset DDINT_ENTER + 1 + DDINT_BIAS + BIOS_DATA
	push	cx			; near return address -> RETF
	push	ds			; DS = segment of boot code (zero)
	push	bp
	db	OP_RETF			; "call" the boot code
rf9:	ret
ENDPROC	rd_file

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sec_align
;
; Rounds a buffer's address up to a multiple of 512, so that no sector read
; into it crosses a 64K boundary, which the ROM can't do.
;
; Inputs:
;	CS:DI -> buffer (before chk_cpu moves us)
;
; Outputs:
;	CS:DI -> buffer (up to 511 bytes higher)
;
; Modifies:
;	AX, DI
;
; Called by:
;	devinit, pick_dos
;
DEFPROC	sec_align
	mov	ax,cs:[dv_addr]
	add	ax,di
	neg	ax
	and	ax,511			; AX = # bytes to the next boundary
	add	di,ax
	ret
ENDPROC	sec_align

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_skip
;
; Finds the next line of the CFG_FILE data that starts with "SKIP=".
;
; Inputs:
;	CS:SI -> start of a line (find_skip), or anywhere before the end of
;	a line (next_skip)
;
; Outputs:
;	Carry clear if found, CS:SI -> list of driver names; otherwise, set
;
; Modifies:
;	AL, SI
;
; Called by:
;	chk_skip (via next_skip), devinit
;
DEFPROC	find_skip
	cmp	word ptr cs:[si],'KS'
	jne	next_skip
	cmp	word ptr cs:[si+2],'PI'
	jne	next_skip
	cmp	byte ptr cs:[si+4],'='
	jne	next_skip
	add	si,5			; (carry clear)
	ret
	DEFLBL	next_skip,near
	lods	byte ptr cs:[si]
	cmp	al,CHR_LINEFEED
	je	find_skip
	cmp	al,1			; end of CFG_FILE data?
	jnb	next_skip		; no
	ret				; yes (carry set)
ENDPROC	find_skip

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_skip
;
; Checks the driver's name against the "SKIP=" lists (eg, "SKIP=VKD,FPU"),
; each of which is a list of driver names separated by commas.
;
; With 64K or less, the COM and LPT drivers are also skipped unless CONFIG.BD
; names one of their ports (eg, CON=COM1:9600,N,8,1, AUX=COM1, or PRN=LPT1),
; since COM1 alone would leave too little memory for COMMAND.COM.  Each
; family's first driver has the code that the others use, so the drivers of a
; family are all kept or all skipped.
;
; Inputs:
;	DS:SI -> driver header
;
; Outputs:
;	Carry set if the driver should be skipped, clear if not
;
; Modifies:
;	AX, BX, CX
;
; Called by:
;	devinit
;
DEFPROC	chk_skip
	push	di
	mov	ax,word ptr [si].DDH_NAME
	mov	cl,byte ptr [si].DDH_NAME+2	; AX and CL = first 3 letters
	cmp	ax,'OC'			; COM driver?
	jne	ck0			; no
	cmp	cl,'M'
	je	ck0a			; yes
ck0:	cmp	ax,'PL'			; LPT driver?
	jne	ck0d			; no
	cmp	cl,'T'
	jne	ck0d			; no
ck0a:	push	es
	mov	bx,BIOS
	mov	es,bx
	ASSUME	ES:BIOS
	cmp	[MEMORY_SIZE],64	; more than 64K?
	pop	es
	ASSUME	ES:NOTHING
	ja	ck0d			; yes
	mov	di,offset devinit_end	; CS:DI -> CFG_FILE data
ck0b:	cmp	byte ptr cs:[di],0	; end of the data?
	stc
	je	ck9			; yes, so skip the driver
	cmp	cs:[di],ax
	jne	ck0c
	cmp	cs:[di+2],cl
	jne	ck0c
	mov	bl,cs:[di+3]
	sub	bl,'1'
	cmp	bl,4			; a port name (eg, COM1)?
	jb	ck0d			; yes
ck0c:	inc	di
	jmp	ck0b
ck0d:	mov	di,cs:[skip_list]	; CS:DI -> list of names (zero if none)
	test	di,di
	jz	ck9			; no list (and carry is clear)
;
; CPU (either of them) manages memory, so it can't be skipped.
;
	cmp	word ptr [si].DDH_NAME,'PC'
	jne	ck1
	cmp	word ptr [si].DDH_NAME+2,' U'
	je	ck9			; (and carry is clear)
ck1:	push	si
	add	si,DDH_NAME		; DS:SI -> driver name
	mov	cx,size DDH_NAME
	mov	bl,0			; BL is zero as long as the names match
ck2:	mov	al,cs:[di]
	cmp	al,','
	je	ck4			; end of name
	cmp	al,' '
	jbe	ck4			; end of list (eg, space, CR, or null)
	inc	di
	jcxz	ck3			; listed name is too long
	dec	cx
	cmp	al,[si]
	je	ck2a
ck3:	mov	bl,1			; names don't match
ck2a:	inc	si
	jmp	ck2
ck4:	jcxz	ck5
ck4a:	cmp	byte ptr [si],' '	; rest of driver name must be blank
	je	ck4b
	mov	bl,1
ck4b:	inc	si
	loop	ck4a
ck5:	pop	si
	cmp	bl,1			; carry set if BL is zero (a match)
	jb	ck9
	cmp	al,','			; more names?
	jne	ck6			; no
	inc	di			; skip the delimiter
	jmp	ck1
ck6:	push	si
	mov	si,di
	call	next_skip		; is there another "SKIP=" line?
	mov	di,si
	pop	si
	jnc	ck1			; yes
	clc
ck9:	pop	di
	ret
ENDPROC	chk_skip

	DEFWORD	skip_list,0		; offset of "SKIP=" list, if any
	DEFWORD	buf_off,0		; offset of scratch buffer
	DEFWORD	cfg_info,0		; offset of CFG_FILE DIR info
	DEFWORD	cfg_size,0		; size of CFG_FILE (zero if none)
	DEFWORD	rd_addr,0		; offset of read_file (see rd_file)
	DEFWORD	dv_addr,0		; our address
	DEFWORD	dv_data,0		; our data segment (or selector)
	DEFWORD	drv_addr,0		; drivers' block (see chk_cpu)
	DEFWORD	dos_end,0		; offset of the end of DOS_FILE
	DEFWORD	fdd_addr,0		; FDD driver's address
	DEFWORD	fdd_buf,0		; offset of its FDDBUF (see set_ddbuf)

pcb_file	db	"PCBOOT  BIN"		; see pc_boot
dos_file32	db	"BASDOS32COM"		; see pick_dos

mv_pkt	MOVEPKT	<0,0,0>			; for moving drivers
dos_pkt	MOVEPKT	<0,0,0>			; for moving DOS_FILE (see i9)

devinit_end	label	byte

DEV	ends

	end
