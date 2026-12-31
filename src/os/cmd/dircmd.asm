;
; BASIC-DOS Directory Listing Command
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; DIR (cmdDir) and its helpers; the other directory commands, and the helpers
; that DIR shares with them (eg, chkDir), are in dirmisc.asm, and the options
; that aren't part of the core (/F, /N, /R, /S, /T, /V, and /Z) are in
; diropt.asm.  EXIT /R (cmdRestart) is here, too.
;
; DIR lists each name and extension in PC DOS's columns (eg, "CONFIG   SYS",
; with the extension in column 10); define DIRDOTS to list each name with its
; period instead (eg, "BDSYS"), with its size ending in column 23.
;
;	DIRDOTS equ 1
	DOSFFB equ 1
	DOSFUNC equ 1
	include	cmd.inc
	include	dircmd.inc

CODE    SEGMENT

	EXTNEAR	<chkString,chkDir,fileError,genUpper,printCRLF>
	EXTNEAR	<dirFull,dirLong,dirOpts,dirSort,dirPull,dirSubs,dirSum>
	EXTNEAR	<callUpper,dirPath,dirSpace>
	EXTNEAR	<askSure,getToken,restartMsg,usageError>
	EXTSTR	<DIR_DEF,PERIOD>
	EXTBYTE	<VERB_FIND>

        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdDir
;
; Print a directory listing for the specified filespec.  Hidden files are
; listed only with /A (in BASIC-DOS, only the hidden attribute keeps a file
; out of a listing, so system files are listed, too), and with /S, the
; matching files in every subdirectory are listed as well, each directory with
; its own header and totals, followed by the grand totals (see dirTree and
; dirSubs).  /W lists only the names (with a path char after each directory),
; in as many 16-character columns as the console has room for (eg, 5 in 80).
; /N, /T, and /Z sort each directory's listing by name, by date and time, or by
; size, and /R reverses the sort (see dirSort).  /F lists only the full name of
; each match, one per line, and the grand totals (see dirFull).  /V verifies
; each file, by reading it, and prints its CRC (see dirSum).  /F, /N, /R, /S,
; /T, /V, and /Z aren't part of the core, so dirOpts checks them through
; genUpper, which reports "Not enough memory" if it isn't loaded.  With
; BDOS32, each line ends with the file's full name (its LFN, if any; see
; dirLong).  If the filespec is in an archive, we don't get here (see arcSpec).
;
; Inputs:
;	BX -> CMDHEAP
;	DS:SI -> filespec (with length CX)
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	KEYWORD_TOKENS (DIR)
;
DEFPROC	cmdDir
	LOCVAR	dirFlags,byte		; DIRF_* flags (first; see DIR_FLAGS)
	LOCVAR	dirAttr,byte		; search attributes
	LOCVAR	dirClus,word		; bytes per cluster
	LOCVAR	dirFiles,dword		; grand totals, for /F and /S (see
	LOCVAR	dirBytes,dword		; dirAdd in diropt.asm)
	LOCVAR	dirDrive,word		; drive letter (for dirSpace, too)
	LOCVAR	dirFree,word		; available clusters
	LOCVAR	dirWide,byte		; /W columns per row (0 without /W)
	LOCVAR	dirCol,byte		; /W columns left in the current row
