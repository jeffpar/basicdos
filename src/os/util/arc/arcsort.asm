;
; BASIC-DOS Archive Sort Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; For DIR /N, /T, and /Z, listArc doesn't list anything until it has gone
; through the entire archive, and added a record (see addRec) to our block for
; each entry that it wants to list.  Then sortRecs sorts the records, and
; listArc gets each one's entry from the archive again, so a record has only
; the position of its entry and what we need to sort it.
;
	DOSFUNC equ 1
	include	macros.inc
	include	devapi.inc
	include	dosapi.inc
	include	arc.inc

CODE	segment word public 'CODE'

	EXTNEAR	<newDir>
	EXTWORD	<entLast,entTime,swFlags>
	EXTLONG	<entSize>
	EXTBYTE	<entName,pathChar>

	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:CODE

;
; The block starts with the first link of two lists: the records, and (with
; /S) the directories that they're in.  Records and directories follow, in
; the order that they were added.
;
SORT_RECS	equ	0
SORT_DIRS	equ	2
SORT_START	equ	4
SORT_PARAS	equ	0FFFh		; maximum size, in paragraphs

DIRREC		struc
DR_NEXT		dw	?		; 00h: next directory, or 0
DR_LEN		dw	?		; 02h: length of the name
DR_NAME		db	?		; 04h: name (ends with a path char
DIRREC		ends			; and a null, or just a null)

