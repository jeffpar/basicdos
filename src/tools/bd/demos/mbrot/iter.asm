;
; Mandelbrot Iteration and Drawing Functions for MBROT.C
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The inner loops of MBROT.C (small model), using fixed-point numbers instead
; of doubles: a 16-bit number is in units of 1/4096, and a 32-bit one is in
; units of 1/2^28, so both can be anything from -8 up to 8.  Assemble it with
; /MX, since C's names are case-sensitive.
;
; Both loops start with z = c, the point, which is what the first iteration
; always produces, and end with one of these:
;
;   - |z| is 2 or more, so the point isn't in the set, and the result is the
;     number of iterations that took;
;   - the limit is reached, which is the result; or
;   - z has a value that it had before, so it will only repeat the values since
;     then, without ever reaching 2, and the result is the limit, too.  That's
;     how most points in the set end.  The value we compare z to is replaced
;     after 8 iterations, 16, 32, etc, so a cycle of any length is found.
;
_TEXT	segment	word public 'CODE'
_TEXT	ends
_DATA	segment	word public 'DATA'
_DATA	ends
DGROUP	group	_DATA

_DATA	segment

cx0	dw	0,0			; the point (x and y)
cy0	dw	0,0
za	dw	0,0			; z (a and b), for iter32
zb	dw	0,0
oa	dw	0,0			; z's older value
ob	dw	0,0
sq	dw	0,0			; a*a, for iter32
ul	dw	0			; low words of |a| and |b|, for iter32
vl	dw	0
next	dw	0			; iteration that replaces oa and ob
limit	dw	0
sign	db	0

	public	_gfxentry,_gfxmem,_gfxformat
_gfxentry dd	0			; far entry for drawing (see fill)
_gfxmem	dw	0			; the console's video memory
_gfxformat db	0			; the mode's format (WGW_* in sm.inc)

_DATA	ends

_TEXT	segment
	assume	cs:_TEXT, ds:DGROUP, ss:DGROUP

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; unsigned iter16(int x, int y, unsigned limit)
;
; In the loop, SI and DI are a and b times 4 (which overflow if either one is 2
; or more), so that the high word of a product is in units of 1/4096, too.
;
	public	_iter16
_iter16	proc	near
	push	bp
	mov	bp,sp
	push	si
	push	di
	mov	si,[bp+4]
	mov	[cx0],si
	mov	di,[bp+6]
	mov	[cy0],di
	mov	ax,[bp+8]
	mov	[limit],ax
	mov	[oa],8000h		; (a and b are never this)
	mov	[next],8
	mov	bp,1			; BP = # of iterations
is1:	add	si,si
	jo	is9
	add	si,si
	jo	is9
	add	di,di
	jo	is9
	add	di,di
	jo	is9
	mov	ax,si
	imul	si
	mov	bx,ax
	mov	cx,dx			; CX:BX = a*a
	mov	ax,di
	imul	di			; DX:AX = b*b
	sub	bx,ax
	sbb	cx,dx			; CX:BX = a*a - b*b
	add	ax,ax
	adc	dx,dx
	add	ax,bx
	adc	dx,cx			; DX:AX = a*a + b*b
	cmp	dx,4000h		; is that 4 or more?
	jae	is9			; yes
	cmp	bp,[limit]
	jae	is9
	inc	bp
	mov	ax,si
	imul	di
	add	ax,ax
	adc	dx,dx
	add	dx,[cy0]
	mov	di,dx			; b = 2*a*b + y
	add	cx,[cx0]
	mov	si,cx			; a = a*a - b*b + x
	cmp	si,[oa]
	je	is4
is2:	cmp	bp,[next]
	jne	is1
	mov	[oa],si
	mov	[ob],di
	shl	[next],1
	jmp	is1
is4:	cmp	di,[ob]
	jne	is2
	mov	bp,[limit]
