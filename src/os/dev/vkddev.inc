;
; BASIC-DOS Video and Keyboard (VKD) Device Driver Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The context and adapter definitions that the VKD driver's modules
; (vkddev.asm, vkdscr.asm, vkdkbd.asm, vkdvid.asm, vkdfont.asm, vkdwin.asm,
; vkdgfx.asm, vkdopen.asm, and vkdfocus.asm) share.
;

;
; Change this to 1 to include windows (see vkdwin.asm): GFXATTACH in GFX.DLL
; and IOCTL_SETKEYS with SETKEYS_WINDOW attach a context to a window on the
; screen of a graphical session manager, such as SM.EXE was.  They take about
; 1.4K more, and every character that we write and every request that we get
; takes a little longer, so while nothing but WINTESTS uses them, they're
; disabled, and those requests fail.
;
ENABLE_WINDOWS	equ	0

;
; A context of "80,25,1" requests a border, so logical cursor positions are
; 1,1 to 78,23.  Physical character and cursor positions will be adjusted by
; the offset address in CT_SCREEN.
;
CONTEXT		struc
CT_NEXT		dw	?	; 00h: segment of next context, 0 if end
CT_REFS		db	?	; 02h: # of references
CT_STATUS	db	?	; 03h: context status bits (CTSTAT_*)
CT_CONDIM	dw	?	; 04h: eg, context dimensions (0-based)
CT_CONPOS	dw	?	; 06h: eg, context position (X,Y) of top left
CT_CURPOS	dw	?	; 08h: eg, cursor X (lo) and Y (hi) position
CT_CURMIN	dw	?	; 0Ah: eg, cursor X (lo) and Y (hi) minimums
CT_CURMAX	dw	?	; 0Ch: eg, cursor X (lo) and Y (hi) maximums
CT_CURDIM	dw	?	; 0Eh: width and height (for cursor movement)
CT_EQUIP	dw	?	; 10h: BIOS equipment flags (snapshot)
CT_PORT		dw	?	; 12h: eg, 3D4h
CT_MODE		db	?	; 14h: active video mode (see MODE_*)
CT_SIG		db	?	; 15h: (holds SIG_CT in DEBUG builds)
CT_COLS		dw	?	; 16h: eg, 80 (50h; ie, column width of screen)
CT_PARENT	dw	?	; 18h: context that it took focus from
CT_SCREEN	dd	?	; 1Ah: eg, B800:00A2h with full-screen border
CT_COLOR	dw	?	; 1Eh: fill (LO) and border (HI) attributes
CT_CURTYPE	dw	?	; 20h: current cursor type (HI=top, LO=bottom)
CT_DEFTYPE	dw	?	; 22h: default cursor type (HI=top, LO=bottom)
;
; Context save region, used to save critical BIOS data area variables around
; BIOS operations.  TODO: Decide where/how to handle TBD variables.
;
CTS_MODE	db	?	; 24h: saves CRT_MODE before writing CT_MODE
CTS_PAGE	db	?	; 25h: saves ACTIVE_PAGE before writing TBD
CTS_COLS	dw	?	; 26h: saves CRT_COLS before writing CT_COLS
CT_SLOT		dw	?	; 28h: video memory selector ID (set_slot)
CTS_START	dw	?	; 2Ah: saves CRT_START before writing TBD
CTS_PORT	dw	?	; 2Ch: saves ADDR_6845 before writing CT_PORT
;
; The context's original mode and geometry, so that they can be restored when
; the mode is set back to the original mode (see update_mode).
;
CTO_MODE	db	?	; 2Eh: original video mode
CTO_STATUS	db	?	; 2Fh: original CTSTAT_BORDER
CTO_DIM		dw	?	; 30h: original columns (LO) and rows (HI)
CTO_POS		dw	?	; 32h: original position (X,Y) of top left
CT_PAGE		db	?	; 34h: video page (see get_start)
CTO_PAGE	db	?	; 35h: original video page
CT_SCRMIN	dw	?	; 36h: CT_CURMIN, with first scrolling row
CT_SCRMAX	dw	?	; 38h: CT_CURMAX, with last scrolling row
CT_VMODE	db	?	; 3Ah: virtual mode + 1, if any (see chk_vmode)
CT_ROWS		db	?	; 3Bh: rows for next mode set, if not 25
CT_BIOS		dw	?	; 3Ch: BIOS data selector (see kbd_update)
CT_SCAN		db	?	; 3Eh: pending scan code (see pull_kbd)
CT_NTRAPS	db	?	; 3Fh: # of keys in CT_TRAPS (see ddvkd_traps)
;
; The only console has no key traps (see ddvkd_init), so its context ends here.
;
CT_TRAPS	dw	TRAP_MAX dup (?) ; 40h: keys to trap (see trap_key)
CT_CRTC		dw	?	; 68h: last CRTC index (LO; see gfx_port)
;
; The rectangle of cells that changed since they were last drawn in a window
; (see mark_dirty and draw_window): empty when its right column is left of its
; left column.  The only console has none (see con_opt), and without windows,
; no context does, so they end here (MASM 4.00 can't have IF in a structure).
;
CT_DIRTY	dw	?	; 6Ah: top left column (LO) and row (HI)
CT_DIRTY2	dw	?	; 6Ch: bottom right column (LO) and row (HI)
CT_WIN		dw	?	; 6Eh: window # (LO, with any WINDOW_TEXT) and
				; session # (HI), if attached (see set_window;
				; not the only console, either)
CT_GBUF		dw	?	; 70h: buffer for its pixels, if it's in mode 4
				; or 5 for a window (see gfx_setmode; ditto)
CT_SCROLL	db	?	; 72h: # of lines that the context scrolled up
				; since then (see mark_scroll; ditto)
CT_DRAWN	dw	3 dup (?) ; 73h: the WD_WIN and WD_CURHI, WD_CUR, and
				; WD_DIM last drawn (see draw_window; ditto)
CONTEXT		ends
SIG_CT		equ	'C'

CTSTAT_BORDER	equ	01h	; context has border
CTSTAT_ADAPTER	equ	02h	; context is using alternate adapter
CTSTAT_SAME	equ	04h	; session's adapter requested (ddvkd_open only)
CTSTAT_ABORT	equ	08h	; ABORT condition detected
CTSTAT_INT10	equ	10h	; context writes characters using INT 10h
CTSTAT_RAWKEYS	equ	20h	; hotkeys are just keys (see IOCTL_SETKEYS)
CTSTAT_INPUT	equ	40h	; context is waiting for input
CTSTAT_PAUSED	equ	80h	; context is paused (triggered by CTRLS hotkey)

ADAPTER_MDA	equ	01h	; MDA (port 3B4h) is present
ADAPTER_CGA	equ	02h	; CGA (port 3D4h) is present
ADAPTER_EGA	equ	04h	; and it's an EGA or VGA (see chk_snow)

PAGE_LEN	equ	4000	; bytes of a page that contexts use (80*25*2)
MAX_PAGES	equ	255	; pages per adapter, including virtual pages
BIOS_PAGES	equ	8	; pages the BIOS knows (see get_bpage)
FONT_NAME	equ	16	; bytes for our font's name (see set_font)

;
; CRT Controller Registers
;
CRTC_CURTOP	equ	0Ah	; cursor top (mirrored at CURSOR_MODE.HB)
CRTC_STARTHI	equ	0Ch	; display start address (high)
CRTC_CURHI	equ	0Eh	; cursor start address (high)