;
; Any of /F, /N, /R, /S, /T, /V, and /Z (whose PSP_LETTERS bits are DIRF_*
; flags; see dircmd.inc) goes to dirOpts, which checks them and returns the
; flags.  /A and /F are the only letters from A to H, and /N the only one from
; I to P, that DIR accepts (see CMD_SWITCHES), so the low word of PSP_LETTERS
; can be merged with the high word (/A's bit is masked off).
;
	mov	ax,word ptr ds:[PSP_LETTERS+2]
	or	ax,word ptr ds:[PSP_LETTERS]; AL = /F bit, AH = /N and /Z bits
	and	ax,DIRF_AL OR DIRF_AH
	jz	di0			; no (AX = 0)
	mov	dx,offset dirOpts
	call	genUpper		; AL = their DIRF_* flags
	jnc	di0
	ret				; (the error was reported)
di0:	ENTER
	mov	[dirFlags],al
	mov	di,si
	add	di,cx			; DI -> end of filespec
	call	chkDir			; is the filespec a directory?
	jc	di1			; no
	push	si
	mov	cx,DIR_DEF_LEN
	mov	si,offset DIR_DEF
	REPS	MOVS,ES,CS,BYTE		; yes, so append DIR_DEF
	pop	si
;
; Split the filespec into its directory part (which dirTree extends with the
; name of each subdirectory) and its last component (eg, "*.*"), which we
; save at DIR_PAT.
;
di1:	mov	dx,si			; DX -> after the last ':' or path char
di1a:	lodsb
	cmp	al,':'
	je	di1b
	cmp	al,[bx].PATH_CHAR
	jne	di1c
di1b:	mov	dx,si
di1c:	test	al,al
	jnz	di1a
	mov	si,dx
	lea	di,[bx+DIR_PAT]
di1d:	lodsb
	stosb
	test	al,al
	jnz	di1d
	mov	di,dx			; DI -> end of the directory part
	mov	al,14h			; AL = attributes (DIRATTR_SUBDIR and
	TESTSW	<'A'>			; DIRATTR_SYSTEM); /A?
	jz	di2			; no
	or	al,02h			; yes (add DIRATTR_HIDDEN)
di2:	mov	[dirAttr],al
	cbw				; AH = 0 (AL is 14h or 16h)
	TESTSW	<'W'>			; /W?
	jz	di4			; no (AH = 0)
	mov	ah,[bx].CON_COLS
	mov	cl,4
	shr	ah,cl			; AH = # of 16-character columns
di4:	mov	[dirWide],ah
	call	dirTree
	jc	di8
	test	[dirFlags],DIRF_LISTED	; did anything match?
	jz	di7			; no
di5:	test	[dirFlags],DIRF_FULL	; /F? (carry clear)
	jnz	di9			; yes, so no bytes free
	mov	ax,offset dirSpace
	call	callUpper		; print a large volume's bytes free
	jnc	di9			; (carry set if it didn't)
	mov	ax,[dirFree]
	mul	[dirClus]		; DX:AX = total # bytes free
	PRINTF	<"%26,ld bytes free",13,10>,ax,dx
	jmp	short di9		; (PRINTF leaves carry clear)
di7:	call	dirSpec			; restore the original filespec
;
; Nothing matched, but if everything was requested ("*.*"), then this is an
; empty root directory (every other directory has "." and ".."), which is
; listed like any other directory, with no files.  Since there's no match,
; we fill in the FFB's drive and directory for dirHeader ourselves (including
; the first word of FFB_RESERVED, which BDOS32 uses as the directory's high
; cluster word).
;
	cmp	word ptr [di],'*' OR ('.' SHL 8)
	jne	di7b			; (DI -> DIR_PAT's copy)
	cmp	word ptr [di+2],'*'
	jne	di7b
	mov	ax,word ptr [bx].LINEBUF
	and	al,1Fh
	dec	ax			; AL = drive # (if AH is ':')
	cmp	ah,':'			; does the filespec have a drive?
	je	di7a			; yes
	mov	ah,DOS_DSK_GETDRV
	int	21h			; AL = current drive #
di7a:	mov	ds:[PSP_DTA].FFB_DRIVE,al
	sub	ax,ax
	mov	ds:[PSP_DTA].FFB_DIRCLN,ax
	mov	word ptr ds:[PSP_DTA].FFB_RESERVED,ax
	or	[dirFlags],DIRF_EMPTY
	call	dirList
	jnc	di5
	jmp	short di8
di7b:	mov	ax,ERR_NOFILE
di8:	lea	si,[bx].LINEBUF		; DS:SI -> filespec
	mov	dx,offset VERB_FIND
	call	fileError
di9:	LEAVE
	ret
ENDPROC	cmdDir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirTree
;
; List the files in a directory that match DIR_PAT, and then for /S, do the
; same for each of its subdirectories (recursively; see dirSubs, which is
; reached only after dirOpts has checked that it's loaded).
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> end of the directory part of the filespec (in LINEBUF)
;	BP -> cmdDir's frame
;
; Outputs:
;	Carry set on error (AX = error code), but not if nothing matches
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	cmdDir, dirSubs
;
DEFPROC	dirTree
	call	dirSpec			; append DIR_PAT to the directory part
	call	dirFirst		; find the first match
	jnc	dt1
	cmp	al,ERR_NOFILE		; no matches?
	mov	cx,0			; (CX = # of files; see dirAdd)
	je	dt2			; yes
	stc				; no, some other error
dt9:	ret
dt1:	call	dirList			; list the matches
	jc	dt9
dt2:	test	[dirFlags],DIRF_SUBS	; /S?
	jz	dt9			; no (carry clear)
	jmp	dirSubs			; yes
ENDPROC	dirTree

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirSpec
;
; Append DIR_PAT to the directory part of the filespec, and (dirFirst) find the
; first match in the DTA.
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> end of the directory part of the filespec (in LINEBUF)
;	BP -> cmdDir's frame
;
; Outputs:
;	For dirFirst, carry set on error (AX = error code)
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	cmdDir, dirHeader (via dirFirst), dirSort (via dirFirst), dirSubs (via
;	dirFirst), dirTree (also via dirFirst)
;
DEFPROC	dirSpec
	push	di
	lea	si,[bx+DIR_PAT]
ds1:	lodsb
	stosb
	test	al,al
	jnz	ds1
	pop	di
	ret
	DEFLBL	dirFirst,near
	mov	cl,[dirAttr]
	mov	ch,0			; CX = search attributes
	lea	dx,[bx].LINEBUF		; DX -> filespec
	mov	ah,DOS_DSK_FFIRST
	int	21h
ds9:	ret
ENDPROC	dirSpec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirList
;
; List the matches of a search (the first of which is in the DTA), after the
; directory's header (see dirHeader), followed by their totals.  For an
; empty root directory (DIRF_EMPTY), there are no matches, only totals.  For
; /N, /T, or /Z, dirHeader has sorted the matches (see dirSort), and dirPull
; gets each one in turn.  dirFull lists them instead for /F.
;
; Inputs:
;	BX -> CMDHEAP
;	BP -> cmdDir's frame
;
; Outputs:
;	Carry set on error (AX = error code); otherwise, the totals, for
;	dirSubs (CX = # of files, DX:AX = # of bytes; see dirAdd)
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	cmdDir, dirTree
;
DEFPROC	dirList
	test	[dirFlags],DIRF_FULL	; /F?
	jz	dl0			; no
	jmp	dirFull			; yes
dl0:	call	dirHeader
	jc	ds9
	push	di
	mov	al,[dirWide]
	mov	[dirCol],al		; (for /W, a new row)
;
; Use CX to maintain the total number of files, and the top two words of the
; stack to maintain the total number of bytes.
;
	sub	cx,cx
	push	cx
	push	cx
	test	[dirFlags],DIRF_EMPTY	; is there nothing to list?
	jz	dl4			; no
	jmp	dl7			; yes
dl4:	push	cx
	call	splitName		; AX = name length, CX, SI, DI
	mov	dl,' '			; (a hidden file gets '*' instead)
	mov	dh,ds:[PSP_DTA].FFB_ATTR ; DH = attributes (%c ignores it)
	test	dh,02h			; DIRATTR_HIDDEN?
	jz	dl4a
	mov	dl,'*'
dl4a:	cmp	[dirWide],ah		; /W (AH = 0)?
	je	dl6			; no
;
; With /W, each entry is its entire name (eg, "HELP.TXT"), followed by the
; '*' of a hidden file or the path char of a directory, padded to fill its
; 16-character column (or 13 characters for the last column in a row).
;
	test	dh,10h			; DIRATTR_SUBDIR?
	jz	dl5			; no
	mov	dl,[bx].PATH_CHAR	; yes, so a directory gets a path char
dl5:	mov	al,16			; (AH and CH are zero)
	dec	[dirCol]		; is this the last column in the row?
	jnz	dl5a			; no
	mov	al,13
dl5a:	sub	al,cl			; AX = width of the char's field
	PRINTF	<"%s%-*c">,si,ax,dx
	cmp	[dirCol],ch		; was it the last column?
	jne	dl5b			; no
	mov	al,[dirWide]
	mov	[dirCol],al		; yes, so start a new row
	call	printCRLF
dl5b:	jmp	dl6c
	IFDEF	DIRDOTS
;
; Otherwise, each entry is its entire name and its '*' or space, followed by
; its size (or <DIR>) right-aligned to end in column 23, so that a line takes
; 39 columns (unless a long name and a large size need more), or two columns
; less if the console has only 38 (see below).
;
dl6:	mov	ax,22
	cmp	[bx].CON_COLS,40	; is there room for that?
	jae	dl6g			; yes
	mov	al,20
dl6g:	sub	ax,cx			; AX = width of the size field
	test	dh,10h			; DIRATTR_SUBDIR?
	jnz	dl6a			; yes
	PRINTF	<"%s%c%*lu">,si,dx,ax,ds:[PSP_DTA].FFB_SIZE,:2
	jmp	short dl6b
dl6a:	sub	al,4			; AX = width of the '<' field
	mov	cl,3Ch			; CX = '<'
	PRINTF	<"%s%c%*cDIR",3Eh>,si,dx,ax,cx
	ELSE
;
; Otherwise, each entry is its name and extension in PC DOS's columns (eg,
; "CONFIG   SYS", with the extension in column 10) and its '*' or space,
; followed by its size (or <DIR>) in 10 columns, so that a line takes 39
; columns.  But a 40-column console with borders has only 38, and a line that
; fills the console is followed by a blank line, so there, sizes get 8 columns.
;
dl6:	PRINTF	<"%-8.*s %-3s%c">,ax,si,di,dx
	mov	ax,10			; AX = width of the size field
	cmp	[bx].CON_COLS,40	; is there room for that?
	jae	dl6g			; yes
	mov	al,8
dl6g:	test	dh,10h			; DIRATTR_SUBDIR?
	jnz	dl6a			; yes
	PRINTF	<"%*lu">,ax,ds:[PSP_DTA].FFB_SIZE,:2
	jmp	short dl6b
dl6a:	sub	al,4			; AX = width of the '<' field
	mov	cl,3Ch			; CX = '<' (%c ignores CH)
	PRINTF	<"%*cDIR",3Eh>,ax,cx
	ENDIF
dl6b:	mov	ax,offset dirSum
	call	callUpper		; print the file's CRC, for /V
	mov	si,PSP_DTA + FFB_TIME
	lodsw
	xchg	cx,ax			; CX = FFB_TIME
	lodsw				; AX = FFB_DATE
	PRINTF	<" %2M-%02D-%02X %2G:%02N%A">,ax,ax,ax,cx,cx,cx
	mov	ax,offset dirLong
	call	callUpper		; print the file's full name (LFN)
	call	printCRLF
	DEFLBL	dirNoSum,near		; (or if there isn't one, an error)
;
; Update our totals (directories, whose sizes are zero, aren't counted).  If
; the bytes reach 4Gb, their total stays there (it's always within 64K of it).
;
dl6c:	mov	si,PSP_DTA + FFB_SIZE
	lodsw				; AX = FFB_SIZE.LW, SI -> FFB_SIZE.HW
	pop	cx
	pop	di
	add	ax,di
	pop	dx
	adc	dx,[si]			; DX:AX = our updated byte total
	sbb	di,di
	or	dx,di			; (DX = FFFFh if it reached 4Gb)
	push	dx
	push	ax
	test	byte ptr [si+FFB_ATTR-FFB_SIZE-2],10h
	jnz	dl6f			; it's a DIRATTR_SUBDIR
	inc	cx			; increment our file total
dl6f:	test	[dirFlags],DIRF_NAME OR DIRF_SIZE OR DIRF_TIME
	jz	dl6d			; not sorted (/N, /T, or /Z)
	call	dirPull			; sorted, so get the next entry
	jmp	short dl6e
dl6d:	mov	ah,DOS_DSK_FNEXT
	int	21h
dl6e:	jc	dl7
	jmp	dl4

dl7:	mov	al,[dirCol]
	cmp	al,[dirWide]		; is a /W row unfinished?
	je	dl7a			; no
	call	printCRLF		; yes
dl7a:	PRINTF	<"%8,d files %11,lu bytes",13,10>,cx; (the # of bytes is
	pop	ax			; already on the stack)
	pop	dx			; DX:AX = total # bytes
	pop	di
	ret				; (PRINTF leaves carry clear)
ENDPROC	dirList

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dirHeader
;
; Print the header of a directory listing: the path of the directory being
; listed (which the kernel derives from the FFB of the filespec's first
; match), and a blank line.  Before the first listing, the drive's volume
; label is printed, too, and the drive's cluster size and available clusters
; are saved for the bytes free; searching for the volume label replaces the
; FFB, so the first match is found again (unless there's none; see DIRF_EMPTY).
; For /N, /T, or /Z, dirSort then sorts the matches.
;
; Inputs:
;	BX -> CMDHEAP
;	BP -> cmdDir's frame
;	DTA -> FFB of the first match
;
; Outputs:
;	If carry clear, the DTA contains the first match (in sorted order,
;	for /N, /T, or /Z); otherwise, AX = error code
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	dirList
;
DEFPROC	dirHeader
	mov	al,ds:[PSP_DTA].FFB_DRIVE
	push	ax
	add	al,'A'
	cbw
	mov	[dirDrive],ax		; drive letter
	pop	dx
	test	[dirFlags],DIRF_LISTED	; was the volume label printed?
	jz	dh0			; no
	call	printCRLF
	jmp	dh4
dh0:	or	[dirFlags],DIRF_LISTED
	inc	dx			; DL = 1-based drive #
	mov	ah,DOS_DSK_GETINFO
	int	21h			; get disk info for drive
	jnc	dh0a
dh0r:	ret
;
; We primarily want the cluster size, in bytes, which this call doesn't
; provide directly; we must multiply bytes per sector (CX) by sectors per
; cluster (AX).
;
dh0a:	mov	[dirFree],bx		; available clusters
	mul	cx
	mov	bx,ds:[PSP_HEAP]	; BX -> CMDHEAP again
	mov	[dirClus],ax		; bytes per cluster
	push	di
	lea	di,[bx+DIR_TMP]		; (past the filespec in LINEBUF)
	mov	dx,di			; DX -> volume label filespec
	mov	ax,[dirDrive]
	mov	ah,':'
	stosw				; "d:"
	mov	al,[bx].PATH_CHAR
	stosb				; path char
	mov	si,offset DIR_DEF
	mov	cx,DIR_DEF_LEN
	REPS	MOVS,ES,CS,BYTE		; and DIR_DEF
	pop	di
	mov	cl,08h			; CX = attributes (DIRATTR_VOLUME)
	mov	ah,DOS_DSK_FFIRST
	int	21h
	jnc	dh1
	cmp	al,ERR_NOFILE		; is there no volume label?
	stc
	jne	dh0r			; no, some other error
dh1:	pushf
	PRINTF	<"Volume in drive %c ">,[dirDrive]
	popf
	jnc	dh2
	PRINTF	<"has no label",13,10>
	jmp	short dh2a
dh2:	push	di
	call	splitName		; AX = name length, SI, DI
	PRINTF	<"is %-8.*s%s",13,10>,ax,si,di
	pop	di
dh2a:	test	[dirFlags],DIRF_EMPTY	; is there a match to find again?
	jnz	dh4			; no (a label's FFB is the root's, too)
	call	dirFirst		; find the first match again
	jc	dh9
dh4:	lea	si,[bx+DIR_TMP]		; DS:SI -> 64-byte path buffer
	mov	dl,0FFh			; DL = 0FFh (the FFB's directory)
	mov	ah,DOS_DSK_GETCWD
	int	21h
	jc	dh5			; (eg, the path doesn't fit)
	mov	dl,[bx].PATH_CHAR
	PRINTF	<"Directory of %c:%c%s",13,10,13,10>,[dirDrive],dx,si
dh4a:	mov	al,[dirFlags]
	test	al,DIRF_NAME OR DIRF_SIZE OR DIRF_TIME; sorted? (carry clear)
	jz	dh9			; no
	jmp	dirSort			; yes
dh5:	xchg	cx,ax			; CX = error code
	mov	ax,offset dirPath
	call	callUpper		; print the filespec's path instead
	jnc	dh4a
	xchg	ax,cx			; AX = error code
dh9:	ret
ENDPROC	dirHeader

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; splitName
;
; Separate the name in the DTA's FFB into a name and an extension (eg, for
; DIR's columns, or a volume label without its period).
;
; Inputs:
;	DTA -> FFB
;
; Outputs:
;	AX = name length, CX = total length (including any period and
;	extension), SI -> name, DI -> extension (null-terminated)
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	dirHeader, dirList
;
DEFPROC	splitName
	mov	si,PSP_DTA + FFB_NAME
;
; Beginning of "stupid" code to separate filename into name and extension.
;
	DOSUTIL	STRLEN
	xchg	cx,ax			; CX = total length
	cmp	byte ptr [si],'.'	; is it "." or ".."?
	je	sn1			; yes, so there's no extension
	mov	dx,offset PERIOD
	call	chkString		; does the filename contain a period?
	jc	sn1			; no
	mov	ax,di
	sub	ax,si			; AX = partial filename length
	inc	di			; DI -> character after period
	ret
sn1:	mov	ax,cx			; AX = complete filename length
	mov	di,si
	add	di,ax
;
; End of "stupid" code (which I'm tempted to eliminate, but since it's done...)
;
	ret
ENDPROC	splitName

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdRestart
;
; EXIT /R restarts the system, after asking first.  It's in the core, so that
; a machine with little memory can be restarted.  What it's about to do is
; displayed only if restartMsg is loaded, since the core has no room for it.
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF
;
; Outputs:
;	Carry set if error
;
; Modifies:
;	Any
;
; Called by:
;	cmdExit (via genUpper)
;
DEFPROC	cmdRestart
	mov	dl,[bx].CMD_ARG
	call	getToken		; anything besides switches?
	jnc	re8			; yes, and that's an error
	mov	ax,offset restartMsg
	call	callUpper		; (if it's loaded)
	call	askSure
	jnz	re9			; no (and carry is clear)
	DOSUTIL	RESTART			; this shouldn't return
re8:	jmp	usageError
re9:	ret
ENDPROC	cmdRestart

CODE	ENDS

	end
