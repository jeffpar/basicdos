;
; BASIC-DOS Event Trapping Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Included after cmd.inc by event.asm and evhelp.asm.
;
EV_MAX		equ	TRAP_MAX + 1	; KEY(1) through KEY(20), then TIMER
EV_TIMER	equ	TRAP_MAX	; TIMER's index
EV_USER		equ	14		; index of KEY(15), the first user key
EV_POLL		equ	16		; checks between polls (see evCheck)

EVT		struc
EVT_COUNT	db	?		; lines until the next poll
EVT_NKEYS	db	?		; # of keys that are ON (see evKeys)
EVT_STATE	db	EV_MAX dup (?)	; each trap's EVS_* bits
EVT_ADDR	dd	EV_MAX dup (?)	; each trap's handler (a JMP), if any
EVT_KEYS	dw	TRAP_MAX dup (?); the keys to trap (see IOCTL_TRAPKEYS)
EVT_USER	dw	6 dup (?)	; KEY 15-20's keys (see evUser)
EVT_SECS	dd	?		; TIMER's interval, in seconds
EVT_LEFT	dd	?		; seconds left until TIMER's next event
EVT_LAST	dd	?		; when TIMER was checked (see evNow)
EVT		ends

EVS_ON		equ	01h		; ON (or STOP)
EVS_STOP	equ	02h		; STOP
EVS_PEND	equ	04h		; an event is pending
EVS_RUN		equ	08h		; the handler is running

EVA_OFF		equ	0		; evSet's actions
EVA_ON		equ	1
EVA_STOP	equ	2
EVA_SET		equ	3		; set the handler (ON ... GOSUB line)
EVA_CLR		equ	4		; remove the handler (ON ... GOSUB 0)
EVA_TIMER	equ	100h		; (the action is for TIMER, not KEY(n))
