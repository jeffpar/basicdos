;
; BASIC-DOS Boot Code for FAT32 Volumes
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; This is the boot sector of a FAT32 volume, followed by the rest of the boot
; code, which SYS and FORMAT write to another of the volume's reserved sectors
; (BOOT32_LBA).  It looks for BDOS32.SYS instead of BDOS.SYS, and like
; BDOS32.SYS, it requires an 80386.  BDBOOT32.SYS has both, with boot.asm's
; boot sector between them, for volumes that aren't FAT32 (see the makefile).
;
; Like boot.asm, it loads BDIO.SYS and jumps to its init code (see devinit),
; which it gives the same inputs.
;
	BIOSAPI equ 1
	include	macros.inc
	include	bios.inc
	include	disk.inc
	include	dos.inc
	include	devapi.inc
	include	version.inc

	TWAIT	equ 2		; seconds to wait at the boot message (14 max)

;
; Our uses for some of the fields in part2's BPB (see bpb2).
;
B2_LBADATA	equ	0		; dword: LBA of the first data sector
B2_CLUSTERS	equ	4		; dword: # clusters - 1
B2_ROOTCLN	equ	BPB_LBAROOT16	; dword: root directory's first cluster

BOOT	segment word public 'CODE'

	org	BOOT_SECTOR_LO
        ASSUME	CS:BOOT, DS:NOTHING, ES:NOTHING, SS:NOTHING
;
; As in boot.asm, all we assume on entry is CS = 0, IP = 7C00h, and DL = drive
; #, and all the code runs in segment 0.
;
start:	jmp	part1
;
; SYS and FORMAT replace the BPB, including its FAT32 fields (see BS_FAT32).
;
mybpb		label	byte
	org	BOOT_SECTOR_LO + BS_END32

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; print
;
; Prints the null-terminated string at DS:SI.
;
; Inputs:
;	DS:SI -> string
;
; Outputs:
;	SI -> byte after the null
;
; Modifies:
;	AX, BX, SI
;
; Called by:
;	main (via print)
;
DEFPROC	printp
	mov	ah,VIDEO_TTYOUT
	mov	bh,0
	int	INT_VIDEO
print	label	near
	lodsb
	test	al,al
	jnz	printp
	ret
