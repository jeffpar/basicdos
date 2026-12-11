;
; BASIC-DOS Code Generator Regions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; genRegion generates a program's lines out of order, so that a program whose
; first forward jump goes far ahead (eg, a GOSUB to a subroutine at the end)
; doesn't have to wait for every line before it to be generated.
;
; A region is a run of the program's lines that has been generated in order,
; and it ends with a cap (see genMore), where generation of the region will
; resume.  The program starts with one region (region 0), whose cap is the one
; genInit generates.  When the program takes a forward jump to a line that
; hasn't been generated yet, we start a new region at that line (at the end of
; the code), and the region whose lines would have reached it stops there
; instead; when a region reaches the line where the next region starts, it
; ends with a JMP to that region's code.  When every region has reached the
; end of the program (or the next region), the code is complete (GEN_DONE).
;
; Since a region's lines end where the next region begins, every line is still
; generated exactly once.  However, lines are generated in the order the
; program reaches them, so a DEFINT (for example) affects the lines generated
; after it, which are usually the lines the program runs after it, and a NEXT
; pairs with the open FOR on the nearest line before it (see findCtl).
;
; genInit reserves the table of regions at the end of the program's first code
; block, but only if this module is loaded (see genUpper); otherwise, genMore
; generates the lines in order, as it does for a single line (eg, a command
; typed at the prompt).  If the table is full, a forward jump just generates
; the lines that lead to it, as genMore would.
;
	GENDEFS equ 1
	include	cmd.inc
	include	gen.inc
	include	8086.inc

CODE	SEGMENT

	EXTNEAR	<ensureRoom,getNextLine,genRedir,genRedirEnd,genCommands>
	EXTNEAR	<checkCtl,patchJmp,emitJmp,undefLine,genCallCS>
	EXTNEAR	<genMore,genMoreSeq,genMoreErr>

	ASSUME	CS:CODE, DS:DATA, ES:DATA, SS:DATA
;
; The table of regions (see initRegions) begins with the number of open
; regions (zero until genRegion first runs) and the number of REGIONs that
; follow; a region whose REG_CAP segment is zero is free (or hasn't been
; capped yet).
;
REGION		struc
REG_CAP		dd	?		; 00h: the region's cap
REG_PTR		dd	?		; 04h: LINE_PTR of its last line
REG_LEN		dw	?		; 08h: LINE_LEN of its last line
REG_NUM		dw	?		; 0Ah: LINE_NUM of its last line
REG_STOP	dw	?		; 0Ch: LINE_NUM where it ends (or 0)
REG_NEXT	dd	?		; 0Eh: the code of the region there
REGION		ends

	ASSERT	<size REGION>,EQ,REG_SIZE
REG_GAP		equ	2		; lines to skip without a new region
VC_TABLE	equ	LBL_MAPLEN * 2 + 2 + REG_MAX * REG_SIZE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genRegion
;
; genMore jumps here (with the same stack), after it has made sure there's
; enough stack space, so that we can generate the lines that the placeholder
; (or cap) that called genMore needs.
;
; Inputs:
;	Return address -> byte following the placeholder
;
; Outputs:
;	DS -> first var block (if any; see genCode)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genInit, genMore
;
DEFPROC	genRegion,FAR
	mov	bx,ss:[PSP_HEAP]
	mov	ax,ss
	cmp	ss:[bx].LINE_PTR._SEG,ax; generating a single line?
	jne	gr0			; no
	jmp	genMoreSeq		; yes, so there's only one cap
gr0:	push	bp
	mov	bp,sp
	sub	word ptr [bp+2],5	; return to the placeholder
	push	ss
	pop	ds
	mov	es,[bp+4]
	push	es:[CBLK_DATA]		; [bp-2] = placeholder's data segment
	sub	sp,10			; [bp-4] = region, [bp-6] = its stop,
					; [bp-8] = first line of a new region,
					; [bp-12] -> that line
	call	getRegions		; ES:SI -> table of regions
	cmp	byte ptr es:[si],0	; any regions yet?
	jne	gr1			; yes
