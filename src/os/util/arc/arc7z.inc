;
; BASIC-DOS Archive Utility 7Z Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Included by arc7z.asm and un7z.asm, after arc.inc and an EXTBYTE for sumTab
; and work.
;

;
; A 7Z file starts with this header, which says where the real one is.
;
SZHDR		struc
SH_SIG		dw	3 dup (?) ; 00h: "7z",0BCh,0AFh,27h,1Ch
SH_VERSION	dw	?	; 06h: version
SH_HDRCRC	dd	?	; 08h: CRC of the rest of this header
SH_POS		dd	2 dup (?) ; 0Ch: position of the real one (after this)
SH_SIZE		dd	2 dup (?) ; 14h: its size
SH_CRC		dd	?	; 1Ch: its CRC
SZHDR		ends

;
; Most of the IDs in the real header
;
ID_END		equ	00h
ID_HEADER	equ	01h
ID_STREAMS	equ	04h
ID_FILES	equ	05h
ID_PACKS	equ	06h
ID_FOLDERS	equ	07h
ID_FILESIZES	equ	08h	; (the files in each folder)
ID_SIZES	equ	09h
ID_CRCS		equ	0Ah
ID_FOLDER	equ	0Bh
ID_OUTSIZES	equ	0Ch
ID_COUNTS	equ	0Dh
ID_NODATA	equ	0Eh
ID_EMPTY	equ	0Fh
ID_NAMES	equ	11h
ID_MTIMES	equ	14h
ID_PACKED	equ	17h	; the header itself is compressed

;
; What we know about a "folder", which is the data of one or more files (all
; of them, by default), compressed as if they were a single file.
;
FOLD		struc
FR_POS		dd	?	; 00h: position of the compressed data
FR_CSIZE	dd	?	; 04h: and its size
FR_SIZE		dd	?	; 08h: size of the files
FR_CRC		dd	?	; 0Ch: and their CRC, if FRF_CRC is set
FR_DICT		dd	?	; 10h: size of the dictionary
FR_COUNT	dw	?	; 14h: number of files
FR_METHOD	db	?	; 16h: method (SZM_*)
FR_PROP		db	?	; 17h: LZMA's properties (see setProps)
FR_FLAGS	db	?	; 18h: see FRF_*
FR_PACKS	db	?	; 19h: number of pieces of compressed data
FR_OUTS		db	?	; 1Ah: number of coders with a size,
FR_MAIN		db	?	; 1Bh: and which of them is the last one
FOLD		ends

SZM_NONE	equ	0	; one that we can't decompress
SZM_STORE	equ	1
SZM_LZMA	equ	2
SZM_LZMA2	equ	3

FRF_CRYPT	equ	ENTF_CRYPT
FRF_CRC		equ	02h
FRF_BCJ		equ	04h	; x86 code (see unBCJ)
FRF_BAD		equ	08h	; a coder that we don't have

;
; Our record for a file: everything in ENTRY (see arcdir.asm), except that
; entPos is where the file starts in its folder, and then these.
;
SZREC		struc
		db    22 dup (?)
SR_NAME		dw	?	; 16h: -> name in the header
SR_FOLD		dw	?	; 18h: -> folder
SZREC		ends

;
; A list of bits in the header, one for each of something, and for the ones
; whose bit is set, a list of values.  If BC_MASK is zero, there's no list of
; bits, and they're all the same as BC_PTR (0 or 1).
;
BITS		struc
BC_PTR		dw	?	; 00h: -> next bit's byte
BC_MASK		dw	?	; 02h: next bit (in the low byte)
BC_VAL		dw	?	; 04h: -> next value
BITS		ends

;
; LZMA's probabilities, in the work area: each is a word, and it's 32 times
; the usual 11-bit value (see rcBit).  These are offsets in words.
;
P_MATCH		equ	0		; 16 for each state
P_REP		equ	P_MATCH + 12 * 16 ; one for each state
P_REP0		equ	P_REP + 12
P_REP1		equ	P_REP0 + 12
P_REP2		equ	P_REP1 + 12
P_LONG		equ	P_REP2 + 12	; 16 for each state
P_SLOT		equ	P_LONG + 12 * 16 ; 4 trees of 64
P_DIST		equ	P_SLOT + 4 * 64	; middle distances (from 1)
P_ALIGN		equ	P_DIST + 114	; a tree of 16
P_LEN		equ	P_ALIGN + 16	; see rcLen
P_REPLEN	equ	P_LEN + 2 + 16 * 8 * 2 + 256
P_LIT		equ	P_REPLEN + 2 + 16 * 8 * 2 + 256
P_LITLEN	equ	300h		; for each literal state
P_MAX		equ	P_LIT + P_LITLEN * 16

probs		equ	word ptr work
;
; After those are what szMore has decompressed (SZ_BLOCK bytes at a time, after
; up to 4 that unBCJ left), and then at the end, decode's output buffer.
;
SZ_BLOCK	equ	1000h
SZ_OUT		equ	1000h
szBuf		equ	byte ptr work + P_MAX * 2

;
; Our variables are all in sumTab, since only an ARC file needs that.  First is
; the window: the segment of each 64K block of it.
;
WIN_SEGS	equ	256
winSegs		equ	word ptr sumTab
szVars		equ	sumTab + WIN_SEGS * 2

