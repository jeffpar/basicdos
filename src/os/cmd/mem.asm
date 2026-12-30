;
; BASIC-DOS MEM and VER Commands
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; This is the first module of the core's tail (see tail.asm), so it begins
; with CORE_TAIL.  The prompt (printPrompt) is here, too, since a running
; program doesn't need it.
;
	DOSFUNC equ 1
	include	cmd.inc

CODE    SEGMENT

	EXTNEAR	<strFre,transParas,genUpper,memDetail,getCurDir,showPrompt>
	EXTNEAR	<endLine>
	EXTWORD	<CORE_END>
	EXTSTR	<VER_FINAL,VER_DEBUG,VER_BDOS32>

        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE

	DEFLBL	CORE_TAIL,byte

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdMem
;
; Prints memory usage: the total memory (all of it, including any extended
; memory; see SYSINFO) and the available memory (which includes COMMAND's
; transient portion, if it can be discarded; see transParas), and the memory
; that's free for BASIC programs (what FRE(0) returns).  Then it prints
; a line for anything that's unavailable: floating-point, if the FPU driver
; isn't loaded (see PSP_FPUTBL), and the functions outside COMMAND's core, if
; only the core was loaded (see CORE_END and genUpper).  /D lists, after the
; total, the memory that each driver, DOS, the buffers, and the files use,
; and their sum (see memDetail, which isn't in the core, and continues at
; memFree).
;
; Inputs:
;	BX -> CMDHEAP (not used)
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	KEYWORD_TOKENS (MEM), memDetail (memFree)
;
DEFPROC	cmdMem
	sub	sp,size SYSINFO
	mov	di,sp			; ES:DI -> SYSINFO (on the stack)
	mov	cl,-1
	DOSUTIL	QRYSCB			; get the system's SYSINFO
	ASSERT	SI_MEMSIZE,EQ,0
	pop	ax			; AX = total Kb
	add	sp,size SYSINFO - 2
	mov	dx,1024
	mul	dx			; DX:AX = total memory (in bytes)
	PRINTF	<"%10,ld bytes total",13,10>,ax,dx
	TESTSW	<'D'>			; /D?
	jz	memFree			; no
	mov	dx,offset memDetail
	jmp	genUpper		; (which reports it if it isn't loaded)
	DEFLBL	memFree,near
	sub	ax,ax
	push	ax
	push	ax			; room for FRE(0)'s result
	push	ax
	push	ax
	push	cs
	call	near ptr strFre		; (the result is PRINTF's last arg)
	call	transParas		; AX = paras of COMMAND's transient
	mov	cx,16
	mul	cx			; DX:AX = its size in bytes
	mov	si,sp
	add	ax,[si]			; (DS = SS)
	adc	dx,[si+2]		; DX:AX = free memory for EXEC
	push	dx
	push	ax
	PRINTF	<"%10,ld bytes available",13,10,"%10,ld bytes free",13,10>
	add	sp,8			; (discard them both)
	cmp	word ptr ds:[PSP_FPUTBL]._SEG,0; is the FPU driver loaded?
	jne	mem3			; yes
	PRINTF	<"Floating-point disabled",13,10>
mem3:	mov	ax,ds:[PSP_CODESIZE]	; was only COMMAND's core loaded?
	cmp	ax,offset DGROUP:CORE_END
	ja	mem4			; no
	PRINTF	<"Features limited (see HELP CORE)",13,10>
mem4:	clc
	ret
ENDPROC	cmdMem

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdVer
;
; Prints the BASIC-DOS version, and if the kernel is BDOS32 (which an 80386
; or later loads, if it's on the disk), its name, since only it has FAT32
; volumes and long filenames.
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	KEYWORD_TOKENS (VER)
;
DEFPROC	cmdVer
	mov	ah,DOS_MSC_GETVER
	int	21h			; AL = BASIC-DOS major version
	mov	dl,ah			; DL = BASIC-DOS minor version
;
; The revision letter (CH), if any, is pushed as a string; if there's no
; letter, the string is empty.
;
	mov	bl,ch
	mov	bh,0
	push	bx
	mov	bx,sp			; DS:BX -> revision string (DS = SS)
	test	cl,1			; CL bit 0 set if BASIC-DOS DEBUG ver
	mov	si,offset VER_FINAL
	mov	di,si
	jz	ver1
	mov	si,offset VER_DEBUG
ver1:	test	cl,2			; CL bit 1 set if BDOS32
	jz	ver2
	mov	di,offset VER_BDOS32
ver2:	PRINTF	<13,10,"BASIC-DOS %bd.%02bd%s%ls%ls",13,10,13,10>,ax,dx,bx,si,cs,di,cs
	pop	bx
	ret
ENDPROC	cmdVer

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; printPrompt
;
; Displays the prompt for the next command: the default prompt, or the one
; that PROMPT$ describes (see showPrompt).  If the last command left the cursor
; in the middle of a line (eg, PRINT "X";, or TYPE of a file that doesn't end
; with CR/LF), the prompt starts on the next line.
;
; Inputs:
;	BX -> CMDHEAP
;
; Outputs:
;	ES = SS
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	batNext, main
;
DEFPROC	printPrompt
	push	bx
	call	endLine			; start a new line, if needed
	pop	bx
	push	ds
	lea	di,[bx].LINEBUF
	call	getCurDir		; SS:SI -> current drive and directory
;
; The prompt is bracketed by '<' and '>' in real mode, '[' and ']' in
; protected mode, or '(' and ')' in V86 mode (see PSP_MODE).
;
	mov	al,ds:[PSP_MODE]
	cbw
	add	ax,ax
	xchg	di,ax
	mov	ax,word ptr cs:MODE_CHARS[di]	; AL = right, AH = left
;
; If PROMPT$ has a format (and showPrompt is loaded; see genUpper), it does
; the rest; otherwise, we display the default prompt, which is the same as
; PROMPT$ = "%l%d%s%g" (eg, "<A:\>").
;
	mov	dx,offset showPrompt
	cmp	[bx].PROMPT_BUF,0	; does PROMPT$ have a format?
	je	pp3			; no
	cmp	dx,ds:[PSP_CODESIZE]	; is showPrompt loaded?
	jae	pp3			; no
	call	dx
	pop	ds
	ret
pp3:	inc	si			; SS:SI -> characters
	mov	dl,ah
	PRINTF	<"%c%s%c">,dx,si,ax
	pop	ds
	ret
ENDPROC	printPrompt

MODE_CHARS	db	"><][)("	; for PSPMODE_REAL, PROT, and V86

CODE	ENDS

	end