;
; Region 0 is the program's first (and so far, only) region, so its cap is
; the one at the end of the code, and its last line is the current line.
;
	inc	byte ptr es:[si]	; one region is open
	inc	si
	inc	si			; ES:SI -> region 0
	mov	[bp-4],si
	call	endCode			; DX:AX -> end of the code
	sub	ax,5			; DX:AX -> its cap
	call	saveRegion
;
; If the placeholder is a region's cap, generate more of that region.
;
gr1:	mov	dx,[bp-2]
	mov	cx,[bp+2]		; DX:CX -> placeholder
	call	getRegionsN		; BX = number of regions
	inc	si
	inc	si			; ES:SI -> first region
gr1a:	cmp	es:[si].REG_CAP._OFF,cx
	jne	gr1b
	cmp	es:[si].REG_CAP._SEG,dx	; is it this region's cap?
	je	gr5x			; yes
gr1b:	add	si,size REGION
	dec	bx
	jnz	gr1a
;
; Otherwise, it's either a reference to a line (see genGoto) or the JMP that
; skips a FOR or WHILE loop, whose body follows the JMP, a dword, and the
; loop's line # and position (see pushCtl); either way, its block's LBLREF
; table has an entry.
;
	mov	es,dx			; ES:CX -> placeholder
	mov	ax,cx
	or	ax,LBL_RESOLVE		; AX = LBL_IP of a reference
	mov	bx,cx
	add	bx,13			; BX = LBL_IP of a loop
	mov	si,es:[CBLK_REFS]	; (FBLK_REFS is the same)
