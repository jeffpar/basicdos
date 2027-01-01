;
; BASIC-DOS Boot Code
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	BIOSAPI equ 1
	include	macros.inc
	include	bios.inc
	include	disk.inc
	include	devapi.inc
	include	version.inc

	TWAIT	equ 2		; seconds to wait at the boot message (14 max)

;
; Once part2 has calculated the number of data clusters, using LARGESECS if
; DISKSECS is zero (ie, a FAT16 volume over 32Mb), the low word of LARGESECS
; is where it saves that number.
;
BOOT_CLUSTERS	equ	BPB_LARGESECS
;
; read_file keeps the number of sectors that it has already read past the
; current one in the first byte of the (otherwise unused) OEM signature.
;
BOOT_AHEAD	equ	byte ptr BPB_OEM

BOOT	segment word public 'CODE'

;
; We "ORG" at BOOT_SECTOR_LO rather than BOOT_SECTOR, because after Part 1
; finishes, we're running at BOOT_SECTOR_LO.
;
	org	BOOT_SECTOR_LO
        ASSUME	CS:BOOT, DS:NOTHING, ES:NOTHING, SS:NOTHING
;
; The boot code runs entirely in segment 0, so it adds BIOS_DATA to the
; offsets of everything in the BIOS segment (40h).
;
;
; All we assume on entry is:
;
;	CS = 0
;	IP = 7C00h
;	DL = drive # (eg, 00h or 80h)
;
; The original IBM PC had these additional inputs:
;
;	DS = ES = 0
;	SS:SP = 30h:100h
;
; which apparently didn't become a standard, because if we rely on those
; other assumptions, we can run into boot failures.
;
;
; Modern systems only recognize a boot sector that starts with a JMP (EBh or
; E9h), so we start with a 3-byte JMP, which also reaches part1 in one jump.
;
start:	jmp	part1

	DEFLBL	PART1_COPY	; start of PART1 code/data

mybpb:		BPB	<,512,1,1,2,64,320,MEDIA_160K,1,8,1,0,0,0,8,3,7>

;
; CFG_FILE must remain last, because it's the only optional file, and the
; root directory scan ends as soon as any file search reaches the end marker.
;
DEV_FILE	db	"BDIO    SYS"
DOS_FILE	db	"BDOS    SYS"
CFG_FILE	db	"BDSYS      ",-1

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_chs
;
; Get CHS from LBA in DX:AX, using BPB at DS:SI.  The LBA is relative to the
; volume, so we add the BPB's hidden sectors (non-zero only for hard disk
; partitions).
;
; Inputs:
;	DX:AX = LBA
;	DS:SI -> BPB
;
; Outputs:
;	DH = head #, DL = drive #
;	CH = cylinder #, CL = sector ID
;	AH = # sectors that precede it on the track
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	read_sector, get_chs2 (its copy in PART2, which read_file calls)
;
DEFPROC	get_chs
	add	ax,[si].BPB_HIDDENSECS.LW
	adc	dx,[si].BPB_HIDDENSECS.HW ; DX:AX is LBA
	div	[si].BPB_CYLSECS; AX = cylinder, DX = remaining sectors
	xchg	al,ah		; AH = cylinder, AL = cylinder bits 8-9
	ror	al,1		; future-proofing: saving cylinder bits 8-9
	ror	al,1
	xchg	cx,ax		; CH = cylinder #
	xchg	ax,dx		; AX = remaining sectors from last divide
	div	byte ptr [si].BPB_TRACKSECS
	mov	dh,al		; DH = head # (quotient of last divide)
	or	cl,ah		; CL = sector # (remainder of last divide)
	inc	cx		; LBA are zero-based, sector IDs are 1-based
	mov	dl,[si].BPB_DRIVE
	ret
ENDPROC	get_chs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_lba
;
; Get LBA from CLN in AX, using BPB at DS:SI.
;
; Inputs:
;	AX = CLN
;	DS:SI -> BPB
;
; Outputs:
;	If successful, carry clear, DX:AX = LBA, CX = sectors per cluster
;	If unsuccessful, carry set
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	main, get_lba2 (its copy in PART2, which read_file calls),
;	CFG_FILE2 (its offset places get_lba2)
;
DEFPROC	get_lba
	sub	ax,2
	jb	gl9
	sub	cx,cx
	mov	cl,[si].BPB_CLUSSECS
	mul	cx
	add	ax,[si].BPB_LBADATA
	adc	dx,0			; (this clears carry)
