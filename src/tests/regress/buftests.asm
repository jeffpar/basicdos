;
; BASIC-DOS File I/O Buffer Tests
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Writes a file from one memory block and reads it back into another, whole
; and from the middle (so with partial first and last sectors, and at an odd
; offset in the block), and then rewrites its middle and reads it all again,
; comparing the data each time.  The blocks come from the top of memory, which
; in protected mode is above 1Mb, where the diskette BIOS can't reach them (so
; FDD goes through its own buffer, and the fixed disk BIOS, a selector of the
; buffer's own), and at ring 0, we make sure of that.
;
; It also makes small reads, which go through the disk buffers: before and
; after the rewrite (so a stale copy of a sector is noticed), and of the
; current volume's first sector, which no buffer can keep (see read_buffer),
; comparing that with a read of the whole sector.  Small writes go through the
; disk buffers, too (see writesmall).  Exits with code 0 if every
; check passes, or 1 if any fails.
;
	DOSPSP equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	dosapi.inc
	include	cpu.inc

FILELEN	 equ	8000			; a few tracks on the test floppy
READOFF	 equ	1001			; file offset of the partial read
READLEN	 equ	5000
READBUF	 equ	123			; block offset of the partial read
WRITEOFF equ	3001			; file offset of the rewrite
WRITELEN equ	4000
SMALLLEN equ	16			; a read of part of a sector
PUTOFF	 equ	2001			; file offset of the small writes
PUTLEN	 equ	13			; length of each
PUTS	 equ	200			; and how many

CODE	SEGMENT
	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:CODE
	org	100h

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; BUFTESTS' entry point: writes BUFTESTS.TMP from the first block, reads it
; back (whole, from the middle, and in small reads) into the second block,
; rewrites its middle and reads it again, deletes it, and then compares a
; small read of the current volume's first sector with a read of the whole
; sector.  Prints "BUFTESTS passed" and exits with code 0 if every check
; passes (or exits through fail with code 1).
;
; Inputs:
;	DS = ES = SS = CS = PSP
;
; Outputs:
;	None (it exits)
;
; Modifies:
;	Any
;
; Called by:
;	BASIC-DOS (runs the program)
;
DEFPROC	main
	cld
	mov	si,offset block1
	call	alloc
	mov	si,offset block2
	call	alloc
	mov	es,[block1]		; fill the first block with a pattern
	sub	di,di
	mov	cx,FILELEN
m1:	mov	ax,di
	xor	al,ah
	add	al,ah
	stosb
	loop	m1
	mov	ah,DOS_HDL_CREATE
	sub	cx,cx
	mov	dx,offset filename
	call	dos
	xchg	bx,ax			; BX = handle
	mov	si,offset block1
	mov	ah,DOS_HDL_WRITE
	mov	cx,FILELEN
	sub	dx,dx
	call	xfer
	mov	ah,DOS_HDL_CLOSE
	call	dos
	mov	ax,DOS_HDL_OPENRW
	mov	dx,offset filename
	call	dos
	xchg	bx,ax			; BX = handle
	call	readall
	mov	dx,READOFF
	call	seek
	mov	si,offset block2
	mov	ah,DOS_HDL_READ
	mov	cx,READLEN
	mov	dx,READBUF
	call	xfer
	mov	si,READOFF
	mov	di,READBUF
	mov	cx,READLEN
	call	compare
	call	readsmall		; (leaves the sector in a disk buffer)
	mov	es,[block1]		; change part of the first block
	mov	di,WRITEOFF
	mov	cx,WRITELEN
