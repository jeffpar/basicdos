;
; BASIC-DOS LAN Manager Passwords
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Included by smb.asm and server.asm (in their CODE segments), which are the
; two ends of a LANMAN 1.0 connection: the client sends lm_resp's result, and
; the server compares it with its own.  Each one defines LM_KEY, a work area
; of LM_WORK bytes.
;
LM_LEN		equ	24		; length of lm_resp's result
;
; The work area: 3 keys, the challenge, the result, and DES's bits (see des),
; each in a byte, in this order.
;
LM_CHAL		equ	LM_KEY + 21
LM_OUT		equ	LM_CHAL + 8
KEY_BITS	equ	LM_OUT + LM_LEN
CD_BITS		equ	KEY_BITS + 56
L_BITS		equ	CD_BITS + 56
R_BITS		equ	L_BITS + 32
LM_WORK		equ	21 + 8 + LM_LEN + 56 + 56 + 32 + 32

LM_MAGIC	db	"KGS!@#$%"
DES_TBL		label	byte		; (see des)
		db	13,16,10,23,0,4,8,16,22,30
		db	0E0h,4Fh,0D7h,14h,2Eh,0F2h,0BDh,81h
		db	3Ah,0A6h,6Ch,0CBh,59h,95h,03h,78h
		db	4Fh,1Ch,0E8h,82h,0D4h,69h,21h,0B7h
		db	0F5h,0CBh,93h,7Eh,3Ah,0A0h,56h,0Dh
		db	2,27,14,5,20,9,12,27,1,17
		db	0F3h,1Dh,84h,0E7h,6Fh,0B2h,38h,4Eh
		db	9Ch,70h,21h,0DAh,0C6h,09h,5Bh,0A5h
		db	0Dh,0E8h,7Ah,0B1h,0A3h,4Fh,0D4h,12h
		db	5Bh,86h,0C7h,6Ch,90h,35h,2Eh,0F9h
		db	22,18,11,3,25,7,23,15,29,5
		db	0ADh,07h,90h,0E9h,63h,34h,0F6h,5Ah
		db	12h,0D8h,0C5h,7Eh,0BCh,4Bh,2Fh,81h
		db	0D1h,6Ah,4Dh,90h,86h,0F9h,38h,07h
		db	0B4h,1Fh,2Eh,0C3h,5Bh,0A5h,0E2h,7Ch
		db	15,6,26,19,12,1,25,19,9,0
		db	7Dh,0D8h,0EBh,35h,06h,6Fh,90h,0A3h
		db	14h,27h,82h,5Ch,0B1h,0CAh,4Eh,0F9h
		db	0A3h,6Fh,90h,06h,0CAh,0B1h,7Dh,0D8h
		db	0F9h,14h,35h,0EBh,5Ch,27h,82h,4Eh
		db	40,51,30,36,46,54,7,13,24,2
		db	2Eh,0CBh,42h,1Ch,74h,0A7h,0BDh,61h
		db	85h,50h,3Fh,0FAh,0D3h,09h,0E8h,96h
		db	4Bh,28h,1Ch,0B7h,0A1h,0DEh,72h,8Dh
		db	0F6h,9Fh,0C0h,59h,6Ah,34h,05h,0E3h
		db	29,39,50,44,32,47,3,28,10,18
		db	0CAh,1Fh,0A4h,0F2h,97h,2Ch,69h,85h
		db	06h,0D1h,3Dh,4Eh,0E0h,7Bh,53h,0B8h
		db	94h,0E3h,0F2h,5Ch,29h,85h,0CFh,3Ah
		db	7Bh,0Eh,41h,0A7h,16h,0D0h,0B8h,6Dh
		db	43,48,38,55,33,52,31,11,21,6
		db	4Dh,0B0h,2Bh,0E7h,0F4h,09h,81h,0DAh
		db	3Eh,0C3h,95h,7Ch,52h,0AFh,68h,16h
		db	16h,4Bh,0BDh,0D8h,0C1h,34h,7Ah,0E7h
		db	0A9h,0F5h,60h,8Fh,0Eh,52h,93h,2Ch
		db	45,41,49,35,28,31,4,26,14,20
		db	0D1h,2Fh,8Dh,48h,6Ah,0F3h,0B7h,14h
		db	0ACh,95h,36h,0EBh,50h,0Eh,0C9h,72h
		db	72h,0B1h,4Eh,17h,94h,0CAh,0E8h,2Dh
		db	0Fh,6Ch,0A9h,0D0h,0F3h,35h,56h,8Bh
