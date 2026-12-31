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
; CRCs), and the LFN of each file (dirLong), plus dirPath (a long path's
; heading), dirSpace (a large volume's bytes free), and fileCase (for
; getFileCase).
; This module is linked after INIT.OBJ (see CMD.LRF), so cmdDir reaches
; dirOpts through genUpper, which reports "Not enough memory" if only the core
; was loaded; the other procedures here (but for dirLong, dirPath, dirSpace,
; dirSum, and fileCase) are reached only when dirOpts has returned the flags
; that select them.
;
	DOSFFB equ 1
	DOSFUNC equ 1
	include	cmd.inc
	include	dircmd.inc

CODE    SEGMENT

	EXTNEAR	<closeInput,dirFirst,dirNoSum,dirTree,fileError,freeEnv>
	EXTNEAR	<chkStrVar,getToken,openInput,printCRLF,usageError>
	EXTBYTE	<VERB_READ>

        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE

;
; The stack space for a saved FFB (see dirSubs), and the layout of the block
; that dirSort fills with the matches: a header, followed by an entry for each
; match (SORT_BASE through FFB_NAME of its FFB, so that dirLong can find its
; full name), and for /N, each match's full name (its LFN, or its short name),
; which the first word of its entry points to (the kernel doesn't use that
; word of an FFB, the second word of FFB_RESERVED).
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
SORT_NAME	equ	0		; end of the names, while it's filled
SORT_COUNT	equ	2		; number of entries left for dirPull
SORT_STEP	equ	4		; dirPull's step (negated for /R)
SORT_LIMIT	equ	4		; end of the block, while it's filled
SORT_SUM	equ	6		; end of the entries (see dirSum)
SORT_ENTRY	equ	8		; offset of the first entry
SORT_BASE	equ	FFB_DIRNUM - 2	; the FFB field that starts an entry
SORT_SIZE	equ	size FFB - SORT_BASE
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
; by their full names (eg, "A:\BD\DEMOS\DALEKS.BAS", or with BDOS32, the
; file's LFN, if it has one, after the directory's path; see dirName), one per
; line, with no header, and without "." and "..".  For /N, /T, or /Z, the
; matches are sorted first (see dirSort).  The grand totals are printed at the
; end (by dirSubs, for /S), and that's all an empty root directory (DIRF_EMPTY)
; has.
;
; Inputs:
;	BX -> CMDHEAP
;	BP -> cmdDir's frame
;	DTA -> FFB of the first match
;
; Outputs:
;	Carry set on error (AX = error code); otherwise, CX is zero, since
;	the totals have already been added (see dirAdd)
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	dirList
;
DEFPROC	dirFull
	push	di
	test	DIR_FLAGS,DIRF_LISTED	; is this the first directory?
	jnz	df0			; no
	call	dirZero
	test	DIR_FLAGS,DIRF_EMPTY	; is there anything to list?
	jnz	df4a			; no
	or	DIR_FLAGS,DIRF_LISTED
