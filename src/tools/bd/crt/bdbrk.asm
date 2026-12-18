;
; BASIC-DOS brkctl for Microsoft C Programs
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; This replaces the brkctl module in Microsoft's C libraries (see BDCRT0.ASM),
; which the heap (malloc and _fmalloc) uses to get more memory.  Microsoft's
; grows DGROUP, when the heap is full, by resizing the program's memory block
; with segment arithmetic, which protected mode can't do (and the loader
; gives DGROUP a block of its own, of a fixed size), so a malloc that DGROUP
; had no room for could fault instead of returning NULL.  This one fails
; instead; it's otherwise the same.  Assemble it with /MX, and /DMEM_S,
; /DMEM_M, /DMEM_C, or /DMEM_L for the memory model:
;
;	MASM5 /MX /DMEM_S BDBRK.ASM,BRKCTL.OBJ;
;
; void far *_brkctl(unsigned cmd, long incr, void far *seg)
;
; With cmd = 1, it adds incr bytes to segment seg (one of the segments in
; __abrktb, whose first is DGROUP), with cmd = 2, it allocates a segment of
; incr bytes, and with cmd = 0, it adds them to the last segment allocated,
; or allocates one if that fails (or there's none).  It returns the address
; of the new bytes, or -1 (FFFF:FFFFh) if it can't (or incr is 64K or more).
;
; sizeC is set on every pass (not with IFNDEF, which is true on the first
; pass only), since MASM5 otherwise assembles the expressions that use it as
; forward references on the second.
;
sizeC	=	0
IFDEF	MEM_M
sizeC	=	1
ENDIF
IFDEF	MEM_L
sizeC	=	1
ENDIF

BK_CMD	equ	4 + sizeC * 2		; the parameters' offsets from BP
BK_INCR	equ	BK_CMD + 2
BK_SEG	equ	BK_INCR + 6

_TEXT	segment	byte public 'CODE'
_TEXT	ends
_DATA	segment	word public 'DATA'
	extrn	__abrkp:word,__abrktb:word,__abrktbe:word,__asizds:word
_DATA	ends

DGROUP	group	_DATA

_TEXT	segment
	assume	cs:_TEXT,ds:DGROUP

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; _brkctl
;
; void far *_brkctl(unsigned cmd, long incr, void far *seg)
;
; Adds incr bytes to a segment, or allocates a segment of incr bytes, as cmd
; says (see above).
;
; Inputs:
;	cmd, incr, and seg on the stack (at BP+BK_CMD, BK_INCR, and BK_SEG)
;
; Outputs:
;	DX:AX = the new bytes' address, or -1 (FFFF:FFFFh) if it can't
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	C library (malloc and _fmalloc's heap code)
;
	public	_brkctl
IF	sizeC
_brkctl	proc	far
ELSE
_brkctl	proc	near
ENDIF
	push	bp
	mov	bp,sp
	push	si
	push	di
	push	es
	cmp	word ptr [bp+BK_INCR+2],0	; is incr 64K or more?
	jne	bk8				; yes
	mov	di,offset DGROUP:__abrktb
	mov	dx,[bp+BK_INCR]
	mov	ax,[bp+BK_CMD]
	dec	ax				; cmd 1?
	jnz	bk1				; no
	mov	cx,[bp+BK_SEG]
	call	grow
	jc	bk8
	jmp	short bk9
bk1:	mov	si,[__abrkp]			; SI -> the last segment
	dec	ax				; cmd 2?
	jz	bk2				; yes
	cmp	si,di				; is there one?
	je	bk2				; no
	mov	cx,[si+2]
	push	si
	call	grow
	pop	si
	jnc	bk9
bk2:	add	si,4
	cmp	si,offset DGROUP:__abrktbe	; is there room for another?
	jae	bk8				; no
	or	dx,dx
	jz	bk8
	mov	bx,dx
	add	bx,15
	rcr	bx,1
	mov	cl,3
	shr	bx,cl				; BX = # of paragraphs
	mov	ah,48h
	int	21h				; AX = the new segment
	jc	bk8
	xchg	dx,ax
	mov	[si],ax
	mov	[si+2],dx
	mov	[__abrkp],si
	xor	ax,ax				; DX:AX = its address
	jmp	short bk9
bk8:	mov	ax,-1
	cwd
bk9:	pop	es
	pop	di
	pop	si
	mov	sp,bp
	pop	bp
	ret
_brkctl	endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; grow
;
; Adds DX bytes to segment CX, which must be in __abrktb (DI).  DGROUP (the
; first) can't grow, so there must be room for them in the heap (__asizds is
; the offset of its last byte); any other segment is resized.
;
; Inputs:
;	CX = segment
;	DX = number of bytes
;	DI -> __abrktb
;
; Outputs:
;	Carry clear if success, DX:AX = the bytes' address
;	Carry set if it can't
;
; Modifies:
;	AX, BX, DX, SI, ES
;
; Called by:
;	_brkctl
;
grow	proc	near
	mov	si,di
gr1:	cmp	[si+2],cx			; this segment?
	je	gr2				; yes
	add	si,4
	cmp	si,offset DGROUP:__abrktbe
	jne	gr1
	stc					; it's not in the table
	ret
gr2:	mov	bx,dx
	add	bx,[si]				; BX = the segment's new end
	jc	gr9
	mov	dx,bx
	mov	es,cx
	cmp	si,di				; DGROUP?
	jne	gr3				; no
	cmp	[__asizds],bx			; is there room in the heap?
	jae	gr4				; yes
	ret					; no (and carry is set)
gr3:	add	bx,15
	rcr	bx,1
	shr	bx,1
	shr	bx,1
	shr	bx,1				; BX = # of paragraphs
	mov	ah,4Ah
	int	21h				; resize segment ES
	jc	gr9
gr4:	xchg	dx,ax
	xchg	ax,[si]				; AX = the segment's old end
	mov	dx,cx
gr9:	ret
grow	endp

_TEXT	ends

	end