DES_END		equ	$

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lm_resp
;
; Encrypts a password as LAN Manager does, so that only someone who knows it
; can answer the server's challenge (which is different for each connection):
; the password (upper-cased, and 14 bytes, padded with nulls) is two DES keys
; that encrypt LM_MAGIC, and the 16-byte result (padded with nulls) is three
; keys that encrypt the challenge.
;
; Inputs:
;	DS = ES = our data
;	BX -> password (null-terminated)
;	SI -> challenge (8 bytes)
;
; Outputs:
;	LM_OUT = result (LM_LEN bytes)
;
; Modifies:
;	Any
;
; Called by:
;	checkPass (server.asm), lan_connect (smb.asm)
;
DEFPROC	lm_resp
	ASSUMES	<DS,CODE>,<ES,CODE>
	mov	di,offset LM_KEY
	mov	cx,21
	mov	al,0
	rep	stosb
	mov	cl,4
	rep	movsw			; LM_CHAL = challenge
	mov	si,bx
	mov	di,offset LM_KEY
	mov	cl,14
lr1:	lodsb
	call	up_case
	stosb
	test	al,al
	loopnz	lr1
	mov	bx,offset LM_MAGIC
	mov	dl,2
	call	lr3			; encrypt LM_MAGIC with 2 keys
	mov	si,offset LM_OUT
	mov	di,offset LM_KEY
	mov	cx,8
	rep	movsw			; the 16 bytes are the next 3 keys
	mov	bx,offset LM_CHAL
	mov	dl,3
;
; lr3: encrypt 8 bytes at BX with DL keys at LM_KEY, to LM_OUT.
;
lr3:	mov	si,offset LM_KEY
	mov	di,offset LM_OUT
lr4:	push	bx
	push	dx
	push	si
	push	di
	call	des
	pop	di
	pop	si
	pop	dx
	pop	bx
	add	si,7
	add	di,8
	dec	dl
	jnz	lr4
	ret
