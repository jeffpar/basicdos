;
; BASIC-DOS Directory Listing Options
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The DIR options that aren't part of COMMAND's core: /S (subdirectories), /N,
; /T, and /Z (sorting by name, by date and time, or by size), /R (reversing the
; sort), /F (full names only), and /V (verifying the files, and printing their
; CRCs).  This module is linked after INIT.OBJ (see CMD.LRF), so cmdDir reaches
; dirOpts through genUpper, which reports "Not enough memory" if only the core
; was loaded; the other procedures here (but for dirSum) are reached only when
; dirOpts has returned the flags that select them.
;
	DOSFFB equ 1
	DOSFUNC equ 1
	include	cmd.inc
	include	dircmd.inc

CODE    SEGMENT

	EXTNEAR	<closeInput,dirFirst,dirNoSum,dirTree,fileError,freeEnv>
	EXTNEAR	<openInput,printCRLF,usageError>
	EXTBYTE	<VERB_READ>

        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE

;
; The stack space for a saved FFB (see dirSubs), and the layout of the block
; that dirSort fills with the matches: a header, followed by an entry for each
; match (FFB_ATTR through FFB_NAME of its FFB).
;
FFB_SAVE	equ	(size FFB + 1) AND NOT 1
;
; For /N, dirSubs keeps two names on the stack, after the end of the directory
; part of the filespec: the last subdirectory listed, and the smallest name
; after it found so far.
;
SUB_NAME	equ	(size FFB - FFB_NAME + 1) AND NOT 1
SUB_LAST	equ	2		; offset of the last name listed
SUB_BEST	equ	SUB_LAST + SUB_NAME ; offset of the smallest name found
SORT_NEXT	equ	0		; offset of the next entry for dirPull
SORT_COUNT	equ	2		; number of entries left for dirPull
SORT_STEP	equ	4		; dirPull's step (negated for /R)
SORT_LIMIT	equ	4		; end of the block, while it's filled
SORT_SUM	equ	6		; end of the entries (see dirSum)
SORT_ENTRY	equ	8		; offset of the first entry
SORT_SIZE	equ	size FFB - FFB_ATTR
;
; For /V, dirSum needs a CRC table and a buffer, in a block of its own, or if
; the matches are sorted, at the end of their block.
;
SUM_TABLE	equ	256 * 4
SUM_BUFFER	equ	2000h
SUM_SIZE	equ	SUM_TABLE + SUM_BUFFER

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirOpts
;
; Check DIR's /F, /N, /R, /S, /T, /V, and /Z switches, and convert them (but
; for /V; see dirSum) to DIRF_* flags.  Only one of /N, /T, and /Z can be used,
; and only one of /F, /V, and /W; /R without a sort option has no effect.
;
; Inputs:
;	AL = PSP_LETTERS bits of /F or /V, /R, /S, and /T (DIRF_FULL, DIRF_REV,
;	DIRF_SUBS, and DIRF_TIME), AH = 02h for /Z, 20h for /N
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
	jnz	do8			; yes
	test	al,DIRF_FULL		; /F or /V? (carry clear)
	jz	do9			; no
	TESTSW	<'W'>			; /W, too?
	jnz	do8			; yes
	TESTSW	<'V'>			; /V? (carry clear)
	jz	do9			; no
	and	al,NOT DIRF_FULL
	TESTSW	<'F'>			; /F, too? (carry clear)
	jz	do9			; no
do8:	jmp	usageError
do9:	ret
ENDPROC	dirOpts

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirFull
;
; For /F, list the matches of a search (the first of which is in the DTA)
; by their full names (eg, "A:\BD\DEMOS\DALEKS.BAS"), one per line, with no
; header or totals, and without "." and "..".  For /N, /T, or /Z, the matches
; are sorted first (see dirSort).  An empty root directory (DIRF_EMPTY) lists
; nothing.
;
; Inputs:
;	BX -> CMDHEAP
;	BP -> cmdDir's frame
;	DTA -> FFB of the first match
;
; Outputs:
;	Carry set on error (AX = error code)
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	dirList
;
DEFPROC	dirFull
	test	DIR_FLAGS,DIRF_EMPTY	; is there anything to list?
	jnz	df9			; no (carry clear)
	push	di