is9:	xchg	ax,bp
	pop	di
	pop	si
	pop	bp
	ret
_iter16	endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; unsigned iter32(long x, long y, unsigned limit)
;
; The same loop, with 32-bit numbers.  SI and DI are the high words of |a| and
; |b| times 4, and the products of two low words, which are too small to
; matter, are ignored.
;
	public	_iter32
_iter32	proc	near
	push	bp
	mov	bp,sp
	push	si
	push	di
	mov	ax,[bp+4]
	mov	[cx0],ax
	mov	[za],ax
	mov	ax,[bp+6]
	mov	[cx0+2],ax
	mov	[za+2],ax
	mov	ax,[bp+8]
	mov	[cy0],ax
	mov	[zb],ax
	mov	ax,[bp+10]
	mov	[cy0+2],ax
	mov	[zb+2],ax
	mov	ax,[bp+12]
	mov	[limit],ax
	mov	[oa+2],8000h		; (a and b are never this)
	mov	[next],8
	mov	bp,1			; BP = # of iterations
	jmp	short il1
il9:	xchg	ax,bp
	pop	di
	pop	si
	pop	bp
	ret
il1:	mov	ax,[za]
	mov	dx,[za+2]
	mov	bl,dh
	call	abs4
	jae	il9			; |a| is 2 or more
	mov	[ul],ax
	mov	si,dx			; SI:ul = |a|
	mov	ax,[zb]
	mov	dx,[zb+2]
	xor	bl,dh
	mov	[sign],bl		; sign = sign of a*b
	call	abs4
	jae	il9			; |b| is 2 or more
	mov	[vl],ax
	mov	di,dx			; DI:vl = |b|
	mov	ax,[ul]
	mul	si
	add	ax,ax
	adc	dx,dx
	mov	bx,dx
	mov	ax,si
	mul	si
	add	ax,bx
	adc	dx,0
	mov	[sq],ax
	mov	[sq+2],dx		; sq = a*a
	mov	ax,[vl]
	mul	di
	add	ax,ax
	adc	dx,dx
	mov	bx,dx
	mov	ax,di
	mul	di
	add	bx,ax
	adc	dx,0
	mov	cx,dx			; CX:BX = b*b
	mov	ax,bx
	add	ax,[sq]
	adc	dx,[sq+2]
	cmp	dx,4000h		; is a*a + b*b 4 or more?
	jae	il9			; yes
	cmp	bp,[limit]
	jae	il9
	inc	bp
	mov	ax,[sq]
	mov	dx,[sq+2]
	sub	ax,bx
	sbb	dx,cx
	add	ax,[cx0]
	adc	dx,[cx0+2]
	mov	[za],ax
	mov	[za+2],dx		; a = a*a - b*b + x
	mov	ax,[vl]
	mul	si
	mov	bx,dx
	mov	ax,[ul]
	mul	di
	add	bx,dx
	mov	ax,si
	mul	di
	add	ax,bx
	adc	dx,0
	add	ax,ax
	adc	dx,dx			; DX:AX = |2*a*b|
	test	[sign],80h
	jz	il2
	call	negate
il2:	add	ax,[cy0]
	adc	dx,[cy0+2]
	mov	[zb],ax
	mov	[zb+2],dx		; b = 2*a*b + y
	mov	cx,[za]
	mov	bx,[za+2]
	cmp	cx,[oa]
	jne	il3
	cmp	bx,[oa+2]
	jne	il3
	cmp	ax,[ob]
	jne	il3
	cmp	dx,[ob+2]
	jne	il3
	mov	bp,[limit]
	jmp	il9
il3:	cmp	bp,[next]
	jne	il4
	mov	[oa],cx
	mov	[oa+2],bx
	mov	[ob],ax
	mov	[ob+2],dx
	shl	[next],1
il4:	jmp	il1
_iter32	endp

