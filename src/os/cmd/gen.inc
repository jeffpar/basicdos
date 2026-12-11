;
; BASIC-DOS Code Generator Macros
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Included after cmd.inc by the gen*.asm files (see gencmd.asm).
;
;
; Code generation helper macros
;
; GENCALL generates a call the specified function.
;
GENCALL	macro	seg,off
	IFB	<off>			;; if there's no off parameter
	 IFDIF	<seg>,<cx>
	mov	cx,offset seg		;; then seg is really a function name
	 ENDIF
	call	genCallCS		;; inside the CS segment
	ELSE
	 IFDIF	<off>,<cx>
	mov	cx,off
	 ENDIF
	 IFDIF	<seg>,<dx>
	mov	dx,seg			;; otherwise DX:CX is the function addr
	 ENDIF
	call	genCallFar
	ENDIF
	endm
;
; GENPUSH generates code to push immediate 16-bit (via DX) or 32-bit
; values (via DX:CX).
;
; Modifies: AX, DX (and CX if GENPUSH dx,cx)
;
GENPUSH	macro	val1,val2
	IFDIF	<val1>,<dx>
	mov	dx,val1
	ENDIF
	IFNB	<val2>
	IFDIF	<val2>,<cx>
	mov	cx,val2
	ENDIF
	call	genPushImmLong
	ELSE
	call	genPushImm
	ENDIF
	endm
;
; GENPUSHB generates code to push an immediate byte value (via AL, AH,
; or a constant that will be loaded via AL).
;
GENPUSHB macro	val
	IFIDN	<val>,<al>
	call	genPushImmByteAL
	ELSE
	 IFIDN	<val>,<ah>
	call	genPushImmByteAH
	 ELSE
	mov	ax,OP_MOV_AL OR (val SHL 8)
	call	genPushImmByte
	 ENDIF
	ENDIF
	endm
;
; DEFFN_VARS defines genDefFn's local variables, for genDefFn and for
; genFnBlock, which runs in genDefFn's frame.
;
DEFFN_VARS macro
	LOCVAR	segVars,word
	LOCVAR	fnParms,byte
	LOCVAR	fnType,byte		;; (word ptr [fnType] = type, # parms)
	LOCVAR	fnBlock,byte
	LOCVAR	fnNameLen,word
	LOCVAR	fnNameOff,word
	LOCVAR	fnParmOff,word
	endm
;
; genInit reserves two maps of LBL_MAPLEN bytes at the end of a program's
; first code block for addLabel (see lblBit), and then, if genRegion is
; loaded, its table of regions (see genrgn.asm): a byte (the number of open
; regions) and a byte (the number of REGIONs, one for every 128 bytes of the
; block, up to REG_MAX, so that a short file's block still has room for its
; code), followed by the REGIONs (REG_SIZE bytes each), and in a block with
; REG_MAX regions, findCache's VC_SLOTS words.
;
LBL_MAPLEN	equ	32
REG_MAX		equ	32
REG_SIZE	equ	18
REG_BLKSHIFT	equ	7		; (one region per 128 bytes)
VC_SLOTS	equ	64		; (a power of two)