gl9:	ret
ENDPROC	get_lba

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_sector
;
; Read 1 sector into ES:DI using LBA in DX:AX and BPB at DS:SI.
;
; Inputs:
;	DX:AX = LBA
;	DS:SI -> BPB
;	ES:DI -> buffer
;
; Outputs:
;	Carry clear if successful, set if error (see AH for reason)
;
; Modifies:
;	AX
;
; Called by:
;	main, read_sector2 (its copy in PART2, which read_fat calls),
;	get_lba2 (its offset places read_sector2)
;
DEFPROC	read_sector
	push	bx
	push	cx
	push	dx
	call	get_chs
	mov	ax,(FDC_READ SHL 8) OR 1
	mov	bx,di		; ES:BX = address
	int	INT_FDC		; AX and carry are whatever the ROM returns
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	read_sector

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; printp
;
; Prints the null-terminated string at DS:SI.  Callers use its print entry,
; which loads the next character and stops at the null; printp itself first
; prints the character in AL.
;
; Inputs:
;	DS:SI -> string
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, SI
;
; Called by:
;	main (via print), print2 (via print), read_sector2 (via print)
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

	DEFLBL	PART1_COPY_END		; end of PART1 code/data to copy

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; Part 1 of the boot process:
;
; Move the DPT from ROM to RAM so we can tweak a few values, and then move
; ourselves to low memory where we'll be out of the way, should we ever need
; to load more than 32K.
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
	mov	ch,1			; mov cx,512 (aka [mybpb].BPB_SECBYTES)
	mov	di,BOOT_SECTOR_LO
	rep	movsw
	mov	ax,offset main
	jmp	ax

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; Display a message, and then look for all the required files in the root
; directory (starting with DEV_FILE), load the first sector of the first file,
; and continue booting from there.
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
	mov	ds:[mybpb].BPB_DRIVE,dl	; save boot drive (DL) in BPB
	mov	si,offset product
	call	print			; print the product name and message
