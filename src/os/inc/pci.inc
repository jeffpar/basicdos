;
; BASIC-DOS PCI Configuration Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Included by the drivers of PCI adapters (e100.asm and rtl8139.asm).
;

;
; PCI configuration mechanism #1: a dword write of the address (enable bit
; 31, bus in bits 16-23, device in bits 11-15, function in bits 8-10, and
; register in bits 2-7) to PCI_ADDR selects a register, whose bytes are at
; PCI_DATA (which, unlike PCI_ADDR, can be read and written in words).
;
PCI_ADDR	equ	0CF8h
PCI_ENABLE	equ	8000h	; PCI_ADDR's high word: the enable bit
PCI_DATA	equ	0CFCh
PCI_VENDOR	equ	00h	; vendor ID (word)
PCI_DEVICE	equ	02h	; device ID (word)
PCI_CMD		equ	04h	; command (word)
PCI_BAR0	equ	10h	; first base address (dword)
PCI_BAR1	equ	14h	; second base address (dword)
PCICMD_IO	equ	01h	; decode I/O ports
PCICMD_MASTER	equ	04h	; bus master
PCI_BUSES	equ	16	; buses that we search