ENDPROC	lm_resp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; des
;
; Encrypts 8 bytes with DES (FIPS 46), for lm_resp.  It's written for size,
; not speed (but 5 of these take only a fraction of a second on a PC): every
; bit is a byte (0 or 1), so that its permutations are byte moves.  Those that
; are regular (PC-1, IP, and its inverse) are computed, and the rest are in
; DES_TBL: for each of the 8 S-boxes, the 6 key bits (PC-2) and 4 output bits
; (the inverse of P) it uses, and its 64 values (4 bits each).  Two values in
; a byte are those whose inputs differ only in their last bit (if it's zero,
; it's the high one).
;
; Inputs:
;	DS = ES = our data
;	SI -> key (7 bytes, without parity bits)
;	BX -> data (8 bytes)
;	DI -> buffer for the encrypted data
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	lm_resp
;
DEFPROC	des
	ASSUMES	<DS,CODE>,<ES,CODE>
	push	di
	push	bx
;
; Put the key's bits in KEY_BITS, and then in CD_BITS, in PC-1's order.
;
	mov	di,offset KEY_BITS
	mov	dl,7
de1:	lodsb
	mov	ah,al
	mov	cx,8
de2:	mov	al,0
	shl	ah,1
	adc	al,al
	stosb
	loop	de2
	dec	dl
	jnz	de1
	mov	bx,offset KEY_BITS	; (and DI -> CD_BITS)
	mov	dx,(57 SHL 8) OR 49	; DL = C's 1st bit, DH = its wrap
de3:	mov	cx,28
de4:	mov	al,dl
	xlat
	stosb
	sub	dl,7
	jnc	de5
	add	dl,dh
	cmp	dx,(55 SHL 8) OR 52	; D's last 4 bits are an exception
	jne	de5
	mov	dl,24
de5:	loop	de4
	cmp	dh,55			; was that D?
	mov	dx,(55 SHL 8) OR 55
	jne	de3			; no
;
; Put the data's bits in L_BITS and R_BITS, in IP's order: a byte's bits go in
; a column of the 8 rows, beginning with the last column.
;
	pop	si
	add	di,7			; DI -> the last column of L_BITS
	mov	dl,8
de6:	lodsb
	mov	ah,al
	sub	bx,bx
	mov	cx,4
de7:	mov	al,0
	shl	ah,1
	adc	al,al
	mov	[bx+di+32],al
	mov	al,0
	shl	ah,1
	adc	al,al
	mov	[bx+di],al
	add	bx,8
	loop	de7
	dec	di
	dec	dl
	jnz	de6
;
; Do the 16 rounds, with DI -> L and BP -> R (which trade places after each).
; AX has a bit for each round, which is set if the key moves 2 bits.
;
	inc	di			; DI -> L_BITS
	mov	bp,offset R_BITS
	mov	ax,0011111101111110b
	mov	cx,16
de8:	push	cx
	shl	ax,1
	push	ax
	jnc	de9
	call	des_rot
de9:	call	des_rot
	mov	si,offset DES_TBL
	mov	dx,31			; DX = R's bit (begin with its last)
de10:	mov	cx,6
	sub	ax,ax			; AH = S-box's input
de11:	lodsb
	mov	bl,al
	mov	bh,0
	mov	al,[CD_BITS][bx]	; AL = key's bit
	mov	bx,dx
	and	bx,31
	add	bx,bp
	xor	al,[bx]			; combine it with R's
	inc	dx
	shr	al,1
	rcl	ah,1
	loop	de11
	dec	dx			; (the next 6 begin with the last 2)
	dec	dx
	lea	bx,[si+4]
	mov	al,ah
	shr	al,1			; carry set for the low value
	xlat
	jnc	de12
	mov	cl,4
	shl	al,cl
de12:	mov	ah,al			; AH = S-box's output (high 4 bits)
	mov	cx,4
de13:	lodsb
	mov	bl,al
	mov	bh,0
	mov	al,0
	shl	ah,1
	adc	al,al
	xor	[bx+di],al		; combine it with L's bit
	loop	de13
	add	si,32
	cmp	si,offset DES_END
	jb	de10
	xchg	di,bp
	pop	ax
	pop	cx
	loop	de8
;
; Collect the encrypted data's bits: the reverse of IP, with L and R swapped.
;
	pop	di
	mov	si,offset L_BITS + 7
	mov	dl,8
de14:	sub	bx,bx
	mov	cx,4
de15:	mov	al,[bx+si]
	shr	al,1
	rcl	ah,1
	mov	al,[bx+si+32]
	shr	al,1
	rcl	ah,1
	add	bx,8
	loop	de15
	mov	al,ah
	stosb
	dec	si
	dec	dl
	jnz	de14
	ret
ENDPROC	des

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; des_rot
;
; Rotates each half of CD_BITS left by one bit.
;
; Inputs:
;	DS = ES = our data
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	des
;
DEFPROC	des_rot
	ASSUMES	<DS,CODE>,<ES,CODE>
	push	di
	mov	di,offset CD_BITS
	call	dt1			; rotate C
	call	dt1			; and D
	pop	di
	ret
dt1:	mov	si,di
	lodsb
	mov	cx,27
	rep	movsb
	stosb				; DI -> the next half
	ret
ENDPROC	des_rot

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; up_case
;
; Converts a letter to upper case.
;
; Inputs:
;	AL = character
;
; Outputs:
;	AL = its upper-case form
;
; Modifies:
;	AL
;
; Called by:
;	lm_resp, sameName (srvcmd.asm), smb_open (smb.asm)
;
DEFPROC	up_case
	cmp	al,'a'
	jb	uc9
	cmp	al,'z'
	ja	uc9
	sub	al,20h
uc9:	ret
ENDPROC	up_case
