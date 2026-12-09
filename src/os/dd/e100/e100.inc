;
; BASIC-DOS E100 Driver Definitions (Intel 82557 and PCI)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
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
PCI_BAR1	equ	14h	; second base address (dword)
PCICMD_IO	equ	01h	; decode I/O ports
PCICMD_MASTER	equ	04h	; bus master
PCI_BUSES	equ	16	; buses that we search
INTEL_VENDOR	equ	8086h

;
; The 82557's control/status registers (CSR), from the port in BAR 1.
;
CSR_STAT	equ	00h	; SCB status (CU and RU states)
CSR_CMD		equ	02h	; SCB command (CUC and RUC)
CSR_MASK	equ	03h	; SCB interrupt mask
CSR_PTR		equ	04h	; SCB general pointer (dword)
CSR_PORT	equ	08h	; PORT (dword, low word first)
CSR_EECTL	equ	0Eh	; EEPROM control

RUS_MASK	equ	3Ch	; CSR_STAT: RU state bits
RUS_READY	equ	10h	; RU ready
CUC_START	equ	10h	; CSR_CMD: CU start (at the pointer)
CUC_DUMPADDR	equ	40h	; load dump counters address
CUC_CUBASE	equ	60h	; load CU base
CUC_DUMPRESET	equ	70h	; dump and reset counters
RUC_START	equ	01h	; RU start (at the pointer)
RUC_RUBASE	equ	06h	; load RU base
MASK_M		equ	01h	; CSR_MASK: mask every interrupt

EE_SK		equ	01h	; CSR_EECTL: serial clock
EE_CS		equ	02h	; chip select
EE_DI		equ	04h	; data to the EEPROM
EE_DO		equ	08h	; data from the EEPROM
EE_ADDRMAX	equ	8	; most address bits (a 93C66)

;
; A command block (CB) or receive frame descriptor (RFD) starts with a status
; word, a command word, and a link (a physical address, since the CU and RU
; bases are zero); a CB's parameters follow, and an RFD has a dword that we
; don't use (all ones), its actual count, its size, and then its frame.
;
CB_STATUS	equ	0	; status word
CB_CMD		equ	2	; command word
CB_LINK		equ	4	; the next CB or RFD
CB_PARMS	equ	8	; (a TCB's TBD array, or an RFD's dword)
RFD_COUNT	equ	12	; RFD: bytes received (and EOF and F)
RFD_SIZE	equ	14	; RFD: bytes that fit
CB_DATA		equ	16	; a TCB's or RFD's frame

CB_C		equ	8000h	; status: complete
CB_OK		equ	2000h	; status: OK
CB_EL		equ	8000h	; command: end of the list
CB_IASETUP	equ	1	; command: individual address setup
CB_CONFIG	equ	2	; command: configure
CB_TX		equ	4	; command: transmit
TCB_EOF		equ	8000h	; TCB byte count: the whole frame
TCB_THRESH	equ	0E0h	; TCB: bytes (x8) in the FIFO before sending
DUMP_SIG	equ	64	; dump: the completion signature's offset
DUMP_DONE	equ	0A007h	; dump and reset's signature

;
; The DMA block (allocated at startup) holds the dump counters, a TCB (which
; first holds the configure and IA setup CBs), and a ring of RFDs.
;
DMA_DUMP	equ	0	; the 82557's 16 counters and signature
DMA_TCB		equ	80h	; the TCB
DMA_IA		equ	DMA_TCB + 32	; (the IA setup CB, at startup)
DMA_RFD		equ	DMA_TCB + CB_DATA + 1520
RFD_LEN		equ	CB_DATA + 1520	; bytes in each RFD
RFD_MAX		equ	8		; RFDs in the ring
DMA_LEN		equ	DMA_RFD + RFD_LEN * RFD_MAX