m2:	not	byte ptr es:[di]
	inc	di
	loop	m2
	mov	dx,WRITEOFF
	call	seek
	mov	si,offset block1
	mov	ah,DOS_HDL_WRITE
	mov	cx,WRITELEN
	mov	dx,WRITEOFF
	call	xfer
	call	readsmall		; (and it mustn't have the old data)
	call	readall
	call	writesmall
	mov	ah,DOS_HDL_CLOSE
	call	dos
	mov	ah,DOS_DSK_RESET	; (so that we read it from the disk)
	call	dos
	mov	ax,DOS_HDL_OPENRW
	mov	dx,offset filename
	call	dos
	xchg	bx,ax			; BX = handle
	call	readall
	mov	ah,DOS_HDL_CLOSE
	call	dos
	mov	ah,DOS_DSK_DELETE
	mov	dx,offset filename
	call	dos
	mov	ah,DOS_DSK_GETDRV
	int	21h
	add	[volume],al		; volume name = current drive
	mov	ax,DOS_HDL_OPENRO
	mov	dx,offset volume
	call	dos
	xchg	bx,ax			; BX = handle
	mov	si,offset block1
	mov	ah,DOS_HDL_READ
	mov	cx,SMALLLEN
	sub	dx,dx
	call	xfer			; part of the first sector
	sub	dx,dx
	call	seek
	mov	si,offset block2
	mov	ah,DOS_HDL_READ
	mov	cx,512
	sub	dx,dx
	call	xfer			; all of the first sector
	sub	si,si
	sub	di,di
	mov	cx,SMALLLEN
	call	compare
	mov	ah,DOS_HDL_CLOSE
	call	dos
	mov	dx,offset passed
	call	print
	mov	ax,DOS_PSP_RETURN SHL 8
	int	21h
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; alloc
;
; Allocates a block from the top of memory, and stores its segment (or
; selector) at DS:SI.  At ring 0 in protected mode, it also makes sure the
; block is above 1Mb (printing "BUFTESTS block above 1Mb"), and fails the
; test if it isn't.
;
; Inputs:
;	SI -> word for the block's segment or selector
;
; Outputs:
;	[SI] = block's segment or selector (it exits through fail on an error)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	main
;
DEFPROC	alloc
	mov	ax,(DOS_MEM_ALLOC SHL 8) OR MCBTYPE_HIGH
	mov	bx,(FILELEN + READBUF + 15) SHR 4
	call	dos
	mov	[si],ax
	mov	cx,cs
	mov	dx,ds
	cmp	cx,dx			; real mode (where CS = DS)?
	je	al9			; yes
	test	cl,3			; ring 3 (where CPU is out of reach)?
	jnz	al9			; yes
	xchg	bx,ax			; BX = selector
	mov	ax,(CPU_SEGINFO SHL 8) OR ADDR_SEL
	call	far ptr DDINT_CPU	; DX:CX = base address
	cmp	dx,10h			; above 1Mb?
	jb	fail			; no
	mov	dx,offset above
	call	print
al9:	ret
ENDPROC	alloc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; readsmall
;
; Reads a few (SMALLLEN) bytes from the part of the file that's rewritten
; (at WRITEOFF) into the second block, and compares them with the first
; block.
;
; Inputs:
;	BX = file handle
;
; Outputs:
;	None (it exits through fail if a check fails)
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	main
;
DEFPROC	readsmall
	mov	dx,WRITEOFF
	call	seek
	mov	si,offset block2
	mov	ah,DOS_HDL_READ
	mov	cx,SMALLLEN
	sub	dx,dx
	call	xfer
	mov	si,WRITEOFF
	sub	di,di
	mov	cx,SMALLLEN
	jmp	short compare
ENDPROC	readsmall

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; readall
;
; Reads the whole file into the second block, and compares the blocks.
; Its compare entry compares CX bytes of the first block at SI with the
; second block at DI.
;
; Inputs:
;	BX = file handle (for compare: CX = count, SI and DI = offsets)
;
; Outputs:
;	None (it exits through fail if a check fails)
;
; Modifies:
;	AX, CX, DX, SI, DI, ES (for compare: CX, SI, DI, ES)
;
; Called by:
;	main (also via compare), readsmall (via compare), writesmall
;
DEFPROC	readall
	sub	dx,dx
	call	seek
	mov	si,offset block2
	mov	ah,DOS_HDL_READ
	mov	cx,FILELEN
	sub	dx,dx
	call	xfer
	sub	si,si
	sub	di,di
	mov	cx,FILELEN
	DEFLBL	compare,near		; compare block1:SI with block2:DI
	mov	es,[block2]
	push	ds
	mov	ds,[block1]
	repe	cmpsb
	pop	ds
	jne	fail
	ret
ENDPROC	readall

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fail
;
; Prints "BUFTESTS failed" and exits with code 1.
;
; Inputs:
;	None
;
; Outputs:
;	None (it exits)
;
; Modifies:
;	AX, DX
;
; Called by:
;	alloc, readall, seek, xfer
;
DEFPROC	fail
	mov	dx,offset failed
	call	print
	mov	ax,(DOS_PSP_RETURN SHL 8) OR 1
	int	21h
ENDPROC	fail

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; xfer
;
; Issues read or write function AH for CX bytes at offset DX of the block
; whose segment is at DS:SI, and all CX bytes must be transferred (or it
; exits through fail).
;
; Inputs:
;	AH = DOS_HDL_READ or DOS_HDL_WRITE
;	BX = file handle
;	CX = byte count
;	DX = offset in the block
;	SI -> block's segment or selector
;
; Outputs:
;	AX = CX
;
; Modifies:
;	AX
;
; Called by:
;	change, main, readall, readsmall
;
DEFPROC	xfer
	push	ds
	mov	ds,[si]
	int	21h
	pop	ds
	jc	fail
	cmp	ax,cx
	jne	fail
	ret
ENDPROC	xfer

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; seek
;
; Seeks to offset DX from the beginning of the file.  Its dos entry issues
; DOS function AH (a function that can't fail), and like seek, exits
; through fail if carry is set.
;
; Inputs:
;	BX = file handle
;	DX = file offset
;	(for dos: AX and any other inputs of the function)
;
; Outputs:
;	DX:AX = new file position (for dos: the function's outputs)
;
; Modifies:
;	AX, CX, DX (for dos: whatever the function modifies)
;
; Called by:
;	alloc (via dos), main (also via dos), readall, readsmall
;
DEFPROC	seek
	mov	ax,DOS_HDL_SEEKBEG
	sub	cx,cx			; CX:DX = file offset
	DEFLBL	dos,near		; any DOS function that can't fail
	int	21h
	jc	fail
	ret
ENDPROC	seek

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; writesmall
;
; Changes and writes a series of small pieces of the file (PUTS * PUTLEN bytes
; at PUTOFF), which DOS keeps in its disk buffers, and reads the whole file
; before it's closed, since large reads bypass the buffers but must include
; unwritten data.  Then it writes one more piece, followed by the whole sector
; that contains it, which the older piece mustn't overwrite when the file is
; closed.
;
; Inputs:
;	BX = file handle
;
; Outputs:
;	None (it exits through fail if a check fails)
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	main
;
DEFPROC	writesmall
	mov	dx,PUTOFF
	mov	cx,PUTS
ws1:	push	cx
	mov	cx,PUTLEN
	call	change
	add	dx,cx
	pop	cx
	loop	ws1
	call	readall
	mov	dx,512*5+100
	mov	cx,PUTLEN
	call	change
	mov	dx,512*5
	mov	cx,512
	call	change
	jmp	readall
ENDPROC	writesmall

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; change
;
; Inverts CX bytes of the first block at DX, and writes them to the file at
; the same offset.
;
; Inputs:
;	BX = file handle
;	CX = byte count
;	DX = offset
;
; Outputs:
;	None (it exits through fail if the write fails)
;
; Modifies:
;	AX, SI, DI, ES
;
; Called by:
;	writesmall
;
DEFPROC	change
	push	cx
	mov	es,[block1]
	mov	di,dx
ch1:	not	byte ptr es:[di]
	inc	di
	loop	ch1
	push	dx
	call	seek
	pop	dx
	pop	cx
	mov	si,offset block1
	mov	ah,DOS_HDL_WRITE
	jmp	xfer
ENDPROC	change

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; print
;
; Prints the $-terminated string at DS:DX.
;
; Inputs:
;	DX -> string
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	alloc, fail, main
;
DEFPROC	print
	mov	ah,DOS_TTY_PRINT
	int	21h
	ret
ENDPROC	print

block1		dw	0
block2		dw	0
filename	db	"BUFTESTS.TMP",0
volume		db	"A:",0
above		db	"BUFTESTS block above 1Mb",13,10,'$'
passed		db	"BUFTESTS passed",13,10,'$'
failed		db	"BUFTESTS failed",13,10,'$'
	COMHEAP	0
CODE	ENDS
	end	main