gr2:	cmp	si,es:[BLK_SIZE]	; end of the LBLREF table?
	jae	gr2x			; yes (this shouldn't happen)
	cmp	es:[si].LBL_IP,ax	; is it the reference?
	je	gr3			; yes
	cmp	es:[si].LBL_IP,bx	; is it the loop?
	jne	gr2a			; no
	cmp	es:[si].LBL_NUM,CTL_WHILE
	jb	gr2a			; no
	jmp	gr4			; yes
gr2a:	add	si,size LBLREF
	jmp	gr2
gr2x:	jmp	grErr
gr5x:	jmp	gr5
;
; For a reference, find the line, and the open region whose lines would reach
; it (ie, it's after the region's last line, and before where it stops).
;
gr3:	mov	ax,es:[si].LBL_NUM	; AX = label #
	mov	[bp-6],ax
	cmp	es:[BLK_SIG],SIG_CBLK	; in a code block (not a DEF block)?
	jne	gr3x			; no
	call	findText		; DX = the line's position
	push	ss
	pop	ds
	jc	gr3x			; no such line
	mov	[bp-8],cx
	mov	[bp-10],di
	mov	[bp-12],bx
	call	getRegionsN		; BX = number of regions
	inc	si
	inc	si			; ES:SI -> first region
gr3a:	cmp	es:[si].REG_CAP._SEG,0	; is the region open?
	je	gr3b			; no
	cmp	dx,es:[si].REG_NUM	; is the line after its last line?
	jbe	gr3b			; no
	mov	ax,es:[si].REG_STOP
	dec	ax			; (so that no stop is 0FFFFh)
	cmp	dx,ax			; and before where it stops?
	jbe	gr3c			; yes
gr3b:	add	si,size REGION
	dec	bx
	jnz	gr3a
gr3x:	mov	ax,[bp-6]
	call	undefLine		; "Undefined line number"
	jmp	grErr
;
; If the line is only a line or two beyond the region's last line, or there's
; no room for another region, just generate more of the region.
;
gr3c:	mov	ax,dx
	sub	ax,es:[si].REG_NUM	; AX = lines beyond its last line
	cmp	ax,REG_GAP
	jbe	gr5x
	push	si
	call	getRegionsN		; BX = number of regions
	lea	di,[si+2]		; ES:DI -> first region
	pop	si
gr3d:	cmp	es:[di].REG_CAP._SEG,0	; is this region free?
	je	gr3e			; yes
	add	di,size REGION
	dec	bx
	jnz	gr3d
	jmp	gr5			; no free region
;
; Start a new region (ES:DI) at the line, or at any blank lines just before it
; (see findText), and stop the old region (ES:SI) where the new one starts.
;
gr3e:	mov	cx,[bp-8]		; CX = first line of the new region
	mov	ax,[bp-10]
	mov	es:[di].REG_PTR._OFF,ax
	mov	ax,[bp-12]
	mov	es:[di].REG_PTR._SEG,ax
	mov	es:[di].REG_LEN,0	; (so getNextLine starts at that line)
	mov	ax,cx
	dec	ax
	mov	es:[di].REG_NUM,ax
	mov	ax,es:[si].REG_STOP
	mov	es:[di].REG_STOP,ax	; the new region ends where the old
	mov	es:[si].REG_STOP,cx	; one did, and the old one ends here
	mov	ax,es:[si].REG_NEXT._OFF
	mov	es:[di].REG_NEXT._OFF,ax
	mov	ax,es:[si].REG_NEXT._SEG
	mov	es:[di].REG_NEXT._SEG,ax
	call	endCode			; DX:AX -> end of the code, where the
	mov	es:[si].REG_NEXT._OFF,ax; new region's code will start
	mov	es:[si].REG_NEXT._SEG,dx
	call	getRegions
	inc	byte ptr es:[si]	; one more region is open
	mov	si,di
	jmp	short gr5
;
; For a loop, the open region with the nearest last line at or after the
; loop's line is the one that generates its NEXT or WEND.
;
gr4:	mov	si,cx
	mov	dx,es:[si+11]		; DX = position of the loop's line
	call	getRegionsN		; BX = number of regions
	inc	si
	inc	si			; ES:SI -> first region
	sub	di,di			; DI = nearest region (none yet)
	mov	cx,0FFFFh		; CX = its last line
gr4a:	cmp	es:[si].REG_CAP._SEG,0	; is the region open?
	je	gr4b			; no
	mov	ax,es:[si].REG_NUM
	cmp	ax,dx			; is its last line the loop or after?
	jb	gr4b			; no
	cmp	ax,cx			; and the nearest so far?
	jae	gr4b			; no
	xchg	cx,ax
	mov	di,si
gr4b:	add	si,size REGION
	dec	bx
	jnz	gr4a
	mov	si,di
	test	si,si			; did we find one?
	jnz	gr5			; yes
	mov	es,[bp-2]
	call	checkCtl		; no, so it's "FOR without NEXT" (etc)
	jmp	grErr
;
; Generate more of the region at ES:SI, starting at its cap (if it's at the
; end of the code), or at the end of the code (with a JMP there from its cap,
; if it has one).
;
gr5:	mov	[bp-4],si
	mov	ax,es:[si].REG_STOP
	mov	[bp-6],ax
	mov	bx,ds:[PSP_HEAP]
	mov	ax,es:[si].REG_PTR._OFF
	mov	[bx].LINE_PTR._OFF,ax
	mov	ax,es:[si].REG_PTR._SEG
	mov	[bx].LINE_PTR._SEG,ax
	mov	ax,es:[si].REG_LEN
	mov	[bx].LINE_LEN,ax
	mov	ax,es:[si].REG_NUM
	mov	[bx].LINE_NUM,ax
	les	di,es:[si].REG_CAP	; ES:DI -> its cap, if any
	call	endCode			; DX:AX -> end of the code
	mov	cx,es
	jcxz	gr6			; no cap yet (it's a new region)
	lea	si,[di+5]
	cmp	si,ax			; is the cap at the end of the code?
	jne	gr5a			; no
	cmp	cx,dx
	je	gr7			; yes, so generate from the cap
gr5a:	mov	si,di			; ES:SI -> cap
	push	ax
	call	patchJmp		; JMP from the cap to the end
	pop	ax
gr6:	mov	es,dx
	mov	di,ax			; ES:DI -> end of the code

gr7:	mov	ax,CODE_ROOM
	call	ensureRoom		; make sure there's room for a line
	jc	grErr
	mov	si,ds:[PSP_HEAP]
	mov	ax,[si].LINE_NUM
	inc	ax
	cmp	ax,[bp-6]		; is the next line where it ends?
	je	grJmp			; yes
	call	getNextLine
	jc	grEnd			; no more lines
	call	genRedir		; any ":>" redirection?
	jc	grErr			; yes, but it's invalid
	push	ax
	push	dx
	push	cx
	call	genCommands		; generate code
	pop	cx
	pop	dx
	pop	ax
	jc	grErr
	test	ax,ax			; was the line redirected?
	jz	gr8			; no
	mov	si,ds:[PSP_HEAP]
	mov	[si].LINE_LEN,ax	; restore the line's length
	call	genRedirEnd		; and end the redirection
	jc	grErr
gr8:	call	chkPlace		; is the placeholder still there?
	je	gr7			; yes, so generate another line
	mov	dx,es
	mov	ax,di			; DX:AX -> the region's new cap
	call	saveRegion
	GENCALL	genMore			; cap the region again
gr9:	mov	es:[BLK_FREE],di
	mov	bx,ds:[PSP_HEAP]
	mov	ds,[bx].VBLKDEF.BDEF_NEXT
	ASSUME	DS:NOTHING
	mov	sp,bp
	pop	bp
	ret
	ASSUME	DS:DATA

grErr:	push	ss
	pop	ds
	jmp	genMoreErr		; (which resets SP)
;
; The region has reached the next region, so jump to that region's code.
;
grJmp:	push	es
	push	di
	call	getRegions
	mov	si,[bp-4]
	mov	ax,es:[si].REG_NEXT._OFF
	mov	dx,es:[si].REG_NEXT._SEG
	pop	di
	pop	es
	call	emitJmp
	call	closeRegion
	jmp	short gr8a
;
; The region has reached the end of the program, so terminate it, and if it
; was the last open region, the code is complete (unless a FOR has no NEXT,
; etc).
;
grEnd:	push	ss
	pop	ds
	mov	al,OP_RETF		; terminate the code
	stosb
	call	closeRegion		; was that the last open region?
	jnz	gr8a			; no
	call	checkCtl		; any FOR without NEXT (etc)?
	jc	grErr			; yes
	mov	bx,ds:[PSP_HEAP]
	or	[bx].GEN_FLAGS,GEN_DONE
;
; Either way, the region is done, so if the placeholder that called us is
; still there, find the region that will replace it.
;
gr8a:	mov	es:[BLK_FREE],di
	call	chkPlace		; is the placeholder still there?
	je	gr8b			; yes
	jmp	gr9
gr8b:	jmp	gr1
ENDPROC	genRegion

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkPlace
;
; Checks whether a region's placeholder hasn't been replaced yet (ie, it's
; still a far CALL to genMore).
;
; Inputs:
;	[bp+2] -> placeholder (see genRegion)
;
; Outputs:
;	ZF set if the placeholder is still a far CALL to genMore
;
; Modifies:
;	SI
;
; Called by:
;	genRegion
;
DEFPROC	chkPlace
	lds	si,dword ptr [bp+2]	; DS:SI -> placeholder
	ASSUME	DS:NOTHING
	cmp	byte ptr [si],OP_CALLF	; still a call to genMore?
	jne	cp9			; no
	cmp	word ptr [si+1],offset genMore
cp9:	push	ss
	pop	ds
	ASSUME	DS:DATA
	ret
ENDPROC	chkPlace

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; closeRegion
;
; Frees a region (zeroing its REG_CAP segment) and decrements the count of open
; regions.
;
; Inputs:
;	[bp-4] = region (see genRegion)
;
; Outputs:
;	ZF set if no regions are open now
;
; Modifies:
;	None
;
; Called by:
;	genRegion
;
DEFPROC	closeRegion
	push	es
	push	si
	call	getRegions
	push	si
	mov	si,[bp-4]
	mov	es:[si].REG_CAP._SEG,0	; the region is free
	pop	si
	dec	byte ptr es:[si]	; and one less region is open
	pop	si
	pop	es
	ret
ENDPROC	closeRegion

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; endCode
;
; Returns the end of the generated code, in the last code block.
;
; Inputs:
;	None
;
; Outputs:
;	DX:AX -> end of the code (BLK_FREE of the last code block)
;
; Modifies:
;	AX, DX
;
; Called by:
;	genRegion
;
DEFPROC	endCode
	push	es
	push	si
	mov	si,ss:[PSP_HEAP]
	mov	ax,ss:[si].CBLKDEF.BDEF_NEXT
ec1:	mov	es,ax
	mov	ax,es:[BLK_NEXT]
	test	ax,ax			; is there another code block?
	jnz	ec1			; yes
	mov	dx,es
	mov	ax,es:[BLK_FREE]
	pop	si
	pop	es
	ret
ENDPROC	endCode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findText
;
; Finds the line of the program's text with a label #, and where a region
; that starts there must begin: at the line after the last line before it
; that isn't blank, since getNextLine skips blank lines (so a region must
; never stop at one).
;
; Inputs:
;	AX = label #
;
; Outputs:
;	If carry clear, DX = the line's position (counting every line, as
;	LINE_NUM does; see getNextLine), CX = the position where its region
;	begins, and BX:DI -> the line there (or the end of a text block)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS
;
; Called by:
;	genRegion
;
DEFPROC	findText
	ASSUME	DS:NOTHING
	push	bp
	xchg	dx,ax			; DX = label # to find
	sub	cx,cx			; CX = position of the line
	sub	bp,bp			; BP = position of the last nonblank
	mov	si,ss:[PSP_HEAP]
	mov	ax,ss:[si].TBLKDEF.BDEF_NEXT
	mov	bx,ax
	mov	di,size TBLK		; BX:DI -> the line after it
