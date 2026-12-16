;
; BASIC-DOS SMB Server Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Included by server.asm and srvcmd.asm.
;
CONN_MAX	equ	4	; connections
SHARE_MAX	equ	8	; shares
HDL_MAX		equ	20	; handles (see PSP_PFT)
FIND_MAX	equ	8	; unfinished searches (see FINDS)
PATH_LEN	equ	256	; size of a path buffer
PASS_MAX	equ	14	; longest password (as in LAN Manager)

;
; A message's session header: a type, and a 17-bit length (high byte first).
; Port 139 needs a session, which begins with a request, and port 445 has
; only messages (RFC 1001 and 1002).
;
NB_LEN		equ	4	; the header's length
NB_MESSAGE	equ	00h	; message
NB_REQUEST	equ	81h	; session request,
NB_ACCEPT	equ	82h	; a positive response to it,
NB_KEEPALIVE	equ	85h	; and a keepalive (which needs no response)

;
; An SMB message: a 32-byte header, a byte with the number of words that
; follow, the words, a word with the number of data bytes that follow, and
; the bytes.  MSG_MAX is the longest one that we accept or send, which
; TREECONNECT (or NEGOTIATE) tells the client, and leaves room for 4K of data;
; a LANMAN client may want less (see CN_MAX), but at least MSG_MIN.
;
; The words of an "AndX" command begin with another command and where its word
; count is (from the header's start), so that one message can have several.
;
SM_CMD		equ	4	; SMB header: command
SM_CLASS	equ	5	; error class (0 if none)
SM_CODE		equ	7	; error code
SM_FLAGS	equ	9	; flags
SM_TID		equ	24	; tree ID (from TREECONNECT)
SM_WC		equ	32	; word count
SM_WORDS	equ	33	; the first word
SMF_REPLY	equ	80h	; SM_FLAGS: a reply
MSG_MAX		equ	4096 + 64
MSG_MIN		equ	512
CMD_MAX		equ	96	; most bytes in a reply without data
ANDX_NONE	equ	0FFh	; AndX command: none
BUF_LEN		equ	NB_LEN + MSG_MAX + 4 ; (with nulls after a message)

ERRCL_DOS	equ	1	; SM_CLASS: a DOS error (with DOS's codes),
ERRCL_SRV	equ	2	; a server error,
ERRCL_HRD	equ	3	; and a critical error (19-31)
ERR_NOMORE	equ	18	; SMB's error for a search with no more files
ERR_EXISTS	equ	80	; and for a new file that already exists
ERRSRV_PASSWORD	equ	(ERRCL_SRV SHL 8) OR 2 ; wrong password
ERRSRV_TID	equ	(ERRCL_SRV SHL 8) OR 5 ; invalid tree ID
ERRSRV_SHARE	equ	(ERRCL_SRV SHL 8) OR 6 ; no such share
ERRSRV_DEVICE	equ	(ERRCL_SRV SHL 8) OR 7 ; not that type of share

;
; Each share (free if SHR_NAME is zero)
;
SHARE		struc
SHR_NAME	dw	?	; 00h: -> name (upper case; see cmdConnect)
SHR_PATH	dw	?	; 02h: -> path (without a trailing backslash)
SHR_PASS	dw	?	; 04h: -> password (upper case; 0 if none)
SHARE		ends

;
; Each connection: a client can use only the shares that it has connected to
; (with the right password)
;
CONN		struc
CN_HDL		dw	?	; 00h: handle (0 if it couldn't be opened)
CN_MAX		dw	?	; 02h: longest message that the client accepts
CN_SHARES	dw	?	; 04h: a bit for each share it can use
CN_CHAL		dw	4 dup (?) ; 06h: its challenge (see newChal)
CONN		ends

;
; FINDS has the searches that clients may continue: what FNEXT needs from the
; DTA, except for the DIRENT #, which is in the resume key of each entry that
; we return (so a search can continue after any of them).  A search's number
; and its entry's current FN_GEN are also in the key, which tells us if
; another search has replaced it, and it can be continued only in its share.
;
FIND_LEN	equ	FFB_DIRNUM
FIND		struc
FN_GEN		db	?	; 00h: generation
FN_ROOT		db	?	; 01h: nonzero in a share's root directory
FN_SHARE	dw	?	; 02h: -> SHARE
FN_FFB		db	FIND_LEN dup (?) ; 04h: start of the FFB
FIND		ends

;
; An entry in a SEARCH reply: the resume key, and then what's in the FFB from
; FFB_ATTR on (with nulls after the name)
;
SKEY		struc
SK_FIND		db	?	; 00h: search (in FINDS; -1 if it's finished)
SK_SPEC		db	11 dup (?) ; 01h: filespec
SK_DIRNUM	dw	?	; 0Ch: DIRENT #
SK_GEN		db	?	; 0Eh: FN_GEN
SK_NONE		dw	?	; 0Fh: (zero)
SK_CLIENT	dd	?	; 11h: the client's own
SKEY		ends
SENTRY_LEN	equ	size SKEY + size FFB - FFB_ATTR