;
; Build the prefix of every full name (the drive, the directory's path, and
; a path char after each) in LINEBUF, past the filespec: GETCWD puts the path
; (with no leading path char, and 64 bytes at most) at the end of LINEBUF,
; after room for "d:" and a path char.
;
	lea	si,[bx].LINEBUF+191	; DS:SI -> 64-byte path buffer
	mov	dl,0FFh			; DL = 0FFh (the FFB's directory)
	mov	ah,DOS_DSK_GETCWD
	int	21h
	jc	df8
	lea	di,[si-3]		; DI -> the prefix
	mov	al,ds:[PSP_DTA].FFB_DRIVE
	add	al,'A'
	mov	ah,':'
	mov	[di],ax			; "d:"
	mov	al,[bx].PATH_CHAR
	cbw				; AX = path char and null
	mov	[di+2],al		; and the path char
	cmp	[si],ah			; is it the root?
	je	df2			; yes
df1:	lodsb
	test	al,al
	jnz	df1
	mov	al,[bx].PATH_CHAR	; (AH is still zero)
	mov	[si-1],ax		; append a path char and null
df2:	mov	al,DIR_FLAGS
	or	al,DIRF_LISTED
	mov	DIR_FLAGS,al
	test	al,DIRF_NAME OR DIRF_SIZE OR DIRF_TIME; sorted? (carry clear)
	jz	df3			; no
	call	dirSort			; yes
	jc	df8
df3:	cmp	ds:[PSP_DTA].FFB_NAME,'.'
	je	df4			; it's "." or ".."
	mov	dx,PSP_DTA + FFB_NAME
	PRINTF	<"%s%s",13,10>,di,dx
df4:	test	DIR_FLAGS,DIRF_NAME OR DIRF_SIZE OR DIRF_TIME
	jz	df5			; not sorted
	call	dirPull			; sorted, so get the next entry
	jmp	short df6
df5:	mov	ah,DOS_DSK_FNEXT
	int	21h
df6:	jnc	df3
	clc
df8:	pop	di
df9:	ret
ENDPROC	dirFull

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirSubs
;
; For /S, list the matching files in each subdirectory of the directory that
; dirTree just listed (recursively, through dirTree).  Since every search uses
; the DTA, a directory's FFB is saved on the stack while its subdirectories
; are searched, and then restored to continue its own search.  For /N, the
; subdirectories are listed in name order instead: each one is found by
; searching the directory again for the smallest name after the last one
; listed (no block is needed, so nothing is left allocated if a CTRLC ends
; the listing).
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
	test	DIR_FLAGS,DIRF_NAME	; /N?
	jz	sb1			; no
	sub	sp,SUB_NAME * 2
	mov	si,sp
	mov	byte ptr [si],0		; the last name listed is "" so far
	push	di			; (see SUB_NAME)
sb1:	push	di
	mov	ax,'*' OR ('.' SHL 8)
	stosw
	mov	ax,'*'
	stosw				; search "*.*" (all the entries)
	pop	di
	test	DIR_FLAGS,DIRF_NAME	; /N?
	jnz	sb10			; yes
	call	dirFirst
sb2:	jc	sb8			; no (more) entries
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
	call	sb17			; append the subdirectory and list it
	mov	si,sp
	mov	di,PSP_DTA
	mov	cx,FFB_SAVE SHR 1
	rep	movsw			; restore the FFB (carry unchanged)
	mov	sp,si
	pop	di
	jc	sb9
sb7:	call	dirNext
	jmp	sb2
sb8:	clc
sb9:	ret
;
; For /N, find the subdirectory with the smallest name after SUB_LAST, and
; save its name in SUB_BEST.
;
sb10:	mov	si,sp
	mov	byte ptr [si+SUB_BEST],0; no name found yet
	call	dirFirst
sb11:	jc	sb14			; no (more) entries
	test	ds:[PSP_DTA].FFB_ATTR,10h ; DIRATTR_SUBDIR?
	jz	sb13			; no
	cmp	ds:[PSP_DTA].FFB_NAME,'.'
	je	sb13			; it's "." or ".."
	mov	di,sp
	add	di,SUB_LAST		; DI -> the last name listed
	call	dirCmp			; does this name follow it?
	jbe	sb13			; no
	mov	di,sp
	add	di,SUB_BEST		; DI -> the smallest name so far
	cmp	byte ptr [di],0		; is there one?
	je	sb12			; no
	push	di
	call	dirCmp			; does this name precede it?
	pop	di
	jae	sb13			; no
sb12:	mov	si,PSP_DTA + FFB_NAME
	mov	cx,SUB_NAME SHR 1
	rep	movsw			; it's the smallest name so far
sb13:	call	dirNext
	jmp	sb11
;
; List the subdirectory found (if any), and then search for the next one,
; since its listing used the DTA (and the end of the filespec).
;
sb14:	mov	di,sp
	lea	si,[di+SUB_BEST]	; SI -> the name found
	cmp	byte ptr [si],0		; was there one? (carry clear)
	je	sb16			; no
	add	di,SUB_LAST
	mov	cx,SUB_NAME SHR 1
	rep	movsw			; it's the last name listed now
	mov	si,sp
	mov	di,[si]			; DI -> end of the directory part
	add	si,SUB_LAST		; SI -> the name
	call	sb17			; append the subdirectory and list it
	mov	si,sp
	mov	di,[si]			; DI -> end of the directory part
	jc	sb16			; (MOVs don't change the carry)
	jmp	sb1
sb16:	pop	di
	mov	si,sp
	lea	sp,[si+SUB_NAME*2]	; (carry unchanged)
	ret
;
; Append the subdirectory name at SI, and a path char, to the directory part
; of the filespec at DI, and list it (dirTree returns its carry).
;
sb17:	lodsb
	stosb
	test	al,al
	jnz	sb17
	dec	di
	mov	al,[bx].PATH_CHAR
	stosb
	jmp	dirTree
;
; Find the next entry, but first, check for a CTRLC, since when nothing
; matches, a listing of many subdirectories writes nothing.
;
	DEFLBL	dirNext,near
	call	chkCtrlC
	mov	ah,DOS_DSK_FNEXT
	int	21h
	ret
;
; DOS checks for a CTRLC when a program writes to a device.  Writing zero bytes
; is enough (to STDERR, since on STDOUT, it would end a pipe's input).  This
; changes AX and CX (to zero).
;
	DEFLBL	chkCtrlC,near
	push	bx
	sub	cx,cx
	mov	bx,STDERR
	mov	ah,DOS_HDL_WRITE
	int	21h
	pop	bx
	ret
ENDPROC	dirSubs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirCmp
;
; Compare the name in the DTA's FFB with another name, up to the null that
; ends either one.
;
; Inputs:
;	DTA -> FFB
;	ES:DI -> the other name (null-terminated)
;
; Outputs:
;	Flags as for "cmp FFB_NAME,name" (eg, CF set if FFB_NAME is smaller,
;	ZF set if the names are the same)
;
; Modifies:
;	AX, SI, DI
;
; Called by:
;	dirSubs
;
DEFPROC	dirCmp
	mov	si,PSP_DTA + FFB_NAME
dc1:	lodsb
	scasb
	jne	dc9			; they differ
	test	al,al			; the same so far (carry clear)
	jnz	dc1			; and not done yet
dc9:	ret
ENDPROC	dirCmp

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
;	dirFull, dirHeader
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
	mov	bx,si
	TESTSW	<'V'>			; /V?
	jz	so2a			; no
	add	bx,SUM_SIZE		; yes, so make room for dirSum, too
	jc	so4
so2a:	mov	cl,4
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
	mov	es:[SORT_SUM],si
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
;	dirFull, dirList, dirSort (falls into it, and via dirFree)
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

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirSum
;
; For /V, after dirList prints an entry's size, read the entire file, and
; print its CRC, which is the same CRC-32 that a ZIP file has for each of its
; files, and that ARCHIVE prints for DIR /V (or for a directory, the same
; number of spaces).
;
; Inputs:
;	BX -> CMDHEAP
;	DTA -> the entry's FFB
;	dirList's CX, DX, and DI (the end of the directory part of the filespec
;	in LINEBUF) are on the stack
;
; Outputs:
;	None (if there's an error, it's reported, ERRORLEVEL is set, and we
;	return to dirNoSum instead)
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	dirList (calls it if it was loaded)
;
DEFPROC	dirSum
	TESTSW	<'V'>			; /V?
	jz	su0			; no
	test	ds:[PSP_DTA].FFB_ATTR,10h ; DIRATTR_SUBDIR?
	jz	su1			; no
	mov	al,' '			; yes, so pad its line instead, to
	PRINTF	<"%9c">,ax		; keep the dates lined up
su0:	ret
su1:	push	bp
	mov	bp,sp
	mov	di,[bp+8]		; DI -> end of the directory part
	mov	bp,bx			; BP -> CMDHEAP
	mov	si,PSP_DTA + FFB_NAME
	mov	cx,size FFB - FFB_NAME
	rep	movsb			; append the file's name
	lea	si,[bx].LINEBUF
	mov	dx,offset VERB_READ
	push	dx
	call	openInput
	jc	su8
	mov	ax,[bx].EXECDATA.EPB_ENVSEG
	test	ax,ax			; did dirSort allocate a block?
	jz	su1a			; no
	mov	es,ax
	mov	di,es:[SORT_SUM]	; yes, so there's room at the end
	jmp	short su2
su1a:	mov	bx,SUM_SIZE SHR 4
	mov	ax,DOS_MEM_ALLOC SHL 8
	int	21h
	mov	bx,bp
	jnc	su1b
;
; Close the file, and then report the error, if there was one.
;
su7:	pushf
	push	ax
	call	closeInput
	pop	ax
	popf
su8:	pop	dx			; DX = VERB_READ
	pop	bp
	jnc	su9
	push	ax
	call	printCRLF
	pop	ax
	lea	si,[bx].LINEBUF
	call	fileError		; report "Unable to read X"
	mov	[bx].EXIT_CODE,1
	pop	ax			; discard our return address
	jmp	dirNoSum
su9:	ret
;
; Calculate the CRC.
;
su1b:	mov	[bx].EXECDATA.EPB_ENVSEG,ax
	mov	es,ax
	sub	di,di			; (DI = 0 if the block is ours)
su2:	push	di
;
; Build the table: each entry is what 8 bits of data do to the CRC.
;
	sub	bx,bx
su3:	mov	ax,bx
	cwd				; (AH is zero, so DX is, too)
	mov	cx,8
su4:	shr	dx,1
	rcr	ax,1
	jnc	su5
	xor	ax,8320h
	xor	dx,0EDB8h		; (the polynomial is EDB88320h)
su5:	loop	su4
	stosw
	xchg	ax,dx
	stosw
	inc	bl
	jnz	su3
	push	es
	pop	ds
	mov	si,di			; DS:SI -> buffer
	sub	di,SUM_TABLE		; DI -> table
	mov	ax,-1
	cwd				; DX:AX = initial CRC
su6:	push	ax
	push	dx
	call	chkCtrlC
	mov	dx,si
	mov	cx,SUM_BUFFER
	mov	bx,ss:[bp].HDL_INPUT
	mov	ah,DOS_HDL_READ
	int	21h
	xchg	cx,ax			; CX = bytes read (or error code)
	pop	dx
	pop	ax
	jc	su6b
	jcxz	su6c			; that's the end of the file
	push	si
su6a:	mov	bl,[si]
	inc	si
	xor	bl,al
	mov	bh,0
	shl	bx,1
	shl	bx,1			; BX = offset of the entry
	mov	al,ah
	mov	ah,dl
	mov	dl,dh
	mov	dh,0
	xor	ax,[bx+di]
	xor	dx,[bx+di+2]
	loop	su6a
	pop	si
	jmp	su6
su6b:	xchg	ax,cx			; AX = error code
su6c:	pushf
	push	ss
	pop	ds
	push	ss
	pop	es
	mov	bx,bp			; BX -> CMDHEAP
	popf
	pop	di
	jc	su6d
	not	ax
	not	dx
	PRINTF	<" %08lx">,ax,dx
	clc
su6d:	pushf
	test	di,di			; is the block ours?
	jnz	su6e			; no
	call	freeEnv
su6e:	popf
	jmp	su7			; close the file
ENDPROC	dirSum

CODE	ENDS

	end
