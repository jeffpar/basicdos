;
; BASIC-DOS Directory Listing Options
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The DIR options that aren't part of COMMAND's core: /S (subdirectories),
; /N, /T, and /Z (sorting by name, by date and time, or by size), and /R
; (reversing the sort).  This module is linked after INIT.OBJ (see CMD.LRF),
; so cmdDir reaches dirOpts through genUpper, which reports "Not enough
; memory" if only the core was loaded; the other procedures here are reached
; only when dirOpts has returned the flags that select them.
;
	DOSFFB equ 1
	DOSFUNC equ 1
	include	cmd.inc
	include	dircmd.inc

CODE    SEGMENT

	EXTNEAR	<dirFirst,dirTree,freeEnv,usageError>

        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE

;
; The stack space for a saved FFB (see dirSubs), and the layout of the block
; that dirSort fills with the matches: a header, followed by an entry for each
; match (FFB_ATTR through FFB_NAME of its FFB).
;
FFB_SAVE	equ	(size FFB + 1) AND NOT 1
SORT_NEXT	equ	0		; offset of the next entry for dirPull
SORT_COUNT	equ	2		; number of entries left for dirPull
SORT_STEP	equ	4		; dirPull's step (negated for /R)
SORT_LIMIT	equ	4		; end of the block, while it's filled
SORT_ENTRY	equ	6		; offset of the first entry
SORT_SIZE	equ	size FFB - FFB_ATTR

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirOpts
;
; Check DIR's /N, /R, /S, /T, and /Z switches, and convert them to DIRF_*
; flags.  Only one of /N, /T, and /Z can be used; /R without any of them has
; no effect.
;
; Inputs:
;	AL = PSP_LETTERS bits of /R, /S, and /T (DIRF_REV, DIRF_SUBS, and
;	DIRF_TIME), AH = 02h for /Z, 20h for /N
;
; Outputs:
;	If carry clear, AL = DIRF_* flags; otherwise, it's a usage error
;
; Modifies:
;	AX, DX
;
; Called by:
;	cmdDir (through genUpper)
;
DEFPROC	dirOpts
	shr	ah,1			; AH = DIRF_SIZE and DIRF_NAME bits
	or	al,ah			; AL = DIRF_* flags
	mov	ah,al
	and	ah,DIRF_NAME OR DIRF_SIZE OR DIRF_TIME; AH = the sort flags
	mov	dl,ah
	dec	dx
	and	dl,ah			; is more than one sort flag set?
	jz	do9			; no (carry clear)
	jmp	usageError
do9:	ret
ENDPROC	dirOpts

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirSubs
;
; For /S, list the matching files in each subdirectory of the directory that
; dirTree just listed (recursively, through dirTree).  Since every search uses
; the DTA, a directory's FFB is saved on the stack while its subdirectories
; are searched, and then restored to continue its own search.
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> end of the directory part of the filespec (in LINEBUF)
;	BP -> cmdDir's frame
;
; Outputs:
;	Carry set on error (AX = error code)
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	dirTree
;
DEFPROC	dirSubs
	push	di
	mov	ax,'*' OR ('.' SHL 8)
	stosw
	mov	ax,'*'
	stosw				; search "*.*" (all the entries)
	pop	di
	call	dirFirst
sb1:	jc	sb8			; no (more) entries
	test	ds:[PSP_DTA].FFB_ATTR,10h ; DIRATTR_SUBDIR?
	jz	sb7			; no
	cmp	ds:[PSP_DTA].FFB_NAME,'.'
	je	sb7			; it's "." or ".."
	push	di
	sub	sp,FFB_SAVE
	mov	si,PSP_DTA
	mov	di,sp
	mov	cx,FFB_SAVE SHR 1
	rep	movsw			; save the FFB
	mov	di,[di]			; DI -> end of the directory part
	lea	si,ds:[PSP_DTA].FFB_NAME