;
; Wait for a key; ESC boots from the hard disk (if there is one, and we didn't
; boot from it), and any other key continues booting from this disk, and is
; saved in BOOT_KEY for later use (eg, by CPU, or for ESC on a hard disk, by
; devinit, which boots the volume's PCBOOT.SYS instead, if there is one).  The
; byte after the string we just printed is the number of ticks to wait (see
; product), and a timeout also continues booting from this disk.  In PCjs
; machines running faster than normal, the ticks run faster too (so the ROM
; POST tests don't fail), so the timeout will be shorter.
;
	mov	dh,[si]			; DH = number of ticks to wait
	add	dh,byte ptr ds:[TIMER_LOW+BIOS_DATA]
					; DH = target tick count (low byte)
m8:	mov	ah,KBD_CHECK
	int	INT_KBD
	jnz	m9			; a key is available
	cmp	dh,byte ptr ds:[TIMER_LOW+BIOS_DATA]
					; target tick count reached?
	jne	m8			; no
	jmp	short m10		; yes, continue booting from this disk
m9:	mov	ah,KBD_READ
	int	INT_KBD			; AL = char code, AH = scan code
	cmp	al,CHR_ESCAPE		; escape key?
	jne	m9a			; no
	test	dl,dl			; booting from a hard disk?
	jns	hard			; no, so try booting from one
m9a:	mov	ds:[BOOT_KEY+BIOS_DATA],ax ; save boot key
m10:	mov	si,offset crlf
	call	print
;
; Find all the files in our file list, starting with DEV_FILE.
;
find:	mov	si,offset mybpb		; SI -> BPB
	mov	bp,[si].BPB_LBAROOT	; BP = root dir LBA
m1:	mov	ax,bp
	cwd				; DX:AX = LBA (always below 32K)
	mov	di,offset DIR_SECTOR + BIOS_DATA
	call	read_sector		; read it
	jc	boot_error		; jump if error
m2:	mov	cx,3			; CX = # files left to find
	mov	bx,offset DEV_FILE	; first file to find
m3:	cmp	byte ptr [bx],ch	; more files to find?
	jl	m7			; no, see if we're done
	jle	m4			; yes, but this file was already found
	call	find_dirent		; CF set at end of directory
	jc	m6			; no more root sectors to read
	jnz	m5			; not found, try the next file
m4:	dec	cx			; reduce the # files left
m5:	add	bx,size DIR_NAME	; partly, skip to next filename
	jmp	m3			; and check again
m7:	jcxz	read			; all files found, go read
	inc	bp			; BP = next dir LBA
	cmp	bp,[si].BPB_LBADATA	; exhausted root directory?
	jb	m1			; jump if not exhausted
m6:	loop	file_error		; only one file may remain
	cmp	[CFG_FILE],ch		; was the missing file CFG_FILE?
	jnz	read			; yes, that's OK

file_error label near
	IFDEF LATER
	mov	si,offset errmsg2
	jmp	short hltmsg
	ENDIF

boot_error label near
	mov	si,offset errmsg1
hltmsg:	call	print
	jmp	$			; "halt"
;
; ESC was pressed, and we didn't boot from a hard disk, so if there is one,
; boot from it instead.  ESC isn't saved, since it would otherwise remain in
; BOOT_KEY for the hard disk's boot code.
;
hard:	mov	ah,HDC_GETPARMS		; get hard drive parameters
	mov	dl,80h			;
	int	INT_FDC			;
	jc	m10			; jump if call failed
	test	dl,dl			; any hard disks?
	jz	m10			; jump if no hard disks
	mov	al,ds:[CRT_MODE+BIOS_DATA]
	cbw				; AH = 00h (SET MODE)
	int	INT_VIDEO
	mov	ax,0201h		; AH = 02h (READ), AL = 1 sector
	mov	cx,1			; CH = CYL 0, CL = SEC 1
	mov	dx,0080h		; DH = HEAD 0, DL = DRIVE 80h
	mov	bx,BOOT_SECTOR		; ES:BX -> BOOT_SECTOR
	int	INT_FDC			; read it
	jc	boot_error
	jmp	bx			; jump to the hard disk boot sector
;
; We found all the required files, so read the first sector of the first file.
;
read:	mov	ax,word ptr [DEV_FILE+2]; AX = CLN
	call	get_lba
	jc	boot_error
	call	read_sector		; DI -> DIR_SECTOR
	jc	boot_error
;
; Move the non-boot code from this sector (ie, the first chunk of DEV_FILE)
; into its final resting place (ie, BIOS_END) and save that ending address as
; the next load address.
;
move:	mov	ax,[si].BPB_SECBYTES
	mov	si,offset PART2_COPY
	mov	di,offset BIOS_END + BIOS_DATA
	mov	cx,offset DIR_SECTOR + BIOS_DATA
	add	cx,ax
	sub	cx,si
	rep	movsb			; move first bit of DEV_FILE

	jmp	near ptr part2 + 2	; jump to next part (skip fake INT 20h)
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_dirent
;
; Find DIRENT in sector at ES:DI using filename at DS:BX.
;
; Inputs:
;	DS:BX -> filename
;	DS:SI -> BPB
;	ES:DI -> directory sector
;
; Outputs:
;	Zero flag set if match (in DI), carry set if end of directory
;
; Modifies:
;	AX
;
; Called by:
;	main
;
DEFPROC	find_dirent
	push	cx		; CH is zero on entry
	push	si
	push	di
	mov	ax,[si].BPB_SECBYTES
	add	ax,di		; AX -> end of sector data
	dec	ax		; ensure DI will never equal AX
fd1:	cmp	byte ptr [di],1	; 00h marks end; return NZ and carry set
	jb	fd9
	mov	si,bx
	mov	cl,size DIR_NAME
	repe	cmpsb
	jz	fd8
	add	di,cx
	add	di,size DIRENT - 11
	cmp	di,ax
	jb	fd1
	jmp	short fd9
fd8:	mov	[bx],cl		; zero the first byte of the filename
	lea	si,[di-11].DIR_CLN
	lea	di,[bx+2]	; and follow it with cluster number and size,
	mov	cl,3		; since we're done with the filename
	rep	movsw
fd9:	pop	di
	pop	si
	pop	cx
	ret
ENDPROC	find_dirent

;
; The product name and message are one string, followed by the number of
; ticks to wait (18.2 per second, so TWAIT must be 14 or less to fit in a
; byte).  SYS finds the version number, and SYS /N replaces the CR,LF after it
; with 0,1, which ends the string early, leaving 1 as the number of ticks.  It
; can't be 0, since the wait loop looks for an exact match, and a tick arriving
; first would make it wait 256 ticks.
;
; The message names the boot media: SYS and FORMAT replace it with "Hard disk
; loading..." on a hard disk (as does pc.js), so the diskette message starts
; with a CR (which does nothing, since the CR,LF before it leaves the cursor
; in column 0), and both are 20 characters.
;
product		db	"BASIC-DOS "
		VERSION_STR
		db	13,10
message		db	13,"Diskette loading...",0
		db	TWAIT * 182 / 10
crlf		db	13,10,0
errmsg1		db	"System boot error, halted",0
	IFDEF LATER
errmsg2		db	"System file(s) missing, halted",0
	ENDIF

	DEFLBL	PART1_END

	ASSERT 	<offset PART1_END - offset start>,LE,510
	ASSERT	<offset CFG_FILE - offset PART1_COPY>,EQ,BOOT_CFGFILE
	ASSERT	<offset get_lba - offset PART1_COPY>,EQ,BOOT_GETLBA
	ASSERT	<offset read_sector - offset PART1_COPY>,EQ,BOOT_RDSECT
;
; SYS looks for the version number, and the CR,LF after it, in its second
; 255-byte record.
;
	ASSERT	<offset message - 6 - offset start>,GE,255
;
; SYS, FORMAT, and pc.js replace the message's 20 characters.
;
	ASSERT	<offset crlf - offset message>,EQ,22

	org 	BOOT_SECTOR_LO + 510
	dw	0AA55h
;
; The rest of the boot code will be loaded into DIR_SECTOR.
;
	org 	DIR_SECTOR_OFF

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; part2
;
; Runs part 2 of the boot process, in three steps:
;
;   (1) Copy critical data from PART1 to PART2, before FAT reads (if any)
;	overwrite it.
;
;   (2) Load the rest of DEV_FILE; the file need not be first, nor
;	contiguous, since we read the FAT to process the cluster chain;
;	the downside is that any FAT sectors read will overwrite the first
;	half of the boot code, so any code/data that must be copied between
;	the halves should be copied above (see step 1).
;
;   (3) Locate DEV_FILE's "init" code, which resides just beyond all the
;	device drivers, and jump to it, with BX = offset of read_file, which
;	it uses to load CFG_FILE and DOS_FILE; it never returns (it has the
;	CPU driver move DOS_FILE after the drivers and jumps to it).
;
; Inputs:
;	AX = bytes of DEV_FILE already read (one sector)
;	CX = 0
;	DS = ES = 0
;	DI -> next load address (after the first part of DEV_FILE)
;
; Outputs:
;	None (it jumps to DEV_FILE's init code, with BX = offset of read_file
;	and DI -> end of drivers, or to load_error)
;
; Modifies:
;	Any
;
; Called by:
;	main (jumps to part2 + 2, skipping its fake INT 20h)
;
DEFPROC	part2,far
	int	20h		; fake DOS terminate call
;
; When booting from a hard disk, the MBR's stack (eg, 0:7C00h) may be where
; the rest of our files will be loaded, so use the same stack that the BIOS
; uses to boot from a diskette (30h:100h).
;
	cli
	push	cs
	pop	ss
	mov	sp,400h		; same physical stack top as 30h:100h
	sti

	sub	di,ax		; read_file will skip the first sector
	push	di		; copy PART1 data to PART2
	mov	si,offset PART1_COPY
	mov	di,offset PART2_COPY
	mov	cl,offset PART1_COPY_END - offset PART1_COPY
	rep	movsb

	mov	di,offset FAT_BUFHDR + BIOS_DATA
	mov	cx,offset DIR_SECTOR - offset FAT_BUFHDR
	rep	stosb		; now we can zero FAT_BUFHDR to DIR_SECTOR
	pop	di		; restore DEV_FILE read address

	mov	bx,offset DEV_FILE2
	mov	si,offset PART2_COPY
	sub	dx,dx
	mov	ax,[si].BPB_DISKSECS
	test	ax,ax		; more than 65535 sectors?
	jnz	p1		; no
	mov	ax,[si].BPB_LARGESECS.LW
	mov	dx,[si].BPB_LARGESECS.HW
p1:	sub	ax,[si].BPB_LBADATA
	sbb	dx,cx		; (CX is still zero)
	mov	cl,[si].BPB_CLUSSECS
	div	cx
	mov	word ptr [si].BOOT_CLUSTERS,ax
	mov	[si].BOOT_AHEAD,1 ; main already read the first sector
	call	read_file	; read the rest of DEV_FILE (see BX) into DI
;
; To find the entry point of DEV_FILE's init code, we must walk the
; driver headers.  And since they haven't been chained together yet (that's
; the DEV_FILE init code's job), we do this by simply "hopping" over all
; the headers.
;
	mov	di,offset BIOS_END + BIOS_DATA
				; BIOS's end is DEV_FILE's beginning
	mov	cx,100		; put a limit on this loop
i1:	mov	ax,[di]		; AX = current driver's total size
	cmp	ax,-1		; have we reached end of drivers?
	je	i3		; yes
	add	di,ax
	loop	i1
i2:	jmp	load_error
;
; Jump to the DEV_FILE entry point, with DI -> end of drivers.
;
i3:	mov	ds:[DD_LIST+BIOS_DATA]._OFF,ax
				; initialize driver list head (to -1)
	mov	ax,di
	mov	bx,offset read_file
	mov	cl,4		; (CH is still zero)
	shr	ax,cl
	push	ax
	push	cx		; far "jump" address -> CS:0004h
	ret			; "jump"
ENDPROC	part2

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_file
;
; Read a file into ES:DI using directory info at BX and BPB at DS:SI.  Each
; read continues to the end of the track or the file, whichever is first, as
; if the file's clusters were contiguous, and if the next cluster turns out to
; be elsewhere, we discard whatever we read past the current one.  If such a
; read fails (eg, because it crosses a 64K boundary, which the ROM can't do),
; we retry it with one sector.
;
; BOOT_AHEAD is the number of sectors past the current one that we've already
; read; it's always zero after a file's last sector, and part2 sets it to one
; before reading DEV_FILE, because main already read that file's first sector.
;
; We stop at the file's last sector, not the end of the last cluster, which
; could be 32K.  All our files are smaller than 64K, so we use only the low
; word of the file size.  A read error jumps to load_error.
;
; Inputs:
;	BX -> DIR info
;	DS:SI -> BPB
;	ES:DI -> buffer
;
; Outputs:
;	ES:DI updated to next available address
;
; Modifies:
;	AX, CX, DX, BP
;
; Called by:
;	part2, devinit.asm's rd_file (part2 passes our offset to DEV_FILE's
;	init code in BX)
;
DEFPROC	read_file
	cmp	word ptr [bx+4],0
	je	rd9		; the file is empty
	mov	ax,[bx+2]	; AX = CLN
	dec	ax
	dec	ax
	cmp	ax,word ptr [si].BOOT_CLUSTERS ; CLN outside this volume?
	jae	load_error	; yes
	inc	ax
	inc	ax
	call	get_lba2	; DX:AX = LBA, CX = sectors/cluster
rd1:	dec	[si].BOOT_AHEAD	; have we already read this sector?
	jns	rd4		; yes
	push	ax
	push	bx
	push	cx
	push	dx
	call	get_chs2
	mov	al,byte ptr [si].BPB_TRACKSECS
	mov	ds:[DPT_ACTIVE+BIOS_DATA].DP_SPT,al
				; (the ROM's value may be only 8)
	sub	al,ah
	dec	ax		; AL = # sectors past this one on the track
	mov	bx,[bx+4]
	dec	bx
	shr	bh,1		; BH = # sectors past this one in the file
	cmp	al,bh
	jbe	rd2
	mov	al,bh
rd2:	mov	[si].BOOT_AHEAD,al
	inc	ax
	mov	ah,FDC_READ
	mov	bx,di		; ES:BX = address
	int	INT_FDC
	jnc	rd3
	mov	[si].BOOT_AHEAD,0
	mov	ax,(FDC_READ SHL 8) OR 1
	int	INT_FDC
	jc	load_error
rd3:	pop	dx
	pop	cx
	pop	bx
	pop	ax
rd4:	add	ax,1		; advance LBA
	adc	dx,0
	add	di,[si].BPB_SECBYTES
	sub	word ptr [bx+4],512
	jbe	rd8		; that was the last sector
	loop	rd1		; keep looping until cluster is fully read
	mov	ax,[bx+2]	; AX = CLN
	push	es
	push	ds
	pop	es		; ES = 0
	call	read_fat	; DX = next CLN (and CH is still zero)
	pop	es
	xchg	dx,[bx+2]	; update CLN
	inc	dx
	cmp	dx,[bx+2]	; is the next cluster contiguous?
	je	read_file	; yes
	mov	[si].BOOT_AHEAD,ch
	jmp	read_file
rd8:	add	di,[bx+4]	; rewind next load address by
rd9:	ret			; the amount of file size underflow
ENDPROC	read_file

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_error
;
; Prints the load error message and "halts".
;
; Inputs:
;	None
;
; Outputs:
;	None (it doesn't return)
;
; Modifies:
;	AX, BX, SI
;
; Called by:
;	part2, read_file, read_fat
;
DEFPROC	load_error
	mov	si,offset errmsg3
	call	print2
	jmp	$		; "halt"
ENDPROC	load_error

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_fat (see also: get_cln in disk.asm)
;
; For the CLN in AX, get the next CLN in DX, using the BPB at DS:SI.
;
; Inputs:
;	AX = CLN
;	CX = 0
;	DS:SI -> BPB
;
; Outputs:
;	DX (next CLN), CH = 0
;
; Modifies:
;	AX, CX, DX, BP
;
; Called by:
;	read_file
;
DEFPROC	read_fat
	push	bx
	push	di
	mov	bp,ax		; save cluster parity for FAT12 decoding
;
; The FAT byte offset is CLN + CLN/2 for FAT12, and CLN + CLN (which can be 17
; bits) for FAT16.
;
	cmp	word ptr [si].BOOT_CLUSTERS,CLN_FAT12 ; FAT16 (4085+ clusters)?
	jae	rf0		; yes (carry clear)
	shr	ax,1
	inc	cx		; CX is non-zero for FAT12
rf0:	add	ax,bp
	mov	bx,ax
	rcr	ax,1
	mov	al,ah
	mov	ah,ch		; AX = byte offset / 512
	and	bh,1		; BX = byte offset within that sector
	add	ax,[si].BPB_RESSECS
	mov	di,offset FAT_SECTOR + BIOS_DATA
	cmp	ax,ds:[FAT_BUFHDR+BIOS_DATA].BUF_LBA
	je	rf1
	mov	ds:[FAT_BUFHDR+BIOS_DATA].BUF_LBA,ax
	cwd			; DX:AX = LBA (always below 32K)
	call	read_sector2
	jc	load_error

rf1:	mov	dl,[di+bx]
	inc	bx
	cmp	bx,512		; at the sector boundary?
	jb	rf2		; no
	inc	ds:[FAT_BUFHDR+BIOS_DATA].BUF_LBA
	mov	ax,ds:[FAT_BUFHDR+BIOS_DATA].BUF_LBA
	push	dx
	cwd
	call	read_sector2	; read next FAT LBA
	pop	dx
	jc	load_error
	sub	bx,bx
rf2:	mov	dh,[di+bx]
	jcxz	rf9		; FAT16 uses all 16 bits
	shr	bp,1		; was that an odd nibble again?
	jnc	rf8		; even entries need only masking
	mov	cl,4
	shr	dx,cl
rf8:	and	dx,0FFFh

rf9:	pop	di
	pop	bx
	ret
ENDPROC	read_fat


errmsg3		db	"Load error",0

;
; Code and data copied from PART1 (BPB, file data, and shared functions)
;
	DEFLBL	PART2_COPY

	org	$ + (offset DEV_FILE - offset PART1_COPY)
DEV_FILE2	label	byte
	org	$ + (offset DOS_FILE - offset DEV_FILE)
DOS_FILE2	label	byte
	org	$ + (offset CFG_FILE - offset DOS_FILE)
CFG_FILE2	label	byte
	org	$ + (offset get_chs - offset CFG_FILE)
get_chs2	label	near
	org	$ + (offset get_lba - offset get_chs)
get_lba2	label	near
	org	$ + (offset read_sector - offset get_lba)
read_sector2	label	near
	org	$ + (offset print - offset read_sector)
print2		label	near
	org	$ + (offset PART1_COPY_END - offset print)

	DEFLBL	PART2_END

	ASSERT 	<offset PART2_END - offset part2>,LE,512
	ASSERT	<offset PART2_COPY - offset part2>,EQ,BOOT2_LEN

BOOT	ends

	end