ft1:	test	ax,ax			; another text block?
	stc
	jz	ft9			; no
	mov	ds,ax
	mov	si,size TBLK		; DS:SI -> its first line
ft2:	cmp	si,ds:[BLK_FREE]	; end of this text block?
	jb	ft3			; no
	mov	ax,ds:[BLK_NEXT]
	jmp	ft1
ft3:	inc	cx
	cmp	[si],dx			; is it the label #?
	je	ft8			; yes
	mov	al,[si+2]
	mov	ah,0
	add	si,ax
	add	si,3			; DS:SI -> the next line
	test	ax,ax			; was the line blank?
	jz	ft2			; yes
	mov	bp,cx
	mov	bx,ds
	mov	di,si			; BX:DI -> the line after it
	jmp	ft2
ft8:	mov	dx,cx			; DX = position (and carry is clear)
	lea	cx,[bp+1]		; CX = position where its region begins
ft9:	pop	bp
	ret
	ASSUME	DS:DATA
ENDPROC	findText

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getRegions
;
; Returns the table of regions, which follows addLabel's maps in the first code
; block, starting with the number of open regions.
;
; Inputs:
;	None
;
; Outputs:
;	ES:SI -> table of regions (see genInit)
;
; Modifies:
;	SI, ES
;
; Called by:
;	closeRegion, genRegion, saveRegion
;
DEFPROC	getRegions
	mov	si,ss:[PSP_HEAP]
	mov	es,ss:[si].CBLKDEF.BDEF_NEXT
	mov	si,es:[BLK_SIZE]
	add	si,LBL_MAPLEN * 2	; (after addLabel's maps)
	ret
ENDPROC	getRegions
;
; getRegionsN also returns BX = the number of REGIONs in the table.
;
DEFPROC	getRegionsN
	call	getRegions
	mov	bl,es:[si+1]
	mov	bh,0
	ret
ENDPROC	getRegionsN

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; initRegions
;
; Reserves the table of regions at the end of a program's first code block,
; after addLabel's maps, with a region for every 128 bytes of the block
; (which, since the block is no larger than CBLKLEN, is REG_MAX at most), so
; that a short file's block still has room for its code.  A block with
; REG_MAX regions also gets findCache's slots, and a nonzero BLK_PAD.
;
; Inputs:
;	AX = BLK_SIZE less addLabel's maps
;	ES -> block (zeroed by allocBlock)
;
; Outputs:
;	AX = that, less the table
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	genInit
;
	ASSERT	<CBLKLEN SHR REG_BLKSHIFT>,LE,REG_MAX
DEFPROC	initRegions
	mov	dx,es:[BLK_SIZE]
	mov	cl,REG_BLKSHIFT
	shr	dx,cl			; DL = number of regions
	xchg	si,ax
	mov	al,REG_SIZE
	mul	dl			; AX = size of the regions
	sub	si,ax
	dec	si
	dec	si			; SI = BLK_SIZE, less the table
	cmp	dl,REG_MAX		; a full-size block?
	jb	ir1			; no
	sub	si,VC_SLOTS * 2		; yes, so reserve the cache
	mov	es:[BLK_PAD],dl		; and mark the block
ir1:	mov	es:[si+LBL_MAPLEN*2+1],dl; (see getRegionsN)
	xchg	ax,si
	ret
ENDPROC	initRegions

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findCache
;
; findVar jumps here, if this module is loaded, to search the program's var
; blocks (after PREDEF_VARS) faster than its own search does.  If the
; program's first code block is full-size, it also ends with a cache of the
; vars found in the first var block (see initRegions): VC_SLOTS words, each
; the offset of a var, with the type that was requested in its top bits, in a
; slot chosen by a hash of the type and name.
;
; Since vars never move (the generated code has pointers to them), and new
; vars go after the others, a var remains the first match for its name and
; type, unless removeVar overwrites it (so it no longer matches) or a DEF's
; parameters are in a temp var block (so the cache isn't used while GEN_DEF
; is set).  The vars are freed only when no program is running (see
; freeVarsRetry), or with the cache (see freeAllVars).
;
; Inputs:
;	BL = requested var type, BH = 1
;	CX = length of name
;	DS:SI -> variable name
;	Stack: findVar's saved BX, DI, and ES, and its return address
;
; Outputs:
;	As for findVar
;
; Modifies:
;	AX, DX, SI (and restores findVar's BX, DI, and ES)
;
; Called by:
;	findVar
;
DEFPROC	findCache
	mov	dl,[si]
	and	dl,0DFh			; DL = first character (a letter)
	mov	di,ds:[PSP_HEAP]
	test	[di].GEN_FLAGS,GEN_DEF	; is a DEF being generated?
	jnz	fc4			; yes
	test	bl,bl			; is it a COMMON record?
	jz	fc4			; yes
	mov	ax,[di].CBLKDEF.BDEF_NEXT
	test	ax,ax			; is a program running?
	jz	fc4			; no
	mov	es,ax
	cmp	es:[BLK_PAD],bh		; does its code block have a cache?
	jb	fc4			; no
	push	cx
	push	si
	mov	di,bx			; DI = hash (starting with the type)
	mov	ah,0
fc1:	lodsb
	and	al,0DFh			; (the same for either case)
	shl	di,1
	add	di,ax
	loop	fc1
	pop	si
	pop	cx
	shl	di,1
	and	di,(VC_SLOTS - 1) * 2
	add	di,es:[BLK_SIZE]
	push	es
	push	di			; ES:DI + VC_TABLE -> slot
	mov	ax,es:[di+VC_TABLE]
	xor	ah,bl			; was the same type requested?
	cmp	ah,10h			; (the offset of a var is below 1000h)
	jae	fc5			; no
	xchg	di,ax			; DI = offset of the var
	mov	ax,ds:[PSP_HEAP]
	xchg	ax,si
	mov	es,[si].VBLKDEF.BDEF_NEXT
	xchg	ax,si			; ES:DI -> var
	mov	al,es:[di]
	mov	ah,al
	and	al,VAR_NAMELEN
	cmp	al,cl			; do the name lengths match?
	jne	fc5			; no
	and	ah,VAR_TYPE		; AH = var type
	inc	di
	call	cmpName			; do the names match?
	jne	fc5			; no
	pop	si
	pop	si
	mov	si,di
	mov	dx,es			; DX:SI -> var data
	jmp	short fc8
;
; The var isn't in the cache (or there's no cache, in which case the slot is
; zero), so search the var blocks, and if it's found in the first one, put
; it in the slot.
;
fc4:	sub	ax,ax
	push	ax
	push	ax
fc5:	call	scanVars
	pop	di
	pop	es
	jc	fc9			; not found
	mov	bh,ah			; BH = var type
	mov	ax,es
	test	ax,ax			; is there a slot?
	jz	fc7			; no
	mov	ax,si
	sub	ax,cx
	dec	ax			; AX = offset of the var
	or	ah,bl			; with the type that was requested
	push	si
	mov	si,ds:[PSP_HEAP]
	cmp	dx,[si].VBLKDEF.BDEF_NEXT; is it in the first var block?
	pop	si
	jne	fc7			; no
	mov	es:[di+VC_TABLE],ax
fc7:	mov	ah,bh			; AH = var type
fc8:	clc
fc9:	pop	bx			; restore findVar's registers
	pop	di
	pop	es
	ret
ENDPROC	findCache

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scanVars
;
; Searches the program's var blocks, as findVar does, but faster: only a var
; whose name length and first character match needs a full comparison, and
; the rest are skipped without calling getVarLen.
;
; Inputs:
;	BL = requested var type
;	CX = length of name
;	DL = first character (upper-case)
;	DS:SI -> variable name
;
; Outputs:
;	If carry clear, AH = var type, DX:SI -> var data (or, for a local, DX
;	is zero and SI is its offset from BP; see sv7)
;
; Modifies:
;	AX, DX, SI, DI, ES
;
; Called by:
;	findCache
;
DEFPROC	scanVars
	mov	di,ds:[PSP_HEAP]
	mov	ax,[di].VBLKDEF.BDEF_NEXT
	jmp	short sv1a		; (zero if there are no vars yet)
sv0:	ret
sv1n:	mov	ax,es:[BLK_NEXT]	; is there another var block?
sv1a:	test	ax,ax
	stc
	jz	sv0			; no
	mov	es,ax
	ASSERT	STRUCT,es:[0],VBLK
;
; A search for a function (eg, genArrayRef's) skips any block whose functions'
; first characters (ORed together by addVar) don't have every bit of its first
; character (ignoring case).
;
	cmp	bl,VAR_FUNC		; searching for a function?
	jne	sv1b			; no
	mov	al,es:[BLK_PAD]
	not	al
	and	al,dl
	and	al,1Fh			; could this block hold it?
	jnz	sv1n			; no
sv1b:	mov	di,size VBLK		; ES:DI -> first var in the block
sv1:	mov	al,es:[di]
	inc	di
	cmp	al,VAR_DEAD		; dead byte?
	je	sv1			; yes
	jb	sv1n			; no, end of the variables
	mov	ah,al
	and	al,VAR_NAMELEN		; AL = length of name
	cmp	al,cl			; do the name lengths match?
	je	sv3			; yes
;
; Skip the var's name and data, as getVarLen would, using its type in AH
; (whose low bits may still hold the length of the name).
;
sv2:	cmp	ah,VAR_LONG
	jb	sv2c			; a parameter or COMMON record
	cmp	ah,VAR_DOUBLE
	jb	sv2e			; 4 bytes of data
	cmp	ah,VAR_FUNC
	jb	sv2d			; VAR_DOUBLE has 8 bytes
	cmp	ah,VAR_ARRAY
	jae	sv2e			; VAR_ARRAY has 4 bytes
	mov	ah,0			; VAR_FUNC has 2 bytes per parm,
	add	di,ax			; plus 6 (the return type, parm count,
	mov	al,es:[di+1]		; and 4-byte address)
	add	al,3
	shl	al,1
	jmp	short sv2f
sv2c:	cmp	ah,VAR_PARM
	jb	sv2f			; a COMMON record has no data
	inc	ax			; VAR_PARM has 2 bytes
	inc	ax
	jmp	short sv2f
sv2d:	add	al,4
sv2e:	add	al,4
sv2f:	mov	ah,0
	add	di,ax			; DI -> next var
	jmp	sv1
sv3:	cmp	dl,es:[di]		; does the first character match?
	jne	sv2			; no
	and	ah,VAR_TYPE		; AH = var type
	push	di
	call	cmpName			; do the names match?
	mov	dx,di			; DX -> var data, if so
	pop	di
	jne	sv6			; no
	cmp	ah,VAR_PARM		; parameter (which matches only by
	je	sv5			; its own type; see findVar)?
	cmp	ah,bl			; do the types match?
	je	sv8			; yes
	cmp	ah,VAR_FUNC		; function?
	je	sv8			; yes
	jmp	short sv6
sv5:	xchg	dx,si
	cmp	es:[si],bl		; does the parameter type match?
	xchg	dx,si
	je	sv7			; yes
sv6:	mov	dl,[si]
	and	dl,0DFh			; DL = first character again
	jmp	sv2			; and keep looking
;
; A local (see genLocal) is a VAR_PARM whose data is its type and a negative
; offset from BP, which we return as its type, with DX zero and SI the offset
; (see genPushVarPtr and genPushVarLong).  Since locals exist only if this
; module is loaded, findVar's own search never finds one.
;
sv7:	mov	di,dx
	cmp	byte ptr es:[di+1],0	; a local (negative offset)?
	jl	sv9			; yes
sv8:	mov	si,dx
	mov	dx,es			; DX:SI -> var data (carry clear)
	ret
sv9:	mov	dx,es:[di]		; DL = type, DH = offset
	mov	al,dh
	cbw
	xchg	si,ax			; SI = offset
	mov	ah,dl			; AH = type
	sub	dx,dx			; DX = zero (and carry clear)
	ret
ENDPROC	scanVars

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmpName
;
; Compares a variable name with a var's (upper-case) name.
;
; Inputs:
;	CX = length of name
;	DS:SI -> variable name
;	ES:DI -> var's name
;
; Outputs:
;	ZF set if they match, and ES:DI -> var data
;
; Modifies:
;	DI
;
; Called by:
;	findCache, scanVars
;
DEFPROC	cmpName
	push	ax
	push	cx
	push	si
cn1:	lodsb
	cmp	al,'a'			; (tokens are not upper-cased first)
	jb	cn2
	sub	al,20h
cn2:	scasb
	jne	cn9
	loop	cn1
cn9:	pop	si
	pop	cx
	pop	ax
	ret
ENDPROC	cmpName

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; saveRegion
;
; Saves the region's cap and the current line (LINE_PTR, LINE_LEN, and
; LINE_NUM), where its generation will resume.
;
; Inputs:
;	DX:AX -> cap
;	[bp-4] = region (see genRegion)
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	genRegion
;
DEFPROC	saveRegion
	push	es
	push	bx
	push	si
	call	getRegions
	mov	si,[bp-4]
	mov	es:[si].REG_CAP._OFF,ax
	mov	es:[si].REG_CAP._SEG,dx
	mov	bx,ss:[PSP_HEAP]
	mov	ax,ss:[bx].LINE_PTR._OFF
	mov	es:[si].REG_PTR._OFF,ax
	mov	ax,ss:[bx].LINE_PTR._SEG
	mov	es:[si].REG_PTR._SEG,ax
	mov	ax,ss:[bx].LINE_LEN
	mov	es:[si].REG_LEN,ax
	mov	ax,ss:[bx].LINE_NUM
	mov	es:[si].REG_NUM,ax
	pop	si
	pop	bx
	pop	es
	ret
ENDPROC	saveRegion

CODE	ENDS

	end