sb2:	lodsb
	stosb
	test	al,al
	jnz	sb2
	dec	di
	mov	al,[bx].PATH_CHAR
	stosb				; append the subdirectory and path char
	call	dirTree
	mov	si,sp
	mov	di,PSP_DTA
	mov	cx,FFB_SAVE SHR 1
	rep	movsw			; restore the FFB (carry unchanged)
	mov	sp,si
	pop	di
	jc	sb9
sb7:	mov	ah,DOS_DSK_FNEXT
	int	21h
	jmp	sb1
sb8:	clc
sb9:	ret
ENDPROC	dirSubs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirSort
;
; For /N, /T, or /Z, sort the matches of a search into a block, and get the
; first one (see dirPull).  The matches are counted, for the size of the
; block, and then found again, each one inserted after any entry whose key
; (its date and time, or its size) is the same or larger, so the largest come
; first, and matches with the same key stay in directory order; for /N, each
; one is inserted after any entry whose name is smaller, so names are in
; ascending order.  /R doesn't change the order, but makes dirPull get the
; entries from the last to the first.  The
; block's segment goes in EPB_ENVSEG (no program is running), so that freeEnv
; frees it, even if a CTRLC ends the listing (see ctrlc).
;
; Inputs:
;	AL = DIRF_* flags
;	BX -> CMDHEAP
;	BP -> cmdDir's frame
;	DTA -> FFB of the first match
;
; Outputs:
;	If carry clear, the DTA contains the first sorted match; otherwise,
;	AX = error code
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	dirHeader
;
DEFPROC	dirSort
	test	al,DIRF_EMPTY		; is there anything to sort?
	jz	so1			; yes
	ret				; no (carry clear)
so1:	push	bp
	push	di
	push	es
	push	ax			; save the DIRF_* flags
	push	bx
;
; Count the matches (the first is already in the DTA), adding up the size of
; the block: its header and an entry for each, rounded up to a paragraph.
;
	mov	si,SORT_ENTRY + 15
so2:	add	si,SORT_SIZE		; does the block exceed 64K?
	jc	so4			; yes
	mov	ah,DOS_DSK_FNEXT
	int	21h
	jnc	so2
	mov	cl,4
	mov	bx,si
	shr	bx,cl			; BX = # of paragraphs
	mov	ax,DOS_MEM_ALLOC SHL 8
	int	21h			; AX = segment of the block
	jnc	so5
so3:	pop	bx
	pop	cx			; (the DIRF_* flags)
	pop	es
	pop	di
	pop	bp
	ret				; (carry set)
so4:	mov	ax,ERR_NOMEMORY
	jmp	so3
so5:	pop	bx
	push	bx			; BX -> CMDHEAP again
	mov	[bx].EXECDATA.EPB_ENVSEG,ax
	mov	es,ax
	sub	si,15
	mov	es:[SORT_LIMIT],si
	mov	word ptr es:[SORT_COUNT],0
	call	dirFirst		; find the first match again
	jnc	so6
	call	dirFree			; free the block (carry set)
	jmp	so3
so6:	mov	bp,sp
	mov	al,[bp+2]		; AL = DIRF_* flags
	xor	bx,bx			; BX = 0 for /N (names are compared)
	test	al,DIRF_NAME
	jnz	so6a
	mov	bl,FFB_DATE - FFB_ATTR	; BX = offset of the key's high word
	test	al,DIRF_SIZE
	jz	so6a
	mov	bl,FFB_SIZE + 2 - FFB_ATTR
so6a:	push	es
	pop	ds			; DS -> the block
	mov	bp,SORT_ENTRY		; BP = end of the entries
;
; Insert each match: move every entry with a smaller key (or for /N, a larger
; name) up a slot, starting with the last, and copy the match into the slot
; below the first entry that isn't.
;
so7:	mov	ax,word ptr ss:[bx+PSP_DTA+FFB_ATTR-2]
	mov	dx,word ptr ss:[bx+PSP_DTA+FFB_ATTR]; DX:AX = the match's key
	mov	di,bp			; DI -> the slot after the last entry