REC_MAX		equ	size DIRREC + NAME_LEN + 1 + size SORTREC

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sortInit
;
; Allocate the block: up to 64K of whatever memory is left (sortRecs frees
; the part that we don't use).
;
; Inputs:
;	None
;
; Outputs:
;	If carry set, AX = error code
;
; Modifies:
;	AX, BX, CX
;
; Called by:
;	listArc
;
DEFPROC	sortInit
	mov	bx,SORT_PARAS
	mov	ax,DOS_MEM_ALLOC SHL 8
	int	21h
	jnc	so1
	mov	ax,DOS_MEM_ALLOC SHL 8	; BX = largest size available
	int	21h
	jc	so9
so1:	mov	[sortSeg],ax
	mov	es,ax
	sub	ax,ax
	mov	es:[SORT_RECS],ax
	mov	es:[SORT_DIRS],ax
	push	ds
	pop	es
	mov	cl,4
	shl	bx,cl
	sub	bx,REC_MAX		; (carry set if it's too small)
	mov	[sortLimit],bx
	mov	ax,ERR_NOMEMORY
so9:	ret
ENDPROC	sortInit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; addRec
;
; Add a record for the current entry.
;
; A record's key is either its name, padded with nulls, or the complement of
; its time or size (zero for a subdirectory, as in a directory on a disk),
; with the high byte first, so any key is in order if its bytes are, and the
; newest (or largest) comes first.
;
; Inputs:
;	See pickEntry's outputs
;	recPos = position of the entry's header
;
; Outputs:
;	If carry set, AX = error code
;
; Modifies:
;	AX, BX, CX, SI, DI (and lastDir, with /S)
;
; Called by:
;	listArc
;
DEFPROC	addRec
	mov	ax,ERR_NOMEMORY
	mov	di,[sortEnd]
	cmp	[sortLimit],di		; is there room for anything?
	jb	so9			; no
	test	byte ptr [swFlags],SW_S
	jz	ar5			; (no directories)
	push	dx
	call	newDir			; a different directory than the last?
	je	ar4			; no
;
; Find the directory's record, or add one.
;
	mov	dx,[entLast]
	sub	dx,offset entName	; DX = length
	mov	es,[sortSeg]
	mov	di,SORT_DIRS
ar1:	mov	bx,di			; ES:BX -> link
	mov	di,es:[bx]
	test	di,di
	jz	ar2			; it's a new one
	cmp	es:[di].DR_LEN,dx
	jne	ar1
	push	di
	add	di,DR_NAME
	mov	si,offset entName
	mov	cx,dx
	cmp	cx,cx			; (in case the length is zero)
	repe	cmpsb
	pop	di
	jne	ar1
	jmp	short ar3
ar2:	mov	di,[sortEnd]
	mov	es:[bx],di
	push	di
	sub	ax,ax
	stosw				; DR_NEXT
	xchg	ax,dx
	stosw				; DR_LEN
	mov	si,offset entName
	xchg	cx,ax
	rep	movsb
	xchg	ax,cx
	stosb
	mov	[sortEnd],di
	pop	di
ar3:	mov	[recDir],di
ar4:	pop	dx
ar5:	mov	es,[sortSeg]
	mov	di,[sortEnd]
	mov	bx,[recLast]
	mov	es:[bx],di		; link this record to the last one
	mov	[recLast],di
	inc	[recCount]
	mov	si,offset recNew
	movsw				; REC_NEXT
	movsw				; REC_DIR
	movsw				; REC_POS
	movsw
	test	[swFlags],SW_N
	jz	ar7
	mov	cx,KEY_NAME
	mov	si,[entLast]
ar6:	lodsb
	stosb
	test	al,al
	jnz	ar6a
	dec	si
ar6a:	loop	ar6
	jmp	short ar9
ar7:	mov	si,offset entTime	; (and entDate)
	test	byte ptr [swFlags],SW_T
	jnz	ar8
	mov	si,offset entSize
ar8:	lodsw
	mov	cx,[si]			; CX:AX = date and time, or size
	test	dl,dl			; a subdirectory?
	jz	ar8a			; no
	sub	ax,ax
	sub	cx,cx
ar8a:	not	ax
	not	cx
	xchg	ch,cl
	xchg	ax,cx
	stosw
	xchg	ax,cx
	xchg	ah,al
	stosw
ar9:	mov	[sortEnd],di
	push	ds
	pop	es
	clc
	ret
ENDPROC	addRec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sortRecs
;
; Sort the records (a merge sort), and free the rest of the block.
;
; Inputs:
;	None
;
; Outputs:
;	SI -> first record in the block at sortSeg, or 0 if there aren't any
;
; Modifies:
;	AX, BX, CX, SI, DI
;
; Called by:
;	listArc
;
DEFPROC	sortRecs
	mov	es,[sortSeg]
	mov	bx,[sortEnd]
	add	bx,15
	mov	cl,4
	shr	bx,cl
	mov	ah,DOS_MEM_REALLOC
	int	21h
	push	es
	pop	ds			; DS = ES = the block
	mov	si,ds:[SORT_RECS]
	mov	cx,ss:[recCount]
	jcxz	sr1
	mov	ss:[recLast],si		; recLast -> next unsorted record
	call	sortList
sr1:	push	ss
	pop	ds
	push	ss
	pop	es
	ret
ENDPROC	sortRecs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sortList
;
; Remove records from the unsorted list, and sort them, by sorting each half
; of them and then merging the halves.
;
; Inputs:
;	CX = number of records (1 or more)
;	DS = ES = the block
;	recLast -> first unsorted record
;
; Outputs:
;	SI -> first sorted record
;	recLast -> next unsorted record
;
; Modifies:
;	AX, BX, CX, SI, DI
;
; Called by:
;	sortList, sortRecs
;
DEFPROC	sortList
	mov	si,ss:[recLast]
	mov	ax,cx
	shr	cx,1
	jnz	sl1
	xchg	ax,cx			; it's the only one (AX = 0)
	xchg	ax,[si].REC_NEXT
	mov	ss:[recLast],ax
	ret
sl1:	sub	ax,cx
	push	ax
	call	sortList
	pop	cx
	push	si
	call	sortList		; SI -> second list
	pop	di			; DI -> first list
	mov	bx,SORT_RECS		; BX -> link to set
sl2:	call	cmpRecs			; which record is next?
	jnc	sl3
	xchg	si,di			; the second list's
	mov	[bx],di
	mov	bx,di
	mov	di,[di].REC_NEXT
	xchg	si,di
	test	si,si
	jnz	sl2
	mov	[bx],di			; (the first list has the rest)
	jmp	short sl4
sl3:	mov	[bx],di
	mov	bx,di
	mov	di,[di].REC_NEXT
	test	di,di
	jnz	sl2
	mov	[bx],si
sl4:	mov	si,ds:[SORT_RECS]
	ret
ENDPROC	sortList

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmpRecs
;
; Compare two records.  Like DIR, /N sorts the directories by name, too;
; otherwise, they're in the order that they were found.  /R reverses the order
; of everything in a directory, but not the order of the directories.
;
; Inputs:
;	DI -> record
;	SI -> record that followed it in the archive
;	DS = ES = the block
;
; Outputs:
;	Carry set if the record at SI goes first
;
; Modifies:
;	AX, CX
;
; Called by:
;	sortList
;
DEFPROC	cmpRecs
	push	si
	push	di
	mov	ax,[di].REC_DIR
	mov	cx,[si].REC_DIR
	cmp	cx,ax			; the same directory?
	je	cr3			; yes
	test	ss:[swFlags],SW_N
	jnz	cr1
	cmp	cx,ax
	jmp	short cr9
cr1:	xchg	di,ax
	mov	si,cx
	add	di,DR_NAME
	add	si,DR_NAME
	mov	cx,-1
	repe	cmpsb			; (they can't be the same)
	mov	al,[si-1]
	mov	ah,[di-1]
	mov	cl,ss:[pathChar]	; a path char comes before anything
	cmp	ah,cl			; else in a name (so that, eg, "A\B"
	je	cr9			; comes before "A-B")
	cmp	al,cl
	stc
	je	cr9
	cmp	al,ah
	jmp	short cr9
cr3:	mov	cx,KEY_NAME
	test	ss:[swFlags],SW_N
	jnz	cr4
	mov	cl,4
cr4:	add	si,REC_KEY
	add	di,REC_KEY
	repe	cmpsb
	sbb	al,al			; AL = 0FFh if carry was set
	test	byte ptr ss:[swFlags],SW_R
	jz	cr5
	not	al			; (which also reverses equal keys)
cr5:	shl	al,1			; restore (or complement) the carry
cr9:	pop	di
	pop	si
	ret
ENDPROC	cmpRecs

	even
	DEFWORD	sortSeg,0		; segment of the block
sortEnd		dw	SORT_START	; end of what's in it
sortLimit	dw	0		; largest sortEnd with enough room left
recCount	dw	0		; number of records
recLast		dw	SORT_RECS	; -> last record (see sortRecs, too)
;
; The start of a new SORTREC (see addRec)
;
recNew		dw	0		; REC_NEXT
recDir		dw	0		; REC_DIR (0 without /S)
	DEFLONG	recPos,0		; REC_POS

CODE	ends

	end