;
; Returns |DX:AX| times 4 in DX:AX, with carry clear if |DX:AX| is 2 or more.
;
abs4	proc	near
	call	abs32
	add	ax,ax
	adc	dx,dx
	add	ax,ax
	adc	dx,dx
	cmc
	jnc	ab9			; (it was 4 or more)
	cmp	dx,8000h
ab9:	ret
abs4	endp

;
; Returns |DX:AX| in DX:AX.
;
abs32	proc	near
	test	dx,dx
	jns	ab1
negate:	neg	dx
	neg	ax
	sbb	dx,0
ab1:	ret
abs32	endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; long mul32(long a, long b)
;
; Returns a*b, which must be from -8 up to 8, in units of 1/2^28.
;
	public	_mul32
_mul32	proc	near
	push	bp
	mov	bp,sp
	push	si
	push	di
	mov	ax,[bp+4]
	mov	dx,[bp+6]
	mov	bl,dh
	call	abs32
	mov	si,ax
	mov	di,dx			; DI:SI = |a|
	mov	ax,[bp+8]
	mov	dx,[bp+10]
	xor	bl,dh
	mov	[sign],bl
	call	abs32
	mov	bp,ax
	mov	bx,dx			; BX:BP = |b|
	mov	ax,di
	mul	bp
	mov	bp,ax
	mov	cx,dx			; CX:BP = a's high * b's low
	mov	ax,si
	mul	bx
	add	bp,ax
	adc	cx,dx			; plus a's low * b's high
	mov	ax,di
	mul	bx
	add	ax,cx
	adc	dx,0			; DX:AX:BP = |a*b| in units of 1/2^24
	mov	cx,4
mu1:	add	bp,bp
	adc	ax,ax
	adc	dx,dx
	loop	mu1
	test	[sign],80h
	jz	mu2
	call	negate
mu2:	pop	di
	pop	si
	pop	bp
	ret
_mul32	endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; void fill(int x, int y, int width, int color)
;
; Draws part of a row in real mode, where there's no GFX.DLL: on BASIC-DOS,
; with a WGFX (see sm.inc) for the console's far entry for drawing, as BASIC's
; graphics commands do, or a request if the entry sets carry (we have to wait
; until the console has the screen); on any other DOS, with the BIOS.
;
	public	_fill
_fill	proc	near
	push	bp
	mov	bp,sp
	push	si
	push	di
	mov	cx,[bp+4]
	mov	dx,[bp+6]
	mov	di,[bp+8]
	mov	al,[bp+10]
	cmp	word ptr [_gfxentry+2],0
	je	fi3
	sub	bx,bx
	push	bx			; WG_LEN (there's no data)
	push	bx			; WG_DATA
	push	bx
	push	ax			; WG_COLOR and WG_SKIP
	mov	ax,639
	push	ax			; WG_VY2 and WG_VX2 (the entire screen)
	push	ax
	sub	ax,ax
	push	ax			; WG_VY1 and WG_VX1
	push	ax
	push	dx			; WG_Y2
	add	di,cx
	dec	di
	push	di			; WG_X2
	push	dx			; WG_Y1
	push	cx			; WG_X1
	mov	al,[_gfxformat]
	mov	ah,1			; WGF_FILL
	push	ax			; WG_WIN and WG_FUNC
	mov	si,sp			; DS:SI -> WGFX
	mov	es,[_gfxmem]
	call	[_gfxentry]
	jnc	fi9
	mov	ax,44DCh		; IOCTL_GETCHAR
	mov	bx,1
	mov	cx,0FF00h		; DRAW_GFX
	int	21h
	jmp	short fi9
fi3:	mov	bh,0
fi4:	push	ax
	mov	ah,0Ch			; write a pixel
	int	10h
	pop	ax
	inc	cx
	dec	di
	jnz	fi4
fi9:	lea	sp,[bp-4]
	pop	di
	pop	si
	pop	bp
	ret
_fill	endp

_TEXT	ends
	end
