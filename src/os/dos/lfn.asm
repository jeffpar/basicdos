;
; BASIC-DOS Long Filename Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; This module is only in BASDOS32.COM, the kernel for 80386 systems (see
; fat32.asm).  A path component that isn't an 8.3 name (eg, "My Notes.txt")
; is a long filename (LFN), which a FAT volume stores the way Windows 95 does:
; in LFN entries just before the DIRENT of the file, which gets a unique short
; name (eg, "MYNOTE~1.TXT").  lfn_comp puts LFN_MARK in place of the name in
; SCB_FILENAME (so a name that isn't found and isn't replaced can never match
; a DIRENT) and the LFN in lfn_buf, so that get_dirent can find it (see
; lfn_scan) and add_dirent can create it (see lfn_alias and lfn_write).
;
; A filespec component with wildcards that isn't an 8.3 filespec (eg, "*.html"
; or "*notes*") is an LFN pattern, which lfn_scan compares with each file's
; LFN (or its short name, if it has none).  Since find next gets only the
; FFB, the pattern is kept in a slot (see lfn_slot), and SCB_FILENAME (and so
; the FFB's filespec) gets a second LFN_MARK, the slot #, and the slot's
; generation #, so that a search whose slot has since been reused finds
; nothing more.  lfn_full returns the full name of a file that a search found.
;
; LFNs can contain only ASCII characters: any other character in an LFN entry
; is a "?" (which only a wildcard matches).
;
	DOSFFB	equ 1
	include	macros.inc
	include	bios.inc
	include	disk.inc
	include	dos.inc
	include	dosapi.inc

DOS	segment word public 'CODE'

	EXTWORD	<dos_data,scb_active>
	EXTNEAR	<dir_lba,fmt_name,get_bpb,get_dircln,get_dirent,get_parent>
	EXTNEAR	<read_buffer,scb_release,upper>
	EXTSTR	<FILENAME_CHARS>
;
; lfn_len, lfn_need, and lfn_buf (the LFN from the last lfn_comp, followed by
; at least LFN_CHARS zeros) form a block that lfn_keep and lfn_back copy to and
; from lfn_save.  lfn_name receives the LFN of a file (see lfn_scan and
; lfn_walk).  Each LFN pattern slot has LFN_SLOTLEN bytes in lfn_slots, and
; its generation # in lfn_gens.
;
LFN_BUFLEN	equ	LFN_MAX + LFN_CHARS
LFN_BLOCK	equ	LFN_BUFLEN + 2
LFN_NAMELEN	equ	LFN_MAXENTS * LFN_CHARS + 1
LFN_NSLOTS	equ	4		; # of LFN pattern slots (a power of 2)
LFN_SLOTLEN	equ	256		; size of a slot (LFN_MAX and a null)
LFN_TABLEN	equ	LFN_NSLOTS * LFN_SLOTLEN

	DEFBYTE	lfn_len,0		; length of the LFN
	DEFBYTE	lfn_need,0		; # of LFN entries it needs
	DEFBYTE	lfn_buf,0,LFN_BUFLEN
	DEFBYTE	lfn_save,0,LFN_BLOCK
	DEFBYTE	lfn_name,0,LFN_NAMELEN
	DEFBYTE	lfn_next,-1		; next LFN entry expected (lfn_scan)
	DEFBYTE	lfn_csum,0		; checksum of the LFN entries so far
	DEFBYTE	lfn_ents,1		; # of DIRENTs add_dirent needs
	DEFBYTE	lfn_base,0		; # of characters before the "~n" tail
	DEFBYTE	lfn_rr,0		; next slot to reuse (lfn_slot)
	DEFWORD	lfn_gen,0		; last generation # given to a slot
	DEFWORD	lfn_gens,0,LFN_NSLOTS
	DEFBYTE	lfn_slots,0,LFN_TABLEN
	DEFWORD	lfn_dnum,0		; DIRENT # that get_parent last found
;
; Characters that end an LFN (",/,:,<,>,\,|), besides those below a space.
;
	DEFSTR	LFN_ENDS,<22h,"/:",3Ch,3Eh,"\|">

;;;;;;;;;;
;
; lfn_mode
;
; Checks whether SCB_FILENAME holds an LFN (see lfn_comp).
;
; Inputs:
;	None
;
; Outputs:
;	ZF set if so
;
; Modifies:
;	None (except flags)
;
; Called by:
;	get_dirent, lfn_alias, lfn_keep, lfn_scan
;
DEFPROC	lfn_mode,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	bx
	mov	bx,cs:[scb_active]
	cmp	byte ptr cs:[bx].SCB_FILENAME+1,LFN_MARK
	pop	bx
	ret
ENDPROC	lfn_mode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lfn_comp
;
; Checks whether the path component at DS:BX (which parse_name has parsed as
; an 8.3 name) is an LFN: once any trailing spaces and periods are removed,
; it isn't an 8.3 name, or if the parse flags allow wildcards, an 8.3 filespec
; (in which a "*" may only end the name or the extension).  It ends at the
; first character that's not printable ASCII or that's in LFN_ENDS (so
; get_path rejects the path if that character isn't a separator or the end).
; An LFN with wildcards is an LFN pattern (see lfn_slot).
;
; Inputs:
;	CH = parse flags (80h allows wildcards)
;	DS:BX -> component
;	ES:DI -> filename buffer (SCB_FILENAME)
;	ES = DOS
;
; Outputs:
;	If it's an LFN, carry set: lfn_len, lfn_need, and lfn_buf are set,
;	SCB_FILENAME+1 is LFN_MARK, SI -> the character after it, and for an
;	LFN pattern, DH = 1
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	parse_comp
;
DEFPROC	lfn_comp,DOS
	ASSUMES	<DS,NOTHING>,<ES,DOS>
	push	dx
	push	si
	mov	ah,ch
	and	ah,80h			; AH = 80h if wildcards are allowed
	mov	si,bx
lc1:	lodsb
	cmp	al,'?'			; a wildcard?
	je	lc1a			; yes
	cmp	al,'*'
	jne	lc1b			; no
lc1a:	test	ah,ah			; are wildcards allowed?
	jns	lc0			; no, so it's not an LFN
	or	ah,01h			; yes (AH bit 0 means there are some)
	jmp	lc1
lc1b:	cmp	al,' '			; below printable ASCII?
	jb	lc2			; yes, so the component ends here
	cmp	al,7Fh			; above printable ASCII?
	jae	lc2			; yes
	push	di
	mov	di,offset LFN_ENDS
	mov	cx,LFN_ENDS_LEN
	repne	scasb			; does it end the component?
	pop	di
	jne	lc1			; no
lc2:	dec	si
	mov	dx,si			; DX -> end of the component
lc3:	cmp	si,bx			; anything left?
	je	lc0			; no (eg, the component is "." or "..")
	mov	al,[si-1]
	cmp	al,' '			; remove a trailing space
	je	lc3a
	cmp	al,'.'			; or period
	jne	lc4
lc3a:	dec	si
	jmp	lc3
lc0:	jmp	lc9
lc4:	mov	cx,si
	sub	cx,bx			; CX = length
	cmp	cx,LFN_MAX		; too long to be an LFN?
	ja	lc0			; yes (so it's still parsed as 8.3)
	push	ax			; save the wildcard flags (AH)
	push	dx
	push	cx
;
; If it's an 8.3 name (a name of 1-8 characters, and optionally a period and
; an extension of up to 3 characters, all in FILENAME_CHARS) or filespec (the
; same, with "?" anywhere, and "*" at the end of the name or extension), it's
; not an LFN.  A wildcard gets here only if they're allowed.
;
	mov	si,bx
	mov	dx,8			; DL = limit of this part, DH = periods
	mov	ah,0			; AH = length of this part
lc5:	lodsb
	cmp	al,'.'
	jne	lc6
	test	dh,dh			; a 2nd period?
	jnz	lc8			; yes
	test	ah,ah			; or a leading period?
	jz	lc8			; yes
	inc	dh
	mov	dl,3
	mov	ah,0
	jmp	short lc7
lc6:	cmp	al,'?'
	je	lc6b
	cmp	al,'*'
	jne	lc6a
	cmp	cx,1			; does the "*" end the component?
	je	lc6b			; yes
	test	dh,dh			; or end the name, before its period?
	jnz	lc8			; no
	cmp	byte ptr [si],'.'
	je	lc6b			; yes
	jmp	short lc8		; no
lc6a:	call	upper
	push	cx
	push	di
	mov	di,offset FILENAME_CHARS
	mov	cx,FILENAME_CHARS_LEN
	repne	scasb			; an 8.3 character?
	pop	di
	pop	cx
	jne	lc8			; no
lc6b:	inc	ah
	cmp	ah,dl			; is this part too long?
	ja	lc8			; yes
lc7:	loop	lc5
	pop	cx
	pop	dx
	pop	ax
	jmp	short lc9		; it's an 8.3 name (or filespec)
;
; It's an LFN, so copy it to lfn_buf.
;
lc8:	pop	cx			; CX = length
	pop	dx			; DX -> end of the component
	pop	ax			; AH bit 0 set if it has wildcards
	mov	si,bx			; DS:SI -> component
	mov	bl,ah			; BL = wildcard flags
	push	di
	mov	di,offset lfn_len
	mov	al,cl
	stosb				; lfn_len
	dec	al
	db	0D4h,LFN_CHARS		; AAM LFN_CHARS (AH = AL / LFN_CHARS)
	mov	al,ah
	inc	ax
	stosb				; lfn_need = (lfn_len + 12) / 13
	rep	movsb			; lfn_buf
	mov	cl,LFN_CHARS
	mov	al,0
	rep	stosb			; followed by zeros
	pop	di
	mov	byte ptr es:[di+1],LFN_MARK
	pop	si			; discard the original SI
	mov	si,dx			; SI -> end of the component
	pop	dx
	test	bl,01h			; does it have wildcards?
	jz	lc8a			; no
	mov	dh,1			; yes, so it's an LFN pattern
	call	lfn_slot
lc8a:	stc
	ret
lc9:	pop	si
	pop	dx
	clc
	ret
ENDPROC	lfn_comp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lfn_slot
;
; Keeps the LFN pattern in lfn_buf in a slot: the slot that already has it
; (eg, for each subdirectory of DIR /S), or else the next slot in turn, which
; gets a new generation #.  The slot # and its generation # follow a second
; LFN_MARK in SCB_FILENAME.
;
; Inputs:
;	ES:DI -> filename buffer (SCB_FILENAME)
;	ES = DOS
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	lfn_comp
;
DEFPROC	lfn_slot,DOS
	ASSUMES	<DS,NOTHING>,<ES,DOS>
	push	ax
	push	bx
	push	cx
	push	si
	push	di
	push	ds
	push	es
	pop	ds
	ASSUME	DS:DOS
	mov	al,0			; AL = slot #
	mov	di,offset lfn_slots
ln1:	push	di
	mov	si,offset lfn_buf
	mov	cl,[lfn_len]
	mov	ch,0
	inc	cx			; (and its null)
	repe	cmpsb			; does this slot have the pattern?
	pop	di
	je	ln3			; yes
	inc	ax
	add	di,LFN_SLOTLEN
	cmp	al,LFN_NSLOTS
	jb	ln1
	mov	al,[lfn_rr]		; no slot has it, so use the next one
	mov	bl,al
	inc	bx
	and	bl,LFN_NSLOTS - 1
	mov	[lfn_rr],bl
	mov	bh,al
	mov	bl,0
	lea	di,lfn_slots[bx]	; DI -> slot
	mov	si,offset lfn_buf
	mov	cl,[lfn_len]
	inc	cx			; (CH is still zero)
	rep	movsb			; copy the pattern and its null
	call	ln4			; BX -> its generation #
	inc	[lfn_gen]
	mov	cx,[lfn_gen]
	mov	[bx],cx
ln3:	call	ln4
	mov	cx,[bx]			; CX = its generation #
	pop	ds
	ASSUME	DS:NOTHING
	pop	di
	mov	byte ptr es:[di+2],LFN_MARK
	mov	es:[di+3],al
	mov	es:[di+4],cx
	pop	si
	pop	cx
	pop	bx
	pop	ax
	ret
ln4:	mov	bl,al
	mov	bh,0
	shl	bx,1
	add	bx,offset lfn_gens
	ret
ENDPROC	lfn_slot

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lfn_init
;
; Called by get_dirent before it searches a directory: if SCB_FILENAME holds
; an LFN pattern, the pattern in its slot is copied to lfn_buf, unless the
; slot has since been reused, in which case lfn_buf gets "/", which nothing
; matches.
;
; Inputs:
;	ES = DOS
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	get_dirent
;
DEFPROC	lfn_init,DOS
	ASSUMES	<DS,NOTHING>,<ES,DOS>
	mov	[lfn_next],-1
	push	bx
	mov	bx,[scb_active]
	cmp	word ptr es:[bx].SCB_FILENAME+1,LFN_MARK OR (LFN_MARK SHL 8)
	jne	li9			; it's not an LFN pattern
	push	ax
	push	cx
	push	si
	push	di
	push	ds
	push	es
	pop	ds
	ASSUME	DS:DOS
	mov	di,offset lfn_buf
	mov	al,[bx].SCB_FILENAME+3	; AL = slot #
	mov	cx,word ptr [bx].SCB_FILENAME+4 ; CX = generation #
	cmp	al,LFN_NSLOTS		; is the slot # valid?
	jae	li8			; no
	cbw
	mov	si,ax
	shl	si,1
	cmp	lfn_gens[si],cx		; is it still the search's slot?
	jne	li8			; no
	mov	ah,al
	mov	al,0
	add	ax,offset lfn_slots
	xchg	si,ax			; SI -> the slot's pattern
li1:	lodsb
	stosb
	test	al,al
	jnz	li1
	jmp	short li8a
li8:	mov	ax,LFN_MARK
	stosw				; "/" (a pattern that matches nothing)
li8a:	pop	ds
	ASSUME	DS:NOTHING
	pop	di
	pop	si
	pop	cx
	pop	ax
li9:	pop	bx
	ret
ENDPROC	lfn_init

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lfn_scan
;
; Called by get_dirent for every DIRENT it examines (except the end of the
; directory), so that it never matches an LFN entry, and so that it can find
; an LFN: if SCB_FILENAME holds one (or an LFN pattern), each set of LFN
; entries is copied to lfn_name, and each DIRENT's name (lfn_name, if the
; entries just before it were its, or else its short name) is compared with
; lfn_buf.  For an LFN, the name of the DIRENT that matches replaces LFN_MARK
; in SCB_FILENAME, so get_dirent matches it; for an LFN pattern, get_dirent
; matches any DIRENT that lfn_scan doesn't skip (and has the attributes).
;
; Inputs:
;	DS:SI -> DIRENT
;	ES = DOS
;
; Outputs:
;	Carry set if get_dirent should skip it (eg, it's an LFN entry)
;
; Modifies:
;	None (except flags)
;
; Called by:
;	get_dirent
;
DEFPROC	lfn_scan,DOS
	ASSUMES	<DS,NOTHING>,<ES,DOS>
	cmp	[si].DIR_ATTR,DIRATTR_LFN
	je	ls5			; it's an LFN entry
	call	lfn_mode		; are we looking for an LFN?
	je	ls1			; yes
	clc
	ret
ls1:	push	ax
	push	cx
	push	dx
	push	si
	push	di
	mov	dl,-1
	xchg	dl,[lfn_next]		; DL = 0 if a set of entries just ended
	cmp	byte ptr [si],DIRENT_DELETED
	je	ls3			; it's deleted, so skip it
	mov	di,offset lfn_name
	test	dl,dl			; did a set just end?
	jnz	ls1a			; no
	call	lfn_chksum		; AL = checksum of the DIRENT's name
	cmp	al,[lfn_csum]		; is it the checksum of the entries?
	je	ls1b			; yes, so lfn_name has its LFN
ls1a:	push	si
	call	fmt_name		; no, so compare its short name
	pop	si
	mov	byte ptr es:[di],0
	mov	di,offset lfn_name
ls1b:	push	si
	push	ds
	push	es
	pop	ds
	mov	si,offset lfn_buf
	call	lfn_glob		; does the name match?
	pop	ds
	pop	si
	jne	ls3			; no, so skip it
	mov	di,[scb_active]
	lea	di,[di].SCB_FILENAME+1	; ES:DI -> SCB_FILENAME name
	cmp	byte ptr es:[di+1],LFN_MARK
	je	ls2			; it's an LFN pattern
	mov	cx,size DIR_NAME
	rep	movsb			; replace LFN_MARK with the name
ls2:	clc
	jmp	short ls4
ls3:	stc
ls4:	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	ax
	ret
;
; An LFN entry is part of a set if it's the first (with LFN_LAST) or the one
; expected next, with the set's checksum; its characters go in lfn_name.
;
ls5:	call	lfn_mode		; are we looking for an LFN?
	jne	ls9			; no
	push	ax
	push	cx
	push	dx
	push	di
	mov	dh,-1
	xchg	dh,[lfn_next]		; DH = entry expected
	mov	al,[si].LFN_SEQ
	cmp	al,DIRENT_DELETED	; is the entry deleted?
	je	ls8			; yes
	mov	ch,al			; CH = sequence # (and LFN_LAST)
	mov	ah,[si].LFN_SUM		; AH = checksum
	test	al,LFN_LAST		; is it the first entry of a set?
	jz	ls6			; no
	and	al,NOT LFN_LAST
	cmp	al,LFN_MAXENTS		; too many entries for an LFN?
	ja	ls8			; yes
	mov	[lfn_csum],ah
	jmp	short ls7
ls6:	cmp	al,dh			; is it the entry expected?
	jne	ls8			; no
	cmp	ah,[lfn_csum]		; with the same checksum?
	jne	ls8			; no
ls7:	dec	al			; AL = sequence # - 1
	js	ls8			; (sequence # 0 is invalid)
	mov	dl,al			; DL = next entry expected
	mov	ah,LFN_CHARS
	mul	ah			; AX = position of its 1st character
	add	ax,offset lfn_name
	xchg	di,ax			; ES:DI -> where its characters go
	push	cx
	call	lfn_part
	pop	cx
	test	ch,LFN_LAST		; is it the LFN's last part?
	jz	ls7a			; no
	mov	byte ptr es:[di],0	; yes, so end the LFN
ls7a:	mov	[lfn_next],dl		; next, expect the entry before it
ls8:	pop	di
	pop	dx
	pop	cx
	pop	ax
ls9:	stc
	ret
ENDPROC	lfn_scan

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lfn_part
;
; Copies the characters of an LFN entry: any that isn't ASCII becomes "?",
; and the zero or padding (FFFFh) after the LFN's last character becomes zero.
;
; Inputs:
;	DS:SI -> LFN entry
;	ES:DI -> destination
;
; Outputs:
;	ES:DI -> after the characters
;
; Modifies:
;	AX, CX, DI
;
; Called by:
;	lfn_scan, lfn_walk
;
DEFPROC	lfn_part,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	si
	lea	si,[si].LFN_NAME1	; DS:SI -> 1st character
	mov	cx,LFN_CHARS
lp1:	lodsw
	inc	ax			; FFFFh (padding after the end)?
	jz	lp2			; yes, so it's zero
	dec	ax
	cmp	ax,80h			; ASCII?
	jb	lp2			; yes
	mov	al,'?'			; no
lp2:	stosb
	cmp	cl,LFN_CHARS - 4	; was that the last of LFN_NAME1?
	jne	lp3			; no
	add	si,LFN_NAME2 - LFN_NAME1 - 10
lp3:	cmp	cl,LFN_CHARS - 10	; or the last of LFN_NAME2?
	jne	lp4			; no
	add	si,LFN_NAME3 - LFN_NAME2 - 12
lp4:	loop	lp1
	pop	si
	ret
ENDPROC	lfn_part

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lfn_glob
;
; Compares a name with a pattern, ignoring case: "?" in the pattern matches
; any one character, and "*" any number of characters (including none), and
; a pattern without either must simply be the same as the name.  As in
; Windows, a pattern that ends with ".*" also matches a name without a period
; there (eg, "*.*" matches every name, and COMMAND's filename completion
; searches with "name**.*").
;
; Inputs:
;	DS:SI -> pattern (null-terminated)
;	ES:DI -> name (null-terminated)
;
; Outputs:
;	ZF set if the name matches
;
; Modifies:
;	AX, SI, DI
;
; Called by:
;	lfn_scan
;
DEFPROC	lfn_glob,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	bx
	push	dx
	sub	bx,bx			; BX = 0 (no "*" yet)
lg1:	lodsb
	cmp	al,'*'
	jne	lg2
	mov	bx,si			; BX -> pattern after the "*"
	mov	dx,di			; DX -> name that the "*" precedes
	jmp	lg1
lg2:	mov	ah,es:[di]
	test	ah,ah			; end of the name?
	jz	lg8			; yes
	cmp	al,'?'			; does "?" match the character?
	je	lg3			; yes
	call	upper
	xchg	al,ah
	call	upper
	cmp	al,ah			; or does the same character?
	jne	lg4			; no
lg3:	inc	di
	jmp	lg1
lg4:	test	bx,bx			; can the last "*" match one more?
	jz	lg7			; no
	mov	si,bx
	inc	dx
	mov	di,dx
	jmp	lg1
lg7:	inc	bx			; ZF clear (no match)
	jmp	short lg9
lg8:	cmp	al,'.'			; does ".*" end the pattern?
	jne	lg8b			; no
lg8a:	lodsb
	cmp	al,'*'
	je	lg8a
lg8b:	test	al,al			; ZF set if the pattern ended, too
lg9:	pop	dx
	pop	bx
	ret
ENDPROC	lfn_glob

;;;;;;;;;;
;
; lfn_chksum
;
; Calculates the checksum of a DIRENT's name, which its LFN entries record.
;
; Inputs:
;	DS:SI -> DIRENT (or name)
;
; Outputs:
;	AL = checksum
;
; Modifies:
;	AL
;
; Called by:
;	lfn_scan, lfn_walk, lfn_write
;
DEFPROC	lfn_chksum,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	cx
	push	si
	mov	cx,size DIR_NAME
	mov	al,0
lsm1:	ror	al,1
	add	al,[si]
	inc	si
	loop	lsm1
	pop	si
	pop	cx
	ret
ENDPROC	lfn_chksum

;;;;;;;;;;
;
; lfn_ent
;
; Gets a DIRENT of the directory in SCB_DIRCLN by number.
;
; Inputs:
;	AX = DIRENT #
;	DI -> BPB
;
; Outputs:
;	On success, carry clear, DS:SI -> DIRENT
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, SI, DS
;
; Called by:
;	lfn_full, lfn_path, lfn_walk, lfn_write
;
DEFPROC	lfn_ent,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	cx
	X32	<push dx>
	mov	cx,DIRENT_SIZE
	mul	cx			; DX:AX = offset of DIRENT
	div	cs:[di].BPB_SECBYTES	; AX = relative sector #, DX = offset
	push	dx
	xchg	dx,ax			; DX = relative sector #
	call	dir_lba			; AX = LBA
	jc	le8
	mov	cx,dx			; CX = relative sector #
	X32	<xchg dx,ax>		; DX = LBA
	mov	al,cs:[di].BPB_DRIVE
	mov	si,offset DIR_BUFHDR
	call	read_buffer		; DS:SI -> directory sector
	jc	le8
	call	get_dircln		; record the buffer's directory
	mov	ds:[BUF_DIRCLN],ax	; (as get_dirent does)
	mov	ds:[BUF_DIRREL],cx
	pop	dx
	add	si,dx			; DS:SI -> DIRENT (and carry is clear)
	jmp	short le9
le8:	pop	dx
le9:	X32	<pop dx>
	pop	cx
	ret
ENDPROC	lfn_ent

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; del_lfn
;
; Marks deleted the LFN entries (if any) of the DIRENT at DS:SI (see
; lfn_walk).
;
; Inputs:
;	AL = drive #
;	CX = DIRENT #
;	DS:SI -> DIRENT
;	SCB_DIRCLN = directory of DIRENT
;
; Outputs:
;	On success, carry clear, AL = drive #, DS:SI -> DIRENT (it may have
;	been read again)
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, SI, DS
;
; Called by:
;	dsk_delete, dsk_rename, dsk_rmdir, fcb_delete, mv_file, rename_fcb
;
DEFPROC	del_lfn,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	bp
	sub	bp,bp			; BP = 0 (mark the entries deleted)
	call	lfn_walk
	pop	bp
	ret
ENDPROC	del_lfn

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lfn_walk
;
; Walks back through the LFN entries (if any) of the DIRENT at DS:SI: the
; entries just before it, in sequence, with the checksum of its name.  Each
; one is either marked deleted, or its characters are copied to lfn_name.
;
; Inputs:
;	AL = drive #
;	BP = 0 to mark the entries deleted, or 1 to copy them
;	CX = DIRENT #
;	DS:SI -> DIRENT
;	SCB_DIRCLN = directory of DIRENT
;
; Outputs:
;	On success, carry clear, AL = drive #, DS:SI -> DIRENT (it may have
;	been read again), and BP incremented if the walk reached the LFN's last
;	part (so for a copy, BP = 2 if lfn_name has the entire LFN)
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, BP, SI, DS
;
; Called by:
;	del_lfn, lfn_full, lfn_path
;
DEFPROC	lfn_walk,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	X32	<push dx>
	push	bx
	push	di
	mov	dl,al			; DL = drive #
	call	lfn_chksum
	mov	bl,al			; BL = checksum
	call	get_bpb			; DI -> BPB
	jc	lt9
	mov	bh,1			; BH = sequence # of the entry before
	mov	dx,cx			; DX = DIRENT #
lt1:	test	dx,dx			; is there an entry before?
	jz	lt8			; no
	dec	dx
	mov	ax,dx
	call	lfn_ent			; DS:SI -> entry before
	jc	lt9
	cmp	[si].LFN_ATTR,DIRATTR_LFN
	jne	lt8			; it's not an LFN entry
	mov	al,[si].LFN_SEQ
	cmp	al,DIRENT_DELETED
	je	lt8			; it's already deleted
	cmp	[si].LFN_SUM,bl
	jne	lt8			; it belongs to some other DIRENT
	mov	ah,al
	and	ah,NOT LFN_LAST
	cmp	ah,bh
	jne	lt8			; it's not the next in sequence
	test	bp,bp			; are we copying the entries?
	jnz	lt2			; yes
	mov	[si].LFN_SEQ,DIRENT_DELETED
	mov	ds:[BUF_DIRTY],1
	jmp	short lt3
lt2:	cmp	ah,LFN_MAXENTS		; too many entries for an LFN?
	ja	lt8			; yes
	push	cx
	push	di
	push	es
	push	ax
	mov	es,cs:[dos_data]
	mov	al,ah
	dec	ax
	mov	ah,LFN_CHARS
	mul	ah			; AX = position of its 1st character
	add	ax,offset lfn_name
	xchg	di,ax			; ES:DI -> where its characters go
	call	lfn_part
	pop	ax
	test	al,LFN_LAST		; is it the LFN's last part?
	jz	lt2a			; no
	mov	byte ptr es:[di],0	; yes, so end the LFN
lt2a:	pop	es
	pop	di
	pop	cx
lt3:	inc	bh
	test	al,LFN_LAST		; was that the LFN's last part?
	jz	lt1			; no
	inc	bp			; yes
lt8:	mov	ax,cx
	call	lfn_ent			; DS:SI -> DIRENT again
	jc	lt9
	mov	al,cs:[di].BPB_DRIVE
lt9:	pop	di
	pop	bx
	X32	<pop dx>
	ret
ENDPROC	lfn_walk

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lfn_full
;
; dsk_getcwd jumps here for DL = 7Fh, to get the full name of the file that
; the FFB in the DTA last found: its LFN, or if it has none (or its volume has
; no FAT), its short name.
;
; Inputs:
;	REG_CX = size of the buffer
;	REG_DS:REG_SI -> buffer
;
; Outputs:
;	On success, carry clear, REG_CX = length of the name, and the name
;	(with a null) is in the buffer, if they fit
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	dsk_getcwd
;
DEFPROC	lfn_full,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	mov	bx,[scb_active]
	les	di,[bx].SCB_DTA		; ES:DI -> FFB
	mov	dl,es:[di].FFB_DRIVE	; DL = drive #
	X32	<mov ax,es:[di].FFB_DIRCLN>
	X32	<mov [bx].SCB_DIRCLN,ax>
	mov	cx,es:[di].FFB_DIRNUM	; CX = DIRENT #
	push	ds
	pop	es
	ASSUME	ES:DOS
	call	get_bpb			; DI -> BPB
	jc	lf8
	cmp	[di].BPB_FATS,0		; does the volume have a FAT?
	jne	lf1			; yes
	lds	si,[bx].SCB_DTA		; no, so the FFB has its only name
	ASSUME	DS:NOTHING
	add	si,FFB_NAME
	mov	di,offset lfn_name
	mov	cx,size FFB_NAME
	rep	movsb
	jmp	short lf4
lf1:	mov	ax,cx
	call	lfn_ent			; DS:SI -> DIRENT
	jc	lf8
	mov	ax,ERR_NOFILE
	cmp	byte ptr [si],DIRENT_DELETED ; was it deleted since?
	stc
	je	lf8			; yes
	mov	al,cs:[di].BPB_DRIVE
	push	bp
	mov	bp,1			; BP = 1 (copy the LFN entries)
	call	lfn_walk		; DS:SI -> DIRENT again
	mov	bx,bp			; BX = 2 if lfn_name has its LFN
	pop	bp
	jc	lf8
	mov	di,offset lfn_name
	cmp	bx,2			; does it have an LFN?
	je	lf4			; yes
	call	fmt_name		; no, so use its short name
	mov	byte ptr es:[di],0
lf4:	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	push	ds
	pop	es
	mov	di,offset lfn_name
	mov	si,di
	mov	cx,-1
	mov	al,0
	repne	scasb
	not	cx			; CX = length of the name and its null
	lea	ax,[di-1]
	sub	ax,si			; AX = length of the name
	xchg	ax,[bp].REG_CX		; AX = size of the buffer
	cmp	cx,ax			; do they fit?
	ja	lf9			; no (and carry is clear)
	mov	di,[bp].REG_SI
	mov	es,[bp].REG_DS
	ASSUME	ES:NOTHING
	rep	movsb
	clc
	jmp	short lf9
lf8:	mov	[bp].REG_AX,ax
lf9:	jmp	scb_release
ENDPROC	lfn_full

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lfn_path
;
; dsk_getcwd calls this for DL = 0FFh (or a drive # plus 80h), to build the
; path of the directory that the DTA's last search used (or the drive's
; current directory) from each directory's LFN (or if it has none, its short
; name).  If the path doesn't fit in the 64-byte buffer (or it's the root, or
; the volume has no FAT, or there's an error), carry is set, and dsk_getcwd
; builds the usual path of short names instead.  dsk_getcwd saves the path
; (as the drive's path with LFNs) only for a drive # plus 80h.
;
; Inputs:
;	DL = drive #
;	CX = directory (1st cluster)
;	REG_DS:REG_SI -> 64-byte buffer
;
; Outputs:
;	Carry clear if the buffer contains the path; otherwise, carry set
;
; Modifies:
;	AX, BX, SI, DI, DS, ES
;
; Called by:
;	dsk_getcwd
;
DEFPROC	lfn_path,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	X32	<test cx,cx>		; the root?
	stc
	jz	lh0			; yes
	call	get_bpb			; DI -> BPB
	jc	lh0
	cmp	[di].BPB_FATS,0		; does the volume have a FAT?
	jne	lh1			; yes
	stc
lh0:	ret
lh1:	X32	<push dx>
	X32	<push cx>
	mov	bx,[bp].REG_SI
	add	bx,63			; BX -> last byte of buffer
	mov	es,[bp].REG_DS
	ASSUME	ES:NOTHING
	mov	byte ptr es:[bx],0
	X32	<mov dx,cx>		; DX = directory
lh2:	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	X32	<test dx,dx>		; at the root yet?
	jz	lh6			; yes
	call	get_parent		; AX = parent, SCB_DIRCLN = parent
	jc	lh9
	X32	<push ax>
	push	di
	mov	ax,[lfn_dnum]		; AX = subdirectory's DIRENT #
	call	lfn_ent			; DS:SI -> its DIRENT
	jc	lh8
	mov	cx,es:[lfn_dnum]	; CX = DIRENT #
	mov	al,cs:[di].BPB_DRIVE
	push	bp
	mov	bp,1			; BP = 1 (copy the LFN entries)
	call	lfn_walk		; DS:SI -> DIRENT again
	mov	ax,bp			; AX = 2 if lfn_name has its LFN
	pop	bp
	jc	lh8
	mov	di,offset lfn_name
	cmp	ax,2			; does it have an LFN?
	je	lh3			; yes
	call	fmt_name		; no, so use its short name
	mov	byte ptr es:[di],0
lh3:	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	mov	di,offset lfn_name
	mov	cx,-1
	mov	al,0
	repne	scasb
	not	cx
	dec	cx			; CX = length of the name
	pop	di			; DI -> BPB
	X32	<pop ax>		; AX = parent
	sub	bx,cx
	dec	bx			; BX -> room for SCB_PATHCHAR and name
	cmp	bx,[bp].REG_SI		; is there enough room?
	jb	lh9			; no (carry set)
	X32	<xchg dx,ax>		; DX = parent
	push	di
	mov	di,bx
	mov	es,[bp].REG_DS
	ASSUME	ES:NOTHING
	mov	si,[scb_active]
	mov	al,cs:[si].SCB_PATHCHAR
	stosb
	mov	si,offset lfn_name
	rep	movsb
	pop	di
	jmp	lh2
lh8:	pop	di
	X32	<pop ax>
	stc
	jmp	short lh9
lh6:	mov	es,[bp].REG_DS		; ES:BX -> path
	ASSUME	ES:NOTHING
	mov	di,[bp].REG_SI		; ES:DI -> start of buffer
	inc	bx			; skip the leading SCB_PATHCHAR
	lea	cx,[di+64]
	sub	cx,bx			; CX = length of path (and its null)
	mov	si,bx
	push	es
	pop	ds
	ASSUME	DS:NOTHING
	rep	movsb			; (carry is clear)
lh9:	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	X32	<pop cx>
	X32	<pop dx>
	ret
ENDPROC	lfn_path

;;;;;;;;;;
;
; lfn_keep, lfn_back
;
; If SCB_FILENAME holds an LFN, lfn_keep saves it (in lfn_save), and lfn_back
; restores it, since dsk_rename parses the new name before the old one.
;
; Inputs:
;	SCB_FILENAME
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	dsk_rename (lfn_keep), mv_file (lfn_back)
;
DEFPROC	lfn_keep,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	si
	push	di
	mov	si,offset lfn_len
	mov	di,offset lfn_save
	jmp	short lk1
	DEFLBL	lfn_back,near
	push	si
	push	di
	mov	si,offset lfn_save
	mov	di,offset lfn_len
lk1:	call	lfn_mode
	jne	lk9
	push	cx
	push	ds
	push	es
	mov	ds,cs:[dos_data]
	push	ds
	pop	es
	mov	cx,LFN_BLOCK
	rep	movsb
	pop	es
	pop	ds
	pop	cx
lk9:	pop	di
	pop	si
	ret
ENDPROC	lfn_keep

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lfn_alias
;
; Called by add_dirent: if SCB_FILENAME holds an LFN, replace it with a short
; name that's unique in the directory, made as Windows 95 does: the LFN's
; characters before its last period (without spaces or periods) and up to 3
; after it, in upper case (with "_" for any that aren't 8.3 characters),
; with a "~n" tail (eg, "My Notes.txt" becomes "MYNOTE~1.TXT").
;
; Inputs:
;	DI -> BPB
;	SCB_DIRCLN and SCB_FILENAME
;
; Outputs:
;	On success, carry clear, BH = # of DIRENTs needed (lfn_ents)
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, BH, CX, DX
;
; Called by:
;	add_dirent
;
DEFPROC	lfn_alias,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	bx
	push	si
	push	ds
	push	es
	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	mov	al,1			; AL = 1 DIRENT (for a short name)
	call	lfn_mode
	je	la0
	jmp	la8
la0:
	push	es
	pop	ds
	ASSUME	DS:DOS
	push	di
	mov	di,[scb_active]
	lea	di,[di].SCB_FILENAME+1	; ES:DI -> name
	push	di
	mov	cx,size DIR_NAME
	mov	al,' '
	rep	stosb			; blank the name
;
; Find the last period, if any, after any leading periods.
;
	mov	si,offset lfn_buf
	mov	cl,[lfn_len]
la1:	cmp	byte ptr [si],'.'	; (an LFN can't be all periods)
	jne	la2
	inc	si
	loop	la1
la2:	sub	dx,dx			; DX -> extension (none yet)
la3:	lodsb
	cmp	al,'.'
	jne	la4
	mov	dx,si
la4:	loop	la3
	mov	cx,si			; CX -> end of LFN
	pop	di			; DI -> name
	push	di
	mov	si,offset lfn_buf
	test	dx,dx			; is there an extension?
	jz	la5			; no
	mov	cx,dx
	dec	cx			; CX -> last period
la5:	mov	ah,8
	call	lfn_copy		; copy up to 8 characters to the name
	mov	al,8
	sub	al,ah
	mov	[lfn_base],al		; record how many
	pop	di
	push	di
	test	dx,dx
	jz	la6
	mov	si,dx			; SI -> extension
	mov	cl,[lfn_len]
	mov	ch,0
	add	cx,offset lfn_buf	; CX -> end of LFN
	add	di,8
	mov	ah,3
	call	lfn_copy		; copy up to 3 to the extension
;
; Add a "~n" tail to the name, with n starting at 1, until the name is unique.
;
la6:	pop	bx			; BX -> name
	pop	di			; DI -> BPB
	mov	si,1			; SI = n
la7:	push	si
	push	di
	xchg	ax,si
	sub	cx,cx
	mov	si,10
la7a:	sub	dx,dx
	div	si
	push	dx			; push the digits, low to high
	inc	cx
	test	ax,ax
	jnz	la7a
	mov	al,7
	sub	al,cl			; AL = position of "~" (in a full name)
	cmp	al,[lfn_base]
	jb	la7b
	mov	al,[lfn_base]		; or right after the name
la7b:	cbw
	mov	di,bx
	add	di,ax			; ES:DI -> tail
	mov	al,'~'
	stosb
la7c:	pop	ax
	add	al,'0'
	stosb
	loop	la7c
	lea	cx,[bx+8]
	sub	cx,di
	mov	al,' '
	rep	stosb			; fill the rest of the name with spaces
	pop	di
	push	bx
	mov	ax,-1
	mov	bl,0			; BL = 0 (any attributes)
	call	get_dirent		; does the name exist?
	push	es
	pop	ds
	pop	bx
	pop	si
	jc	la7d			; no
	inc	si
	jnz	la7
	mov	ax,ERR_ACCDENIED	; no name left
	stc
	jmp	short la9
la7d:	cmp	ax,ERR_NOFILE		; was it simply not found?
	stc
	jne	la9			; no
	mov	al,[lfn_need]
	inc	ax			; AL = DIRENTs (LFN entries plus 1)
la8:	mov	es:[lfn_ents],al
	clc
la9:	pop	es
	pop	ds
	pop	si
	pop	bx
	mov	bh,cs:[lfn_ents]
	ret
ENDPROC	lfn_alias

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lfn_copy
;
; Copies LFN characters for lfn_alias: spaces and periods are skipped,
; letters are upper-cased, and characters that aren't 8.3 characters become
; "_".
;
; Inputs:
;	AH = maximum # of characters
;	DS:SI -> LFN characters
;	CX -> end of characters
;	ES:DI -> destination
;	DS = ES = DOS
;
; Outputs:
;	AH = maximum minus # of characters copied
;
; Modifies:
;	AX, SI, DI
;
; Called by:
;	lfn_alias
;
DEFPROC	lfn_copy,DOS
	ASSUMES	<DS,DOS>,<ES,DOS>
lch1:	cmp	si,cx
	jae	lch9
	lodsb
	cmp	al,' '
	je	lch1
	cmp	al,'.'
	je	lch1
	call	upper
	push	cx
	push	di
	mov	di,offset FILENAME_CHARS
	mov	cx,FILENAME_CHARS_LEN
	repne	scasb			; an 8.3 character?
	pop	di
	pop	cx
	je	lch2			; yes
	mov	al,'_'
lch2:	stosb
	dec	ah
	jnz	lch1
lch9:	ret
ENDPROC	lfn_copy

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lfn_write
;
; Called by add_dirent when it has found lfn_ents free DIRENTs in a row, the
; last of which is at DS:SI: if an LFN needs them, its LFN entries are written
; to the others (in reverse order, with the checksum of the short name in
; SCB_FILENAME).
;
; Inputs:
;	CX = DIRENT #
;	DS:SI -> DIRENT
;	DI -> BPB
;
; Outputs:
;	On success, carry clear, DS:SI -> DIRENT (it may have been read again)
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, DX, SI, DS
;
; Called by:
;	add_dirent
;
DEFPROC	lfn_write,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	dl,cs:[lfn_ents]
	dec	dl			; DL = # of LFN entries
	jnz	lw1			; there are some
	clc
	ret
lw1:	push	bx
	push	es
	push	ds
	mov	ds,cs:[dos_data]
	mov	si,cs:[scb_active]
	lea	si,[si].SCB_FILENAME+1
	call	lfn_chksum
	pop	ds
	mov	dh,al			; DH = checksum
	mov	bl,dl			; BL = # of LFN entries
	mov	bh,dl			; BH = sequence # of the 1st one
lw2:	mov	al,bh
	mov	ah,0
	neg	ax
	add	ax,cx			; AX = DIRENT # minus sequence #
	call	lfn_ent			; DS:SI -> entry
	jc	lw8
	mov	al,bh
	cmp	al,bl			; is it the LFN's last part?
	jne	lw3			; no
	or	al,LFN_LAST
lw3:	mov	[si].LFN_SEQ,al
	mov	[si].LFN_ATTR,DIRATTR_LFN
	mov	[si].LFN_TYPE,0
	mov	[si].LFN_SUM,dh
	mov	[si].LFN_CLN,0
	push	bx
	push	cx
	push	dx
	push	di
	push	ds
	pop	es
	lea	di,[si].LFN_NAME1	; ES:DI -> 1st character
	mov	al,bh
	dec	ax
	mov	ah,LFN_CHARS
	mul	ah
	xchg	bx,ax			; BX = position of the 1st character
	mov	dl,cs:[lfn_len]
	mov	dh,0			; DX = length of LFN
	mov	cx,LFN_CHARS
lw4:	mov	ax,-1			; padding after the end
	cmp	bx,dx
	ja	lw5
	mov	ax,0			; a zero at the end
	je	lw5
	mov	al,cs:lfn_buf[bx]	; a character before it
lw5:	stosw
	inc	bx
	cmp	cl,LFN_CHARS - 4	; was that the last of LFN_NAME1?
	jne	lw6			; no
	add	di,LFN_NAME2 - LFN_NAME1 - 10
lw6:	cmp	cl,LFN_CHARS - 10	; or the last of LFN_NAME2?
	jne	lw7			; no
	add	di,LFN_NAME3 - LFN_NAME2 - 12
lw7:	loop	lw4
	pop	di
	pop	dx
	pop	cx
	pop	bx
	mov	ds:[BUF_DIRTY],1
	dec	bh
	jnz	lw2
	mov	ax,cx
	call	lfn_ent			; DS:SI -> DIRENT again
lw8:	pop	es
	pop	bx
	ret
ENDPROC	lfn_write

DOS	ends

	end