so8:	cmp	di,SORT_ENTRY		; is there an entry before this slot?
	je	so8d			; no
	lea	si,[di-SORT_SIZE]	; SI -> the entry before it
	test	bx,bx			; /N?
	jz	so8c			; yes
	cmp	[bx+si],dx
	jne	so8a
	cmp	[bx+si-2],ax
so8a:	jae	so8d			; its key isn't smaller
so8b:	mov	cx,SORT_SIZE SHR 1
	rep	movsw			; move it up a slot
	lea	di,[si-SORT_SIZE]	; DI -> the slot it was in
	jmp	so8
;
; Compare the entry's name with the match's (names in a directory are never
; the same, so they differ by the first null, at the latest).
;
so8c:	push	si
	push	di
	push	es
	push	ss
	pop	es
	add	si,FFB_NAME - FFB_ATTR	; DS:SI -> the entry's name
	mov	di,PSP_DTA + FFB_NAME	; ES:DI -> the match's name
	mov	cx,size FFB - FFB_NAME
	repe	cmpsb
	pop	es
	pop	di
	pop	si
	jbe	so8d			; its name isn't larger
	jmp	so8b
so8d:	push	ds
	push	ss
	pop	ds
	mov	si,PSP_DTA + FFB_ATTR
	mov	cx,SORT_SIZE SHR 1
	rep	movsw			; copy the match into the slot
	pop	ds
	inc	word ptr ds:[SORT_COUNT]
	add	bp,SORT_SIZE
	cmp	bp,ds:[SORT_LIMIT]	; is the block full? (eg, another
	jae	so9			; session added a match)
	mov	ah,DOS_DSK_FNEXT
	int	21h
	jnc	so7
so9:	push	ss
	pop	ds
	pop	bx			; BX -> CMDHEAP
	pop	ax			; AL = DIRF_* flags
	mov	cx,SORT_SIZE
	mov	si,SORT_ENTRY		; SI -> the first entry
	test	al,DIRF_REV		; /R?
	jz	so9a			; no
	neg	cx
	lea	si,[bp-SORT_SIZE]	; SI -> the last entry
so9a:	mov	es:[SORT_NEXT],si
	mov	es:[SORT_STEP],cx
	pop	es
	pop	di
	pop	bp			; (fall into dirPull)
ENDPROC	dirSort

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirPull
;
; Copy the next entry of dirSort's block into the DTA, or if there are no
; more, free the block (dirFree just frees it).
;
; Inputs:
;	BX -> CMDHEAP
;
; Outputs:
;	Carry clear if the DTA contains the next entry; otherwise, carry set
;	(and the block was freed)
;
; Modifies:
;	AX, SI
;
; Called by:
;	dirList, dirSort (falls into it, and via dirFree)
;
DEFPROC	dirPull
	push	cx
	push	di
	push	es
	mov	es,[bx].EXECDATA.EPB_ENVSEG
	dec	word ptr es:[SORT_COUNT]; are there any entries left?
	stc
	js	pl8			; no
	mov	si,es:[SORT_NEXT]
	mov	ax,es:[SORT_STEP]
	add	es:[SORT_NEXT],ax
	push	ds
	push	es
	pop	ds
	push	ss
	pop	es
	mov	di,PSP_DTA + FFB_ATTR
	mov	cx,SORT_SIZE SHR 1
	rep	movsw			; copy the entry into the DTA
	pop	ds
	clc
pl8:	pop	es
	pop	di
	pop	cx
	jnc	pl9
	DEFLBL	dirFree,near
	push	bp
	mov	bp,bx
	call	freeEnv			; free the block
	pop	bp
	stc
pl9:	ret
ENDPROC	dirPull

CODE	ENDS

	end