;
; Build the prefix of every full name (the drive, the directory's path, and
; a path char after each) in LINEBUF, past the filespec: GETCWD puts the path
; (with no leading path char, and 64 bytes at most) at the end of LINEBUF,
; after room for "d:" and a path char.  If the path is too long, the filespec
; itself is the prefix, without its last component (see dirPath).
;
df0:	lea	si,[bx].LINEBUF+191	; DS:SI -> 64-byte path buffer
	mov	dl,0FFh			; DL = 0FFh (the FFB's directory)
	mov	ah,DOS_DSK_GETCWD
	int	21h
	jnc	df0a
	cmp	al,ERR_NOPATH		; is the path too long?
	stc
	jne	df2b			; no, some other error
	lea	di,[bx].LINEBUF		; DI -> the prefix
	jmp	short df2
df4a:	jmp	df7
df0a:	lea	di,[si-3]		; DI -> the prefix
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
	test	al,DIRF_NAME OR DIRF_SIZE OR DIRF_TIME; sorted? (carry clear)
	jz	df2a			; no
	call	dirSort			; yes
df2b:	jc	df8
df2a:	pop	si
	push	si			; SI -> end of the directory part
	mov	byte ptr [si],0		; (every search sets the rest again)
df3:	cmp	ds:[PSP_DTA].FFB_NAME,'.'
	je	df4			; it's "." or ".."
	cmp	byte ptr [di+1],':'	; does the prefix have a drive?
	je	df3a			; yes
	mov	al,ds:[PSP_DTA].FFB_DRIVE
	add	al,'A'
	PRINTF	<"%c:">,ax
df3a:	PRINTF	<"%s">,di		; print the prefix
	mov	dh,1
	call	dirName			; and the full name
	test	ds:[PSP_DTA].FFB_ATTR,10h ; DIRATTR_SUBDIR?
	jnz	df4			; yes, so it's not in the totals
;
; Add the file to the totals.
;
	mov	ax,ds:[PSP_DTA].FFB_SIZE.LW
	mov	dx,ds:[PSP_DTA].FFB_SIZE.HW
	mov	cx,1
	call	dirAdd
df4:	test	DIR_FLAGS,DIRF_NAME OR DIRF_SIZE OR DIRF_TIME
	jz	df5			; not sorted
	call	dirPull			; sorted, so get the next entry
	jmp	short df6
df5:	mov	ah,DOS_DSK_FNEXT
	int	21h
df6:	jnc	df3
	TESTSW	<'S'>			; /S?
	jnz	df7a			; yes, so dirSubs prints the totals
df7:	call	dirTotal
df7a:	sub	cx,cx			; nothing left to add (carry is clear)
df8:	pop	di
	ret
ENDPROC	dirFull

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirAdd
;
; Add a directory's totals (or for /F, a file's) to the grand totals.  If the
; bytes exceed 32 bits, the grand total stays at the largest value.  dirZero
; zeroes the grand totals, and dirTotal prints them (in the same columns as
; dirList's totals).
;
; Inputs:
;	BP -> cmdDir's frame
;	CX = # of files, DX:AX = # of bytes (dirAdd only); if CX is zero,
;	there's nothing to add, and DX:AX is undefined (ie, if dirTree found
;	no matches, or dirFull has already added them)
;
; Outputs:
;	None (carry is clear after dirTotal)
;
; Modifies:
;	AX (dirTotal), SI (dirAdd and dirZero)
;
; Called by:
;	dirFull, dirSubs (all three)
;
DEFPROC	dirAdd
	jcxz	da9			; there's nothing to add
	add	DIR_FC.LW,cx
	adc	DIR_FC.HW,0
	add	DIR_BC.LW,ax
	adc	DIR_BC.HW,dx
	jnc	da9
	mov	si,-1			; the total is too large
	jmp	short da1
	DEFLBL	dirZero,near
	sub	si,si
	mov	DIR_FC.LW,si
	mov	DIR_FC.HW,si
da1:	mov	DIR_BC.LW,si
	mov	DIR_BC.HW,si
da9:	ret
	DEFLBL	dirTotal,near
	PRINTF	<"%8,ld total %11,lu bytes total%n">,DIR_FC,:2,DIR_BC,:2
	ret
ENDPROC	dirAdd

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
; dirTree calls this only for the first directory, so when it's done, it prints
; the grand totals, if anything was listed; sb0 lists the subdirectories of
; every directory, and adds each one's totals.
;
; Inputs:
;	AX, CX, and DX = the first directory's totals (see dirAdd)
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
	test	DIR_FLAGS,DIRF_FULL	; /F?
	jnz	sa1			; yes, so dirFull maintains the totals
	call	dirZero
	call	dirAdd
sa1:	call	sb0			; list all the subdirectories
	jc	sb9
	test	DIR_FLAGS,DIRF_LISTED	; was anything listed? (carry clear)
	jnz	dirTotal		; yes
	ret
sb0:	test	DIR_FLAGS,DIRF_NAME	; /N?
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
; of the filespec at DI, and list it and then its own subdirectories (without
; DIRF_SUBS, dirTree lists only the one directory, and returns its totals).  An
; error ends the entire listing, so then DIRF_SUBS doesn't matter.  A name of
; 12 characters, a path char, DIR_PAT, and a null must fit before DIR_PAT (this
; limits only paths of more than 100 characters).
;
sb17:	push	si
	lea	si,[bx+DIR_PAT]
	DOSUTIL	STRLEN			; AX = length of DIR_PAT
	pop	si
	add	ax,di
	sub	ax,bx
	cmp	ax,DIR_PAT - 14		; is there room?
	mov	ax,ERR_NOPATH
	ja	sb18			; no