foldBuf		equ	byte ptr szVars		; the current folder
fldPosL		equ	word ptr szVars + 0	; (and everything in it)
fldPosH		equ	word ptr szVars + 2
fldCSizeL	equ	word ptr szVars + 4
fldCSizeH	equ	word ptr szVars + 6
fldSizeL	equ	word ptr szVars + 8
fldSizeH	equ	word ptr szVars + 10
fldCRCL		equ	word ptr szVars + 12
fldCRCH		equ	word ptr szVars + 14
fldDictL	equ	word ptr szVars + 16
fldDictH	equ	word ptr szVars + 18
fldCount	equ	word ptr szVars + 20
fldMethod	equ	byte ptr szVars + 22
fldProp		equ	byte ptr szVars + 23
fldFlags	equ	byte ptr szVars + 24
fldPacks	equ	byte ptr szVars + 25
fldOuts		equ	byte ptr szVars + 26
fldMain		equ	byte ptr szVars + 27

;
; un7z.asm's variables.  startFold clears the ones from SZ_CLEAR to SZ_KEEP.
;
curFold		equ	word ptr szVars + 28	; -> foldBuf's record, or -1
winCount	equ	word ptr szVars + 30	; number of blocks in winSegs
entFold		equ	word ptr szVars + 32	; current entry's folder
entOffL		equ	word ptr szVars + 34	; and position in it
entOffH		equ	word ptr szVars + 36
wantPosL	equ	word ptr szVars + 38	; next byte that decode needs
wantPosH	equ	word ptr szVars + 40
wantLeftL	equ	word ptr szVars + 42	; and how many bytes it needs
wantLeftH	equ	word ptr szVars + 44
fldLeftL	equ	word ptr szVars + 46	; bytes not decompressed yet
fldLeftH	equ	word ptr szVars + 48
packLeftL	equ	word ptr szVars + 50	; input not read yet
packLeftH	equ	word ptr szVars + 52
inSave		equ	word ptr szVars + 54	; -> next input byte
winWrap		equ	word ptr szVars + 56	; blocks, if they're reused
SZ_CLEAR	equ	58
szPosL		equ	word ptr szVars + 58	; position of rdyPtr's byte
szPosH		equ	word ptr szVars + 60
rdyPtr		equ	word ptr szVars + 62	; -> next decompressed byte
rdyCount	equ	word ptr szVars + 64	; and how many there are
tailCount	equ	word ptr szVars + 66	; and what unBCJ left
bcjPosL		equ	word ptr szVars + 68	; position of szBuf
bcjPosH		equ	word ptr szVars + 70
winPtr		equ	dword ptr szVars + 72	; -> next byte in the window
winOff		equ	word ptr szVars + 72
winSeg		equ	word ptr szVars + 74
winBlock	equ	word ptr szVars + 76	; the block that it's in
chunkL		equ	word ptr szVars + 78	; bytes left in an LZMA2 chunk
chunkH		equ	word ptr szVars + 80
matchLeft	equ	word ptr szVars + 82	; bytes left in a match
lzState		equ	word ptr szVars + 84	; 0-6 after a literal, or 7-11
oldReps		equ	word ptr szVars + 86	; the last 4 distances, less 1
rep0L		equ	word ptr szVars + 86
rep0H		equ	word ptr szVars + 88
winFull		equ	byte ptr szVars + 102	; nonzero if all of it is valid
isRaw		equ	byte ptr szVars + 103	; nonzero in a stored chunk
bcjMask		equ	byte ptr szVars + 104	; see unBCJ
prevByte	equ	byte ptr szVars + 105	; last byte in the window
posStart	equ	byte ptr szVars + 106	; low byte of LZMA2's start
SZ_KEEP		equ	108
rngL		equ	word ptr szVars + 108	; range,
rngM		equ	word ptr szVars + 109	; (its middle bytes)
rngH		equ	word ptr szVars + 110
rngTop		equ	byte ptr szVars + 111
codeL		equ	word ptr szVars + 112	; and code (see rcBit)
codeH		equ	word ptr szVars + 114
runEnd		equ	word ptr szVars + 116	; where lzRun stops
posState	equ	word ptr szVars + 118	; position's low bits * 2
treeBase	equ	word ptr szVars + 120	; see rcTree
treeLimit	equ	word ptr szVars + 122
numLC		equ	byte ptr szVars + 124	; see setProps
maskLP		equ	byte ptr szVars + 125
maskPB		equ	byte ptr szVars + 126
curPos		equ	byte ptr szVars + 127	; low byte of the position
matchByte	equ	byte ptr szVars + 128

;
; And arc7z.asm's
;
hdrSeg		equ	word ptr szVars + 130	; the header
hdrLen		equ	word ptr szVars + 132
fldSeg		equ	word ptr szVars + 134	; every FOLD
fldEnd		equ	word ptr szVars + 136
recSeg		equ	word ptr szVars + 138	; and every SZREC
recEnd		equ	word ptr szVars + 140
packPosL	equ	word ptr szVars + 142	; position of a folder's data
packPosH	equ	word ptr szVars + 144
packPtr		equ	word ptr szVars + 146	; -> the size of it
packCount	equ	word ptr szVars + 148
sizePtr		equ	word ptr szVars + 150	; -> size of the next file
namePtr		equ	word ptr szVars + 152	; and its name
nameNext	equ	word ptr szVars + 154
crcBits		equ	word ptr szVars + 156	; 4 BITS
noDataBits	equ	word ptr szVars + 162
emptyBits	equ	word ptr szVars + 168
timeBits	equ	word ptr szVars + 174
numBuf		equ	word ptr szVars + 180	; see getNum and getTime
filesLeft	equ	word ptr szVars + 190	; in the current folder
sizeLeftL	equ	word ptr szVars + 192	; and their total size
sizeLeftH	equ	word ptr szVars + 194
fldNext		equ	word ptr szVars + 196	; -> next folder
ins		equ	byte ptr szVars + 198	; see getFold
outs		equ	byte ptr szVars + 199
probCount	equ	word ptr szVars + 200	; see setProps
SZ_VARS		equ	202
