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
B2_CLUSTERS	equ	4		; dword: # clusters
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
; load part2 and give it what it needs from our BPB.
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
	X32	<mov [bx+B2_CLUSTERS],ax>
	X32	<mov ax,[si+BS_ROOTCLN-BS_FAT32]>
	X32	<mov [bx+B2_ROOTCLN],ax>
	mov	ax,offset part2
	jmp	ax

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

part2_sig	dw	BOOT32_SIG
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

fat_lba		dw	0,0		; LBA of the sector in FAT_SECTOR

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; part2
;
; Find the system files in the root directory, load DEV_FILE, and jump to its
; init code, which loads the others.
;
; Inputs:
;	DS = ES = 0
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
	cli				; use the same stack that the BIOS
	push	cs			; uses for a diskette (30h:100h)
	pop	ss
	mov	sp,400h
	sti
	mov	di,offset FAT_BUFHDR + BIOS_DATA
	mov	cx,offset DIR_SECTOR - offset FAT_BUFHDR
	mov	al,0			; zero everything from FAT_BUFHDR to
	rep	stosb			; DIR_SECTOR (ie, us)
	mov	si,offset bpb2		; DS:SI -> BPB
	cmp	byte ptr ds:[BOOT_KEY+BIOS_DATA],CHR_ESCAPE
	jne	p2
;
; ESC was pressed, so load PCBOOT.SYS, if there is one (see pc_boot).
;
	mov	bx,offset PCB_FILE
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
	push	si
	lea	si,[di+BOOT2_LEN]
	sub	cx,si
	push	di
	rep	movsb
	pop	di
	pop	si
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
; find_file
;
; Find a file in the root directory, and replace its name with its DIR info: a
; zero byte, and then (at offset 2) the lower half of its first cluster, its
; size, and the upper half of its first cluster.
;
; Inputs:
;	DS:BX -> filename
;	DS:SI -> BPB
;
; Outputs:
;	Carry clear if found; otherwise, carry set
;
; Modifies:
;	EAX, ECX, EDX, DI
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
ff3:	push	cx
	push	si
	push	di
	mov	si,bx
	mov	cx,size DIR_NAME
	repe	cmpsb
	pop	di
	pop	si
	je	ff7			; found it
	pop	cx
	cmp	[di].DIR_NAME,ch	; end of directory?
	je	ff7a			; yes (but carry is clear)
	add	di,size DIRENT
	dec	dx
	jnz	ff3
	loop	ff2
	X32	<pop ax>
	call	get_next
	jmp	ff1
ff7:	mov	[bx],cl			; (CX is zero)
	mov	ax,[di].DIR_CLN
	mov	[bx+2],ax
	mov	ax,word ptr [di].DIR_CLNHI
	mov	[bx+8],ax
	X32	<mov ax,word ptr [di].DIR_SIZE>
	X32	<mov [bx+4],ax>
	pop	cx
	stc
ff7a:	cmc
ff8:	X32	<pop ax>
	ret
ENDPROC	find_file

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_file
;
; Read a file into ES:DI, using its DIR info (see find_file).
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
;	EAX, ECX, EDX
;
; Called by:
;	part2, devinit.asm's rd_file
;
DEFPROC	read_file
	X32	<cmp word ptr [bx+4],0>
	je	rd9			; the file is empty
	push	[bx+8]
	push	[bx+2]
	X32	<pop ax>		; EAX = first cluster
rd1:	X32	<push ax>
	call	get_lba			; EAX = LBA, CX = sectors per cluster
	jc	load_error
rd2:	call	read_sector
	X32	<inc ax>
	add	di,512
	X32I	<sub word ptr [bx+4],512>,0
	jbe	rd8			; that was the last one
	loop	rd2
	X32	<pop ax>
	call	get_next
	jmp	rd1
rd8:	X32	<pop ax>
	add	di,[bx+4]		; deduct whatever isn't in the file
rd9:	ret
ENDPROC	read_file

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
	X32	<cmp ax,[si+B2_CLUSTERS]>
	cmc
	jc	gl9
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
;	EAX, ECX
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
	X32	<cmp ax,[fat_lba]>	; is it in the buffer already?
	je	gn1			; yes
	X32	<mov [fat_lba],ax>
	call	read_sector
gn1:	X32	<mov ax,[bx+di]>
	db	66h,25h			; AND EAX,0FFFFFFFh
	dw	-1,0FFFh
	pop	es
	pop	di
	pop	bx
	ret
ENDPROC	get_next

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_sector
;
; Read 1 sector into ES:DI (an error jumps to load_error).
;
; Inputs:
;	EAX = LBA (relative to the volume)
;	DS:SI -> BPB
;	ES:DI -> buffer
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	find_file, get_next, read_file
;
DEFPROC	read_sector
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
	mov	bx,di			; ES:BX -> buffer
	mov	ax,(FDC_READ SHL 8) OR 1
	int	INT_FDC
	db	66h,61h			; POPAD
	JNEAR	b,load_error
	ret
ENDPROC	read_sector

	DEFLBL	PART2_END

	ASSERT	<offset CFG_FILE - offset bpb2>,EQ,BOOT_CFGFILE
	ASSERT 	<offset PART2_END - offset part2_sig>,LE,511

BOOT	ends

	end