sb17a:	lodsb
	stosb
	test	al,al
	jnz	sb17a
	dec	di
	mov	al,[bx].PATH_CHAR
	stosb
	and	DIR_FLAGS,NOT DIRF_SUBS
	call	dirTree
	jc	sb18
	or	DIR_FLAGS,DIRF_SUBS
	call	dirAdd
	jmp	sb0
sb18:	stc
	ret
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
; one is inserted after any entry whose full name (its LFN, or its short name)
; is smaller, ignoring case, so names are in ascending order.  /R doesn't
; change the order, but makes dirPull get the entries from the last to the
; first.  The block's segment goes in EPB_ENVSEG (no program is running), so
; that freeEnv frees it, even if a CTRLC ends the listing (see ctrlc).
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
;
; For /N, copy the match's full name (or if the kernel has no LFNs, its short
; name) to the end of the names, and point the first word of its FFB (and so
; its entry) to it; carry is set if there's no room.
;
sn0:	mov	si,ds:[SORT_NAME]	; DS:SI -> room for the name
	mov	cx,ds:[SORT_SUM]
	sub	cx,si			; CX = size of the room
	push	cx
	call	dlg2			; CX = length of the full name
	pop	dx			; DX = size of the room
	jnc	sn2
	mov	cx,size FFB - FFB_NAME - 1 ; (no LFNs: CX = longest short name)
	cmp	cx,dx			; is there room for it?
	cmc
	jc	sn9			; no
	push	si
	mov	di,si
	mov	si,PSP_DTA + FFB_NAME
sn1:	mov	al,ss:[si]		; copy the short name, and its null
	inc	si
	stosb
	test	al,al
	jnz	sn1
	pop	si
sn2:	cmp	cx,dx			; did the name (and its null) fit?
	cmc
	jc	sn9			; no
	mov	word ptr ss:[PSP_DTA+SORT_BASE],si
	inc	cx
	add	ds:[SORT_NAME],cx	; (carry clear)
sn9:	ret
;
; Compare the entry's name (DS:SI -> its entry) with the match's, ignoring
; case (names in a directory are never the same, so they differ by the first
; null, at the latest).
;
sc0:	push	si
	push	di
	mov	si,[si]			; DS:SI -> the entry's name
	mov	di,word ptr ss:[PSP_DTA+SORT_BASE]; DS:DI -> the match's name
sc1:	lodsb
	call	sc8
	mov	ah,al			; AH = the entry's next character
	mov	al,[di]
	inc	di
	call	sc8			; AL = the match's
	cmp	ah,al
	jne	sc2			; they differ
	test	al,al			; the same so far (carry clear)
	jnz	sc1			; and not done yet
sc2:	pop	di
	pop	si
	ret
sc8:	cmp	al,'a'			; convert AL to upper case
	jb	sc9
	cmp	al,'z'
	ja	sc9
	sub	al,'a'-'A'
sc9:	ret
so1:	push	bp
	push	di
	push	es
	push	ax			; save the DIRF_* flags
	push	bx
;
; Count the matches (the first is already in the DTA), adding up the size of
; the block: its header and an entry for each (and for /N, each one's full
; name and its null), rounded up to a paragraph.
;
	mov	dh,al			; DH = DIRF_* flags
	mov	si,SORT_ENTRY + 15
	sub	di,di			; DI = size of the names
