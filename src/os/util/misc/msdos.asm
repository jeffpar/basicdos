;
; BASIC-DOS Compatibility Utility
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Usage: MSDOS [program [arguments]]
;
; Runs a command (as "COMMAND /C program arguments", so it can be any
; command, including a BAT file), or a COMMAND shell if none is given, with
; DOS services that BASIC-DOS itself doesn't provide: so far, DOS_PSP_EXEC3
; (Load Overlay), which Borland C's exec functions use to replace a program
; with another.  In real mode, we hook INT 21h to provide them (on a stack
; of our own, since a caller's stack can be small), and BASIC-DOS unhooks us
; when we end, however we end (see psp_restvec).  In protected mode, there
; are no real-mode programs to need them (V86.COM provides them in a V86
; machine), so we just run the command.
;
	DOSPSP equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	devapi.inc
	include	dosapi.inc
	include	cpu.inc

OVL_STACK	equ	512		; the INT 21h hook's stack
OVL_RELOCS	equ	64		; relocations read at a time
DOS_STACK	equ	1024		; our own stack (with EXEC's frames)
TAIL_LEN	equ	size PSP - PSP_CMDTAIL	; a command tail's buffer
HEAP_LEN	equ	size EPB + TAIL_LEN + size EXEHDR + OVL_RELOCS*4 + \
			OVL_STACK + DOS_STACK

CODE    SEGMENT

	org	100h

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; MSDOS's entry point: builds COMMAND's command tail from ours, hooks INT 21h
; (in real mode), finds COMMAND (COMSPEC in our environment), runs it, and
; exits with its exit code.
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
;	DOS (runs the program)
;
        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE
DEFPROC	main
	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch character
	mov	si,PSP_CMDTAIL + 1
m1:	lodsb
	cmp	al,' '			; skip leading whitespace
	je	m1
	cmp	al,9
	je	m1
	cmp	al,dl			; a switch (we have none)?
	jne	m2			; no
;
; A usage error ends with exit code ERR_USAGE, so that COMMAND displays our
; usage, unless we have no parent, so we report it ourselves.
;
m1e:	cmp	word ptr ds:[PSP_PARENT],0	; do we have a parent?
	jne	m1f			; yes
	PRINTF	<"Usage error",13,10>
m1f:	mov	al,ERR_USAGE
	jmp	m9
;
; COMMAND's command tail is "/C" and our arguments, if there are any;
; otherwise, it's empty (so COMMAND is a shell, until EXIT).
;
m2:	dec	si			; SI -> the command, if any
	mov	di,offset dos_tail + 1
	cmp	al,CHR_RETURN		; no command?
	je	m3a			; right
	mov	ax,('C' SHL 8) OR '/'
	stosw
	mov	al,' '
	stosb
m3:	lodsb
	stosb
	cmp	al,CHR_RETURN		; the end of our arguments?
	jne	m3			; no
	dec	di			; DI -> its CHR_RETURN
m3a:	mov	byte ptr [di],CHR_RETURN
	xchg	ax,di
	sub	ax,offset dos_tail + 1	; AX = the tail's length
	cmp	ax,TAIL_LEN - 2		; too long for a command tail?
	ja	m1e			; yes
	mov	byte ptr [dos_tail],al
;
; In real mode, hook INT 21h.
;
	sub	sp,size SYSINFO
	mov	di,sp			; ES:DI -> SYSINFO (on the stack)
	mov	cl,-1
	DOSUTIL	QRYSCB			; get the system's SYSINFO
	mov	al,[di].SI_CPUFLAGS
	add	sp,size SYSINFO
	test	al,CPUF_PM		; protected mode?
	jnz	m5			; yes
	mov	ax,(DOS_MSC_GETVEC SHL 8) OR INT_DOSFUNC
	int	21h			; ES:BX = INT 21h vector
	mov	[old21]._OFF,bx
	mov	[old21]._SEG,es
	mov	dx,offset int21
	mov	ax,(DOS_MSC_SETVEC SHL 8) OR INT_DOSFUNC
	int	21h
;
; Find COMSPEC in our environment.
;
m5:	mov	cx,ds:[PSP_ENVSEG]
	jcxz	m5e			; we have no environment
	mov	es,cx
	sub	di,di			; ES:DI -> our environment
m5a:	cmp	byte ptr es:[di],0	; the end of it?
	je	m5e			; yes
	mov	si,offset COMSPEC
	mov	cx,COMSPEC_LEN
	repe	cmpsb			; "COMSPEC="?
	je	m6			; yes (ES:DI -> its value)
	dec	di			; (in case the mismatch was its null)
	mov	al,0
	mov	ch,4			; (CX >= 400h)
	repne	scasb			; skip to the next variable
	jmp	m5a
m5e:	mov	bp,ds
	mov	dx,offset COMMAND_COM	; BP:DX -> COMMAND_COM
	mov	ax,ERR_NOFILE
	jmp	short m7f
;
; Run COMMAND, with our environment, the command tail, and FCBs that EXEC
; builds from it (EPB_FCB1 offset -1).
;
m6:	mov	bp,es
	mov	dx,di			; BP:DX -> COMMAND's name
	mov	bx,offset dos_epb	; ES:BX -> EPB
	push	ds
	pop	es
	mov	[bx].EPB_ENVSEG,cx	; (CX = 0: a copy of ours)
	mov	[bx].EPB_CMDTAIL._OFF,offset dos_tail
	mov	[bx].EPB_CMDTAIL._SEG,ds
	mov	[bx].EPB_FCB1._OFF,-1
	mov	ds,bp
	ASSUME	DS:NOTHING
	mov	ax,DOS_PSP_EXEC
	int	21h			; run it
	push	cs
	pop	ds
	ASSUME	DS:CODE
	jc	m7
	mov	ah,DOS_PSP_RETCODE
	int	21h			; AL = its exit code
	jmp	short m9
m7:	cmp	ax,ERR_NOMEMORY		; not enough memory?
	jne	m7a			; no
	EPRINTF	<"Not enough memory">,<13,10>,ax
	jmp	short m8
m7a:	cmp	ax,ERR_NOFILE		; file not found?
	je	m7f			; yes
	cmp	ax,ERR_NOPATH		; path not found?
	je	m7f			; yes
	mov	cx,offset VERB_LOAD
	jmp	short m7g
m7f:	mov	cx,offset VERB_FIND
m7g:	EPRINTF	<"Unable to %s %ls">,<13,10>,ax,cx,dx,bp
m8:	mov	al,1
m9:	mov	ah,DOS_PSP_RETURN
	int	21h
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int21
;
; Our INT 21h hook: DOS_PSP_EXEC3 (see load_ovl) runs on our own stack (a
; caller like Borland C's exec has little more than 100 bytes, and DOS calls
; run on the caller's stack), unless another load is using it, and every
; other function goes to BASIC-DOS.
;
; Inputs:
;	AX = DOS function (and any other registers it takes)
;
; Outputs:
;	For DOS_PSP_EXEC3, carry set if error (AX = error code)
;
; Modifies:
;	AX (for DOS_PSP_EXEC3)
;
; Called by:
;	main (installs it)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	int21,far
	cmp	ax,DOS_PSP_EXEC3	; load an overlay?
	je	i2			; yes
i1:	jmp	cs:[old21]		; no, so BASIC-DOS does it
i2:	cmp	cs:[ovl_sp],0		; is another load using our stack?
	jne	i1			; yes (so BASIC-DOS reports it)
	mov	cs:[ovl_ss],ss		; (interrupts are off)
	mov	cs:[ovl_sp],sp
	push	cs
	pop	ss
	mov	sp,offset ovl_top
	sti
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	ds
	push	es
	call	load_ovl
	pop	es
	pop	ds
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	cli
	mov	ss,cs:[ovl_ss]
	mov	sp,cs:[ovl_sp]
	mov	cs:[ovl_sp],0
	sti
	ret	2			; return with load_ovl's carry
ENDPROC	int21

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_ovl (REG_AX = 4B03h)
;
; Loads a program (a COM or EXE file) as an overlay, as DOS_PSP_EXEC3 does:
; its image (an EXE's without its header) at the load segment, with an EXE's
; relocations adjusted by the relocation factor; there's no PSP, and no
; memory is allocated (eg, Borland C's exec loads a program over its own).
;
; Inputs:
;	DS:DX -> name of program
;	ES:BX -> parameter block (load segment, relocation factor)
;
; Outputs:
;	Carry set if error (AX = error code)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	int21
;
DEFPROC	load_ovl
	mov	ax,es:[bx]
	mov	cs:[ovl_seg],ax		; the load segment
	mov	ax,es:[bx+2]
	mov	cs:[ovl_fix],ax		; and the relocation factor
	mov	ax,DOS_HDL_OPENRO
	int	21h			; open the file
	jnc	lo1
	ret
lo1:	xchg	bx,ax			; BX = handle
	push	cs
	pop	ds
	ASSUME	DS:CODE
	mov	si,offset ovl_hdr	; DS:SI -> what an EXE header would be
	mov	dx,si
	mov	cx,size EXEHDR
	mov	ah,DOS_HDL_READ
	int	21h
	jc	lo2e
	sub	di,di			; DI = 0 (no header)
	cmp	ax,cx			; too short for an EXE?
	jb	lo3			; yes
	cmp	[si].EXE_SIG,SIG_EXE	; an EXE?
	jne	lo3			; no
	mov	ax,[si].EXE_NBLOCKS
	mov	cx,[si].EXE_NBLAST
	jcxz	lo2			; the last block is full
	dec	ax
lo2:	mov	dx,512
	mul	dx
	add	ax,cx
	adc	dx,0			; DX:AX = the file's length
	mov	di,[si].EXE_PARASHDR
	mov	cl,4
	shl	di,cl			; DI = the header's length
	sub	ax,di
	sbb	dx,0			; DX:AX = the image's length
	jmp	short lo4
lo2e:	jmp	lo11
lo3:	sub	ax,ax
	mov	[si].EXE_NRELOCS,ax	; (no relocations)
	dec	ax
	cwd				; DX:AX = -1 (all of a COM file)
lo4:	mov	[ovl_rem].LW,ax
	mov	[ovl_rem].HW,dx
	mov	dx,di
	sub	cx,cx			; CX:DX = the image's offset
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	jc	lo2e
	mov	ds,[ovl_seg]
	ASSUME	DS:NOTHING
lo5:	mov	cx,8000h		; read 32K at a time
	cmp	cs:[ovl_rem].HW,0
	jne	lo6
	cmp	cs:[ovl_rem].LW,cx
	jae	lo6
	mov	cx,cs:[ovl_rem].LW	; or whatever's left
	jcxz	lo7
lo6:	sub	dx,dx			; DS:DX -> next read location
	mov	ah,DOS_HDL_READ
	int	21h
	jc	lo2e
	sub	cs:[ovl_rem].LW,ax
	sbb	cs:[ovl_rem].HW,0
	cmp	ax,cx			; the end of the file?
	jb	lo7			; yes
	mov	ax,ds
	add	ax,800h			; add 32K of paras to segment
	mov	ds,ax
	jmp	lo5
;
; Add the relocation factor to each word that a relocation names (at the
; load segment plus the relocation's segment).
;
lo7:	push	cs
	pop	ds
	ASSUME	DS:CODE
	mov	di,[si].EXE_NRELOCS	; DI = relocations
	test	di,di			; any?
	jz	lo11			; no (carry clear)
	mov	dx,[si].EXE_OFFRELOC
	sub	cx,cx			; CX:DX = the relocations' offset
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	jc	lo11
lo8:	mov	cx,di
	cmp	cx,OVL_RELOCS
	jbe	lo9
	mov	cx,OVL_RELOCS
lo9:	sub	di,cx
	push	cx
	shl	cx,1
	shl	cx,1			; CX = their length
	mov	dx,offset ovl_buf
	mov	ah,DOS_HDL_READ
	int	21h
	pop	cx
	jc	lo11
	shr	ax,1
	shr	ax,1			; AX = relocations read
	cmp	ax,cx			; all of them?
	mov	ax,ERR_BADFORMAT
	jb	lo11			; no
	push	bx
	mov	bx,dx			; DS:BX -> relocations
lo10:	mov	si,[bx]._SEG
	add	si,[ovl_seg]
	mov	es,si
	mov	si,[bx]._OFF		; ES:SI -> word to relocate
	mov	ax,[ovl_fix]
	add	es:[si],ax
	add	bx,4
	loop	lo10
	pop	bx
	test	di,di			; any more?
	jnz	lo8			; yes (otherwise, carry clear)
lo11:	pushf
	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h			; close the file
	pop	ax
	popf
	ret
ENDPROC	load_ovl

	DEFLONG	old21,0			; the INT 21h vector we hooked
	DEFWORD	ovl_ss,0		; the caller's stack, while a load
	DEFWORD	ovl_sp,0		; uses ours (zero if none is)
	DEFWORD	ovl_seg,0		; its load segment
	DEFWORD	ovl_fix,0		; and relocation factor
	DEFLONG	ovl_rem,0		; bytes of its image left to read

	DEFSTR	COMSPEC,<"COMSPEC=">
COMSPEC_LEN	equ	$ - COMSPEC
	DEFSTR	COMMAND_COM,<"COMMAND.COM",0>
	DEFSTR	VERB_FIND,<"find",0>
	DEFSTR	VERB_LOAD,<"load",0>

	COMHEAP	<HEAP_LEN>	; COMHEAP (heap size) must be the last item

dos_epb		equ	$			; COMMAND's EPB
dos_tail	equ	dos_epb + size EPB	; and its command tail
ovl_hdr		equ	dos_tail + TAIL_LEN	; an overlay's header
ovl_buf		equ	ovl_hdr + size EXEHDR	; and its relocations
ovl_top		equ	ovl_buf + OVL_RELOCS*4 + OVL_STACK	; (its stack)

CODE	ENDS

	end	main