ENDPROC	printp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; Part 1 of the boot process (see boot.asm): copy the DPT to RAM, and move
; ourselves to low memory.
;
	DEFLBL	PART1,near
	cld
	push	cs
	pop	es
	lds	si,dword ptr es:[INT_DPT*4]
	mov	cx,size DPT		; DS:SI -> original table (in ROM)
	mov	di,offset DPT_ACTIVE + BIOS_DATA
					; ES:DI -> DPT_ACTIVE
	push	di
	rep	movsb
	pop	si
	push	cs
	pop	ds
	mov	[si].DP_SPECIFY1,0DFh	; change step rate to 6ms
	mov	[si].DP_HEADSETTLE,cl	; and change head settle time to 0ms
	mov	ds:[INT_DPT*4],si
	mov	ds:[INT_DPT*4+2],ds	; update INT_DPT vector
	mov	si,BOOT_SECTOR		; now move boot sector down
	mov	ch,1			; CX = 256 words
	mov	di,BOOT_SECTOR_LO
	rep	movsw
	mov	ax,offset main
	jmp	ax

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; Display a message, wait for a key (any key is saved in BOOT_KEY, and if it's
; ESC, part2 boots the volume's PCBOOT.SYS instead, if there is one), and then
; load part2, give it what it needs from our BPB, and do as much of its work as
; we can, since we have more room.
;
; Inputs:
;	DL = boot drive #
;	DS = ES = 0
;
; Outputs:
;	None (it jumps to part2, or halts on an error)
;
; Modifies:
;	Any
;
; Called by:
;	PART1 (jumps to it)
;
DEFPROC	main,far			; now at BOOT_SECTOR_LO
	mov	si,offset product
	call	print			; print the product name and message
	mov	dh,[si]			; DH = number of ticks to wait
	add	dh,byte ptr ds:[TIMER_LOW+BIOS_DATA]
					; DH = target tick count (low byte)
m1:	mov	ah,KBD_CHECK
	int	INT_KBD
	jnz	m2			; a key is available
	cmp	dh,byte ptr ds:[TIMER_LOW+BIOS_DATA]
					; target tick count reached?
	jne	m1			; no
	jmp	short m3		; yes
m2:	mov	ah,KBD_READ
	int	INT_KBD			; AL = char code, AH = scan code
	mov	ds:[BOOT_KEY+BIOS_DATA],ax ; save boot key
m3:	mov	si,offset crlf
	call	print
;
; Make sure the CPU is at least an 80386: bits 12-14 of the flags can't be
; cleared on an 8086, or set on an 80286.  They must be restored, because bit
; 14 (nested task) makes the first IRET in protected mode fault.
;
	pushf
	mov	ax,7000h
	push	ax
	popf
	pushf
	pop	ax
	popf				; restore the flags (and interrupts)
	and	ah,0F0h
	cmp	ah,70h
	mov	si,offset errmsg1
	je	m4
m3a:	jmp	m9			; it's not an 80386
;
; Load part2.
;
m4:	mov	si,offset mybpb
	mov	al,byte ptr [si].BPB_DRIVEHEADS
	mul	byte ptr [si].BPB_TRACKSECS
	xchg	bx,ax			; BX = sectors per cylinder
	push	bx
	push	dx			; save the drive #, too
	mov	ax,BOOT32_LBA
	sub	dx,dx
	add	ax,word ptr [si].BPB_HIDDENSECS
	adc	dx,word ptr [si].BPB_HIDDENSECS+2
	div	bx			; AX = cylinder, DX = remaining sectors
	xchg	al,ah
	ror	al,1
	ror	al,1
	xchg	cx,ax			; CH = cylinder, CL = its bits 8-9
	xchg	ax,dx
	div	byte ptr [si].BPB_TRACKSECS
	or	cl,ah
	inc	cx			; CL = sector # (plus cylinder bits)
	pop	dx			; DL = drive #
	push	dx
	mov	dh,al			; DH = head #
	mov	bx,offset part2_sig	; ES:BX -> part2
	mov	ax,(FDC_READ SHL 8) OR 1
	int	INT_FDC
	mov	si,offset errmsg2
	jc	m3a
	cmp	word ptr [bx],BOOT32_SIG; is it really part2?
	jne	m3a			; no
;
; Give part2 the BPB fields that every FAT has, plus the drive #, sectors per
; cylinder, LBA of the first data sector, number of clusters, and the root
; directory's first cluster.
;
	mov	si,offset mybpb
	mov	di,offset bpb2
	mov	bx,di			; BX -> bpb2
	mov	cx,BPB_DRIVE
	rep	movsb			; SI -> FAT32 fields
	pop	ax
	stosb				; BPB_DRIVE
	pop	ax
	stosw				; BPB_CYLSECS
	X32	<sub cx,cx>
	mov	cl,[bx].BPB_FATS
	X32	<mov ax,[si+BS_FATSECS32-BS_FAT32]>
	X32	<mul cx>
	mov	cx,[bx].BPB_RESSECS
	X32	<add ax,cx>
	X32	<mov [bx+B2_LBADATA],ax>
	X32	<sub ax,word ptr [bx].BPB_LARGESECS>
	X32	<neg ax>		; EAX = # data sectors
	X32	<sub dx,dx>
	X32	<sub cx,cx>
	mov	cl,[bx].BPB_CLUSSECS
	X32	<div cx>
	X32	<dec ax>
	X32	<mov [bx+B2_CLUSTERS],ax>
	X32	<mov ax,[si+BS_ROOTCLN-BS_FAT32]>
	X32	<mov [bx+B2_ROOTCLN],ax>
	mov	si,bx			; DS:SI -> BPB for part2
;
; Zero the headers of the two buffers that we and part2 occupy, and fat_lba.
;
	X32	<sub ax,ax>
	X32	<mov ds:[fat_lba],ax>
	mov	di,offset FAT_BUFHDR + BIOS_DATA
	mov	cx,size BUFHDR
	rep	stosb
	mov	di,offset DIR_BUFHDR + BIOS_DATA
	mov	cl,size BUFHDR
	rep	stosb

	cli				; use the same stack that the BIOS
	push	cs			; uses for a diskette (30h:100h)
	pop	ss
	mov	sp,400h
	sti
;
; If ESC was pressed, start with PCBOOT.SYS.
;
	mov	bx,offset PCB_FILE
	cmp	byte ptr ds:[BOOT_KEY+BIOS_DATA],CHR_ESCAPE
	mov	ax,offset part2
	je	m5
	mov	ax,offset p2
m5:	jmp	ax

m9:	call	print
	jmp	$			; "halt"
ENDPROC	main

errmsg1		db	"80386 required",0
errmsg2		db	"System boot error, halted",0
;
; The product name and message must be in the second 255-byte record, with the
; same format that they have in boot.asm, since SYS changes them, too.
;
product		db	"BASIC-DOS "
		VERSION_STR
		db	13,10
message		db	"Hard disk loading...",0
		db	TWAIT * 182 / 10
crlf		db	13,10,0

	DEFLBL	PART1_END

	ASSERT 	<offset PART1_END - offset start>,LE,510
	ASSERT	<offset message - 6 - offset start>,GE,255
	ASSERT	<offset crlf - offset message>,EQ,22

	org 	BOOT_SECTOR_LO + 510
	dw	0AA55h
;
; The rest of the boot code is loaded into DIR_SECTOR, where it remains until
; the kernel is loaded, since devinit calls read_file.  The other buffer that
; it uses, FAT_SECTOR, replaces the boot sector.
;
	org 	DIR_SECTOR_OFF

fat_lba		label	word		; dword: LBA of FAT_SECTOR's data
part2_sig	dw	BOOT32_SIG,0	; (main zeroes it after checking this)
errmsg3		db	"Load error",0

PCB_FILE	db	"PCBOOT  SYS"
;
; devinit gets a pointer to this BPB, which must be followed by the DIR info
; for each file.  It has no BPB_FATSECS, so devinit knows that the volume is
; FAT32.  The boot code has other uses for its OEM signature.
;
bpb2		BPB	<>
DEV_FILE	db	"BDIO    SYS"
DOS_FILE	db	"BDOS32  SYS"
CFG_FILE	db	"BDSYS      "

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_file
;
; Find a file in the root directory, and replace its name with its DIR info: a
; zero byte, and then (at offset 4) the low word of its size, and its first
; cluster (a dword).  All our files are smaller than 64K.
;
; Inputs:
;	DS:BX -> filename
;	DS:SI -> BPB
;
; Outputs:
;	Carry clear if found; otherwise, carry set
;
; Modifies:
;	EAX, ECX, EDX, BP, DI
;
; Called by:
;	part2
;
DEFPROC	find_file
	X32	<mov ax,[si+B2_ROOTCLN]>
ff1:	X32	<push ax>
	call	get_lba			; EAX = LBA, CX = sectors per cluster
	jc	ff8			; end of directory
ff2:	mov	di,BOOT_SECTOR
	call	read_sector
	X32	<inc ax>
	mov	dx,512 / size DIRENT
ff3:	db	60h			; PUSHA
	mov	si,bx
	mov	cl,size DIR_NAME	; (CH is zero)
	repe	cmpsb
	db	61h			; POPA
	je	ff7			; found it (and carry is clear)
	cmp	byte ptr [di].DIR_NAME,1; end of directory?
	jb	ff8			; yes (and carry is set)
	add	di,size DIRENT
	dec	dx
	jnz	ff3
	loop	ff2
	X32	<pop ax>
	call	get_next
	jmp	ff1
ff7:	mov	[bx],ch
	mov	ax,word ptr [di].DIR_SIZE
	mov	[bx+4],ax
	push	word ptr [di].DIR_CLNHI
	push	[di].DIR_CLN
	X32	<pop word ptr [bx+6]>
ff8:	X32	<pop ax>
	ret
ENDPROC	find_file

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; part2
;
; Find the system files in the root directory, load DEV_FILE, and jump to its
; init code, which loads the others.
;
; Inputs:
;	DS = ES = 0
;	DS:SI -> BPB
;	BX = offset of PCB_FILE (main skips to p2 if ESC wasn't pressed)
;
; Outputs:
;	None (it jumps to DEV_FILE's init code, with DS:SI -> BPB, BX = offset
;	of read_file, and DI -> end of drivers, or to load_error)
;
; Modifies:
;	Any
;
; Called by:
;	main (jumps to it)
;
DEFPROC	part2
;
; ESC was pressed, so load PCBOOT.SYS, if there is one (see pc_boot).
;
	call	find_file
	jc	p2			; there isn't one
	mov	al,ds:[CRT_MODE+BIOS_DATA]
	cbw				; AH = 00h (SET MODE)
	int	INT_VIDEO		; clear the screen
	mov	di,BOOT_SECTOR
	push	di
	call	read_file
	mov	dl,[si].BPB_DRIVE
	ret				; "return" to BOOT_SECTOR

p2:	mov	bx,offset CFG_FILE	; (this one is optional)
	call	find_file
	mov	bx,offset DOS_FILE
	call	find_file
	jc	load_error
	mov	bx,offset DEV_FILE
	call	find_file
	jc	load_error
;
; Load all of DEV_FILE, and then move its drivers down, over the boot code at
; the beginning of the file that's for other volumes (see part2 in boot.asm).
;
	mov	di,offset BIOS_END + BIOS_DATA
	push	di
	call	read_file
	mov	cx,di
	pop	di
	db	60h			; PUSHA
	lea	si,[di+BOOT2_LEN]
	sub	cx,si
	rep	movsb
	db	61h			; POPA
;
; The entry point of DEV_FILE's init code follows the drivers, so we "hop"
; over all their headers to find it.
;
p3:	mov	ax,[di]			; AX = current driver's total size
	add	di,ax
	inc	ax			; have we reached end of drivers?
	jnz	p3			; no
	inc	di			; (undo the -1)
	dec	ax
	mov	ds:[DD_LIST+BIOS_DATA]._OFF,ax
					; initialize driver list head (to -1)
	mov	ax,di
	mov	bx,offset read_file
	db	0C1h,0E8h,4		; SHR AX,4
	push	ax
	db	6Ah,4			; far "jump" address -> CS:0004h
	db	0CBh			; RETF (ie, "jump")
ENDPROC	part2

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_file
;
; Read a file into ES:DI, using its DIR info (see find_file).  As in boot.asm,
; each read continues to the end of the track or the file, whichever is first,
; as if the file's clusters were contiguous, and if the next cluster turns out
; to be elsewhere, we discard whatever we read past the current one.
;
; Inputs:
;	DS:BX -> DIR info
;	DS:SI -> BPB
;	ES:DI -> buffer
;
; Outputs:
;	ES:DI -> end of the file's data (errors jump to load_error)
;
; Modifies:
;	EAX, ECX, EDX, BP
;
; Called by:
;	part2, devinit.asm's rd_file
;
DEFPROC	read_file
	cmp	word ptr [bx+4],0
	je	rd9			; the file is empty
rd0:	sub	bp,bp			; BP = # sectors already read past the
rd1:	X32	<mov ax,word ptr [bx+6]>; current one
	call	get_lba			; EAX = LBA, CX = sectors per cluster
	jc	load_error
rd2:	dec	bp			; have we already read this sector?
	jns	rd3			; yes
	mov	bp,[bx+4]
	dec	bp
	db	0C1h,0EDh,9		; SHR BP,9 (BP = # sectors past this
	call	read_sectors		; one in the file)
rd3:	X32	<inc ax>
	add	di,512
	sub	word ptr [bx+4],512
	jbe	rd8			; that was the last one
	loop	rd2
	X32	<mov ax,word ptr [bx+6]>
	call	get_next		; (BP is zero if this reads the FAT)
	X32	<xchg ax,word ptr [bx+6]>
	X32	<inc ax>
	X32	<cmp ax,word ptr [bx+6]>; is the next cluster contiguous?
	je	rd1			; yes
	jmp	rd0
rd8:	add	di,[bx+4]		; deduct whatever isn't in the file
rd9:	ret
ENDPROC	read_file

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_error
;
; Prints the load error message and "halts".
;
; Inputs:
;	DS = 0
;
; Outputs:
;	None (it doesn't return)
;
; Modifies:
;	AX, BX, SI
;
; Called by:
;	part2, read_file, read_sector
;
DEFPROC	load_error
	mov	si,offset errmsg3
le1:	lodsb
	mov	ah,VIDEO_TTYOUT
	mov	bh,0
	int	INT_VIDEO
	cmp	byte ptr [si],bh
	jne	le1
	jmp	$			; "halt"
ENDPROC	load_error

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_sector
;
; Read 1 sector into ES:DI (an error jumps to load_error).  The read_sectors
; entry also reads up to BP more, stopping at the end of the track, and if that
; fails (eg, because it crosses a 64K boundary, which the ROM can't do), it
; retries with just one.
;
; Inputs:
;	EAX = LBA (relative to the volume)
;	BP = # more sectors wanted (read_sectors only)
;	DS:SI -> BPB
;	ES:DI -> buffer
;
; Outputs:
;	BP = # more sectors read
;
; Modifies:
;	BP
;
; Called by:
;	find_file, get_next, read_file (via read_sectors)
;
DEFPROC	read_sector
	sub	bp,bp
read_sectors label near
	db	66h,60h			; PUSHAD
	X32	<add ax,word ptr [si].BPB_HIDDENSECS>
	X32	<sub dx,dx>
	db	66h,0Fh,0B7h,4Ch,BPB_CYLSECS
					; MOVZX ECX,[SI].BPB_CYLSECS
	X32	<div cx>		; AX = cylinder, DX = remaining sectors
	xchg	al,ah
	ror	al,1
	ror	al,1
	xchg	cx,ax			; CH = cylinder, CL = its bits 8-9
	xchg	ax,dx
	div	byte ptr [si].BPB_TRACKSECS
	mov	dh,al			; DH = head #
	or	cl,ah
	inc	cx			; CL = sector # (plus cylinder bits)
	mov	dl,[si].BPB_DRIVE
	mov	al,byte ptr [si].BPB_TRACKSECS
	sub	al,ah
	dec	ax
	cbw				; AX = # more sectors on the track
	cmp	ax,bp
	jbe	rs1
	xchg	ax,bp
rs1:	mov	bp,sp
	mov	[bp+8],ax		; POPAD will load BP from here
	inc	ax
	mov	ah,FDC_READ
	mov	bx,di			; ES:BX -> buffer
	int	INT_FDC
	jnc	rs2
	mov	byte ptr [bp+8],0
	mov	ax,(FDC_READ SHL 8) OR 1
	int	INT_FDC
rs2:	db	66h,61h			; POPAD
	jc	load_error
	ret
ENDPROC	read_sector

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_lba
;
; Get a cluster's first LBA.
;
; Inputs:
;	EAX = CLN
;	DS:SI -> BPB
;
; Outputs:
;	If successful, carry clear, EAX = LBA, CX = sectors per cluster
;	If CLN isn't valid (eg, the end of a chain), carry set
;
; Modifies:
;	EAX, ECX, EDX
;
; Called by:
;	find_file, read_file
;
DEFPROC	get_lba
	X32I	<sub ax,2>,0
	X32	<cmp [si+B2_CLUSTERS],ax>
	jb	gl9
	db	66h,0Fh,0B6h,4Ch,BPB_CLUSSECS
					; MOVZX ECX,[SI].BPB_CLUSSECS
	X32	<mul cx>
	X32	<add ax,[si+B2_LBADATA]>
gl9:	ret
ENDPROC	get_lba

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_next
;
; Get the next cluster in a chain.
;
; Inputs:
;	EAX = CLN
;	DS:SI -> BPB
;
; Outputs:
;	EAX = next CLN
;
; Modifies:
;	EAX, ECX, BP (zero if the FAT was read, otherwise unchanged)
;
; Called by:
;	find_file, read_file
;
DEFPROC	get_next
	push	bx
	push	di
	push	es
	push	ds
	pop	es
	mov	bl,al
	shl	bl,1			; drop bit 7 (128 entries per sector)
	mov	bh,0
	shl	bx,1			; BX = entry's offset
	db	66h,0C1h,0E8h,7		; SHR EAX,7
	db	66h,0Fh,0B7h,4Ch,BPB_RESSECS
					; MOVZX ECX,[SI].BPB_RESSECS
	X32	<add ax,cx>		; EAX = LBA
	mov	di,offset FAT_SECTOR + BIOS_DATA
	X32	<cmp ax,ds:[fat_lba]>	; is it in the buffer already?
	je	gn1			; yes
	X32	<mov ds:[fat_lba],ax>
	call	read_sector
gn1:	X32	<mov ax,[bx+di]>
	db	66h,25h			; AND EAX,0FFFFFFFh
	dw	-1,0FFFh
	pop	es
	pop	di
	pop	bx
	ret
ENDPROC	get_next

	DEFLBL	PART2_END

	ASSERT	<offset CFG_FILE - offset bpb2>,EQ,BOOT_CFGFILE
	ASSERT 	<offset PART2_END - offset part2_sig>,LE,511

BOOT	ends

	end