so2:	add	si,SORT_SIZE		; does the block exceed 64K?
	jc	so4			; yes
	test	dh,DIRF_NAME		; /N?
	jz	so2b			; no
	sub	cx,cx			; (CX = 0 just gets the name's length)
	call	dlg2			; CX = length of the full name
	jnc	so2a
	mov	cx,size FFB - FFB_NAME - 1 ; (no LFNs: CX = longest short name)
so2a:	inc	cx
	add	di,cx
	jc	so4
so2b:	mov	ah,DOS_DSK_FNEXT
	int	21h
	jnc	so2
	mov	bx,si
	add	bx,di
	jc	so4
	TESTSW	<'V'>			; /V?
	jz	so2c			; no
	add	bx,SUM_SIZE		; yes, so make room for dirSum, too
	jc	so4
so2c:	mov	cl,4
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
	mov	es:[SORT_NAME],si
	add	si,di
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
	mov	bl,FFB_DATE - SORT_BASE	; BX = key's high word offset
	test	al,DIRF_SIZE
	jz	so6a
	mov	bl,FFB_SIZE + 2 - SORT_BASE
so6a:	push	es
	pop	ds			; DS -> the block
	mov	bp,SORT_ENTRY		; BP = end of the entries
;
; Insert each match: move every entry with a smaller key (or for /N, a larger
; name) up a slot, starting with the last, and copy the match into the slot
; below the first entry that isn't.  For /N, the match's full name is first
; copied to the end of the names (or if the kernel has no LFNs, its short
; name), and its entry's first word points to it.
;
so7:	test	bx,bx			; /N?
	jnz	so7c			; no
	call	sn0			; copy the match's name
	jc	so9			; no room (eg, a session added one)
so7c:	mov	ax,word ptr ss:[bx+PSP_DTA+SORT_BASE-2]
	mov	dx,word ptr ss:[bx+PSP_DTA+SORT_BASE]; DX:AX = its key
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
so8c:	call	sc0			; compare the names
	jbe	so8d			; its name isn't larger
	jmp	so8b
so8d:	push	ds
	push	ss
	pop	ds
	mov	si,PSP_DTA + SORT_BASE
	mov	cx,SORT_SIZE SHR 1
	rep	movsw			; copy the match into the slot
	pop	ds
	inc	word ptr ds:[SORT_COUNT]
	add	bp,SORT_SIZE
	cmp	bp,ds:[SORT_LIMIT]	; is the block full? (eg, another
	jae	so9			; session added a match)
	mov	ah,DOS_DSK_FNEXT
	int	21h
	jc	so9
	jmp	so7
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
	mov	di,PSP_DTA + SORT_BASE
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
; fileCase
;
; After getFileName has copied a token (or its variable's value) to LINEBUF
; and converted it to upper case, copy it again as is, so that a file or
; directory that's created keeps the case it's given (for its LFN, if any;
; the kernel converts a short name to upper case anyway).
;
; Inputs:
;	DL = token # (0-based)
;	DI -> TOKENBUF
;	DS:SI -> filename in LINEBUF, CX = length (from getFileName)
;
; Outputs:
;	DS:SI -> filename, CX = length
;
; Modifies:
;	AX
;
; Called by:
;	getFileCase (calls it if it was loaded)
;
DEFPROC	fileCase
	push	di
	push	cx
	push	si
	call	getToken		; DS:SI -> the token again
	call	chkStrVar		; (or its variable's value)
	pop	di			; ES:DI -> the filename in LINEBUF
	pop	cx			; CX = its length (at most 127)
	push	di
	push	cx
	rep	movsb
	pop	cx
	pop	si			; SI -> the filename
	pop	di
	push	ss
	pop	ds
	ret
ENDPROC	fileCase

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirLong
;
; After dirList prints an entry's date and time, print its full name (its
; LFN, or if it has none, its short name), if the kernel has LFNs (BDOS32;
; DOS_DSK_GETCWD with DL = 7Fh), in DIR_TMP, or if it doesn't fit there, in a
; block of its own.  dirName prints the full name after the prefix that dirFull
; printed (always in a block, since dirFull's prefix fills DIR_TMP), or if the
; kernel has no LFNs (or the block can't be allocated), the short name.
;
; Inputs:
;	BX -> CMDHEAP
;	DTA -> the entry's FFB
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	dirFull (dirName), dirList (calls dirLong if it was loaded)
;
DEFPROC	dirLong
	mov	dh,0			; DH = 0 for dirLong
	DEFLBL	dirName,near		; (DH is nonzero for dirName)
	push	es
	push	ds
	pop	es
	lea	si,[bx+DIR_TMP]		; ES:SI -> 64 bytes in LINEBUF
	mov	cx,64
	test	dh,dh			; dirName?
	jz	dlg1			; no
	sub	cx,cx			; yes (CX = 0 just gets the length)
dlg1:	call	dlg2			; CX = length of the name
	jc	dlg6			; the kernel has no LFNs
	test	dh,dh			; dirName?
	jnz	dlg3			; yes, so it needs a block
	cmp	cx,64			; did the name (and its null) fit?
	jb	dlg8			; yes
dlg3:	push	bx
	mov	bx,16			; BX = 16 paragraphs (the longest name)
	mov	ax,DOS_MEM_ALLOC SHL 8
	int	21h
	pop	bx
	jc	dlg6
	mov	es,ax
	sub	si,si			; ES:SI -> block
	mov	cx,256
	call	dlg2
	jc	dlg7
dlg8:	push	es
	test	dh,dh			; dirName?
	jnz	dlg8a			; yes
	PRINTF	<" %ls">,si,es
	jmp	short dlg8b
dlg8a:	PRINTF	<"%ls",13,10>,si,es
dlg8b:	pop	es
dlg7:	mov	ax,es
	mov	cx,ds
	cmp	ax,cx			; is the name in a block?
	je	dlg9			; no
	mov	ah,DOS_MEM_FREE
	int	21h
dlg9:	pop	es
	ret
dlg6:	test	dh,dh			; dirName?
	jz	dlg9			; no
	mov	dx,PSP_DTA + FFB_NAME
	PRINTF	<"%s",13,10>,dx
	jmp	dlg9
dlg2:	push	ds
	push	es
	pop	ds			; DS:SI -> buffer (of CX bytes)
	mov	dl,7Fh			; DL = 7Fh (the full name of the file)
	mov	ah,DOS_DSK_GETCWD
	int	21h
	pop	ds
	ret
ENDPROC	dirLong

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
;	dirList's CX, its total # of bytes (a dword), and DI (the end of the
;	directory part of the filespec in LINEBUF) are on the stack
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
	mov	di,[bp+10]		; DI -> end of the directory part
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

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirPath
;
; If a directory's path is too long for GETCWD's 64-byte buffer, print DIR's
; "Directory of" line with the directory part of the filespec instead (after a
; drive, if it has none, so a relative path is still correct).
;
; Inputs:
;	BX -> CMDHEAP
;	BP -> cmdDir's frame
;	CX = GETCWD's error code
;	DI -> end of the directory part of the filespec (in LINEBUF)
;
; Outputs:
;	Carry clear if the line was printed; otherwise, CX = error code still
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	dirHeader (through callUpper)
;
DEFPROC	dirPath
	cmp	cl,ERR_NOPATH		; is the path too long?
	stc
	jne	dp9			; no, some other error
	lea	si,[bx].LINEBUF
	cmp	byte ptr [si+1],':'	; does the filespec have a drive?
	jne	dp1			; no
	lodsw				; yes, skip it
dp1:	mov	cx,di
	sub	cx,si
	jz	dp2			; (it's only a drive)
	dec	cx			; CX = length, less the last path char
dp2:	PRINTF	<"Directory of %c:">,DIR_DRIVE
	PRINTF	<"%.*s",13,10,13,10>,cx,si; (PRINTF's limit is 128)
dp9:	ret				; (PRINTF leaves carry clear)
ENDPROC	dirPath

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirSpace
;
; With BDOS32, print the bytes free on a drive that isn't a diskette drive.
; Function 36h, which cmdDir uses for any other drive, returns 16-bit values,
; so it can't report more than 2Gb.
;
; Inputs:
;	BP -> cmdDir's frame
;
; Outputs:
;	Carry clear if the bytes free were printed; otherwise, cmdDir does it
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	cmdDir (through callUpper)
;
DEFPROC	dirSpace
	mov	ah,DOS_MSC_GETVER
	int	21h
	test	cl,2			; is it BDOS32?
	jz	dz8			; no
	mov	cx,DIR_DRIVE
	sub	cl,'A'			; CL = drive #
	cmp	cl,2			; a diskette drive (A: or B:)?
	jb	dz9			; yes (don't count its clusters again)
	DOSUTIL	QRYSCB,7		; SI:DX = available clusters
	jc	dz9
;
; The product has up to 48 bits, and PRINTF's limit is 32, so print the
; thousands separately.  A volume has less than 2^32 sectors, so with 512-byte
; sectors, the product's high word is 512 at most, and the first DIV can't
; overflow.
;
	xchg	di,ax			; DI = bytes per cluster
	xchg	ax,dx
	mul	di
	mov	bx,dx
	xchg	si,ax			; BX:SI = low product
	mul	di
	add	ax,bx
	adc	dx,0			; DX:AX:SI = bytes free
	mov	cx,1000
	div	cx
	xchg	si,ax
	div	cx			; SI:AX = thousands, DX = the rest
	mov	cx,si
	or	cx,ax			; are there any?
	jz	dz8			; no
	PRINTF	<"%22,lu,%03d bytes free",13,10>,ax,si,dx
	ret				; (PRINTF leaves carry clear)
dz8:	stc
dz9:	ret
ENDPROC	dirSpace

CODE	ENDS

	end
