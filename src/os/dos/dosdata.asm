;
; BASIC-DOS Resident Data Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	include	macros.inc
	include	devapi.inc
	include	dos.inc

	EXTNEAR	<sysinit>

DOS	segment word public 'CODE'
;
; This must be the first object module; sysinit will overwrite the fake
; INT 20h with buf_head and the JMP SYSINIT with clk_ptr.
;
	DEFLBL	buf_head,word		; 00h: head of buffer chain
	int	20h			; fake DOS terminate call @CS:0000h

	DEFLBL	clk_ptr,dword		; 02h: pointer to CLOCK DDH
	jmp	sysinit			; boot.asm assumes our entry @CS:0002h
	nop
;
; INT 21h function 52h (msc_getvars) returns ES:BX -> mcb_head + 2 (mem_size).
; mcb_head is always zero, since there's no MCB chain for programs to walk
; (CPU manages memory; see cpu.inc).
;
	DEFWORD	mcb_head,0		; 06h: 1st memory paragraph (none)
	DEFWORD	mem_size,0		; 08h: total memory (in Kb)
	DEFTBL	<bpb_table,sfb_table,scb_table,cdir_table>
	DEFPTR	dev_head		; 1Ah: head of device driver list
	DEFWORD	cfg_counts,0,3		; # BUFFERS, FILES, SESSIONS (sysinit)
	DEFWORD	mcb_limit,0		; MEMORY_SIZE, in paragraphs
	DEFWORD	scb_active,0		; offset of active SCB (zero if none)
;
; scb_locked and int_level are required to be addressable as a single word,
; and they must follow scb_active, which is where a debugger finds them (see
; msc_getvars, and SCB_LOCKOFF in dos.inc).
;
	DEFBYTE	scb_locked,-1		; -1 if unlocked, >= 0 if locked
	DEFBYTE	int_level,-1		; device driver interrupt level
	ASSERT	<offset scb_locked - offset scb_active>,EQ,SCB_LOCKOFF
	DEFWORD	load_reserve,0		; sessions to load next (see load_program)
	DEFWORD	key_boot,0		; records key pressed at boot, if any
	DEFWORD	dos_len,0		; length of our block, with its tables
	EXTNEAR	scb_return
	DEFWORD	scb_stoked,<offset scb_return>
;
; Hard error state (see dev_error): the top of the hard error stack (which
; sysinit moves in protected mode; see ERR_STACK_TOP), and a non-zero count
; while a hard error is being handled.
;
	DEFPTR	err_stack,ERR_STACK_TOP,0
	DEFWORD	dos_data,0		; our data segment (see sysinit)
	DEFBYTE	err_active,0
	DEFWORD	call5_gate,0		; CALL 5 call gate (see set_call5)
	DEFWORD	fpu_seg,0		; sessions' FPU states (see init_fpu)
	DEFBYTE	prog_user,0		; MEMF_USER for ring 3 (see set_fault)
	DEFBYTE	load_user,0		; nonzero while loading (mem_alloc)
	DEFWORD	r3_code,0		; ring 3 code alias (see r3_stub)
	DEFWORD	r3_vsel,0		; ring 3 vector stubs (see RVEC)
	DEFWORD	r3_cbsp,0		; ring 3 ERROR handler (see r3_error)
	DEFPTR	r3_cbsp0
	DEFBYTE	r3_cblock,0		; scb_locked for r3_cbabort to restore
	DEFWORD	r3_ksel,0		; kernel's selector (see dos_fault)
	DEFWORD	r3_stseg,0		; sessions' ring 0 stacks (see r3_top)
	DEFWORD	r3_sfbtab,0		; and which sessions have each SFB
	EXTNEAR	sprintf
	DEFWORD	sprintf_hook,<offset sprintf>	; (see r3_sprintf)
	EXTNEAR	sfb_nohook
	DEFWORD	sfb_hook,<offset sfb_nohook>	; (see r3_sfbfree)
	DEFWORD	end_hook,<offset sfb_nohook>	; (see ne_end)

	DEFBYTE	bpb_total,0		; total number of BPBs
;
; The path that dsk_getcwd built last, so that it needn't be rebuilt until
; something changes: cwd_cln is the path's directory (1st cluster, or 0 if
; there is no path), and cwd_key is its drive # (low byte) and path char.
;
	DEFWORD	cwd_cln,0,CLN_SIZE/2
	DEFWORD	cwd_key,0
	DEFBYTE	cwd_path,0,64
	IFDEF	DOS32
;
; Where dir_lba's last walk through a subdirectory's clusters ended, so that
; the next one can continue from there: walk_bpb is the BPB (or 0 if there was
; no walk), walk_dir is the directory (1st cluster), and walk_cur is the cluster
; at index walk_idx.
;
	DEFWORD	walk_bpb,0
	DEFWORD	walk_idx,0
	DEFWORD	walk_dir,0,CLN_SIZE/2
	DEFWORD	walk_cur,0,CLN_SIZE/2
	ENDIF
	DEFBYTE	sfh_debug,-1		; system file handle for DEBUG device
;
; def_drive, def_swchar, and def_pathchar must match the order of
; SCB_CURDRV, SCB_SWCHAR, and SCB_PATHCHAR (see init_scb).
;
	DEFBYTE	def_drive,0
	DEFBYTE	def_swchar,'/'
	DEFBYTE	def_pathchar,'\'
;
; Vectors 00h, 01h, 03h, 04h, 08h, 09h, 12h, 1Bh, 1Ch, 21h, and 2Fh, each with
; its value at the end of sysinit, so that psp_restvec can restore any that
; a terminated program left hooked (eg, MSDOS.COM's INT 12h, 21h, and 2Fh,
; however it ends); a -1 ends the list.  utl_hotkey also compares vector 1Bh
; with its saved value (ivt_brk), to tell whether a program has hooked it.
;
	DEFLBL	ivt_save,word
	db	00h
	dd	0
	db	01h
	dd	0
	db	03h
	dd	0
	db	04h
	dd	0
	db	08h
	dd	0
	db	09h
	dd	0
	db	12h
	dd	0
	db	1Bh
	DEFLBL	ivt_brk,dword
	dd	0
	db	1Ch
	dd	0
	db	21h
	dd	0
	db	2Fh
	dd	0
	db	-1
;
; Constants
;
	DEFSTR	FILENAME_CHARS,"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!#$%&'()-@^_`{}~"
	DEFSTR	FILENAME_SEPS,<":;.,=+/[]\<>|",CHR_DQUOTE,CHR_SPACE,CHR_TAB>
	DEFSTR	STR_CTRLC,<"^C",CHR_RETURN,CHR_LINEFEED>
	DEFSTR	STR_ESC,<"\",13,10>
	DEFBYTE	JAN,<"January",0>
	DEFBYTE	FEB,<"February",0>
	DEFBYTE	MAR,<"March",0>
	DEFBYTE	APR,<"April",0>
	DEFBYTE	MAY,<"May",0>
	DEFBYTE	JUN,<"June",0>
	DEFBYTE	JUL,<"July",0>
	DEFBYTE	AUG,<"August",0>
	DEFBYTE	SEP,<"September",0>
	DEFBYTE	OCT,<"October",0>
	DEFBYTE	NOV,<"November",0>
	DEFBYTE	DEC_,<"December",0>
	DEFWORD	MONTHS,<JAN,FEB,MAR,APR,MAY,JUN,JUL,AUG,SEP,OCT,NOV,DEC_>
	DEFBYTE	SUN,<"Sunday",0>
	DEFBYTE	MON,<"Monday",0>
	DEFBYTE	TUE,<"Tuesday",0>
	DEFBYTE	WED,<"Wednesday",0>
	DEFBYTE	THU,<"Thursday",0>
	DEFBYTE	FRI,<"Friday",0>
	DEFBYTE	SAT,<"Saturday",0>
	DEFWORD	DAYS,<SUN,MON,TUE,WED,THU,FRI,SAT>
	DEFBYTE	MONTH_DAYS,<31,28,31,30,31,30,31,31,30,31,30,31>

	EXTNEAR	<psp_term>
	EXTNEAR	<tty_echo,tty_write,aux_read,aux_write,prn_write,tty_io>
	EXTNEAR	<tty_in,tty_read,tty_print,tty_input,tty_status,tty_flush>
	EXTNEAR	<dsk_flush,dsk_getdrv,dsk_setdrv,dsk_setdta,dsk_getdta>
	EXTNEAR	<dsk_getinfo,dsk_ffirst,dsk_fnext,fsd_delete,fsd_rename>
	EXTNEAR	<dsk_chdir,dsk_getcwd,fsd_mkdir,fsd_rmdir,fsd_attr>
	EXTNEAR	<fcb_open,fcb_close,fcb_sread,fcb_rread,fcb_setrel>
	EXTNEAR	<fcb_rbread,fcb_parse,fcb_create,fcb_swrite,fcb_rwrite>
	EXTNEAR	<fcb_rbwrite,fcb_size,fcb_ffirst,fcb_fnext>
	EXTNEAR	<fcb_delete,fcb_rename>
	EXTNEAR	<msc_getdate,msc_setdate,msc_gettime,msc_settime>
	EXTNEAR	<msc_setvec,msc_getver,msc_setctrlc,msc_getvec,msc_getswc>
	EXTNEAR	<msc_getvars,psp_exec,psp_return,psp_retcode>
	EXTNEAR	<psp_copy,psp_set,psp_get,psp_create>
	EXTNEAR	<hdl_create,hdl_open,hdl_close,hdl_read,hdl_write,hdl_seek>
	EXTNEAR	<hdl_ioctl,hdl_dup,hdl_time>
	EXTNEAR	<mem_alloc,mem_free,mem_realloc>
	EXTNEAR	<utl_strlen,utl_strstr,utl_strupr>
	EXTNEAR	<utl_atoi16,utl_atoi32,utl_atoi32d>
	EXTNEAR	<utl_itoa,utl_printf,utl_dprintf,utl_sprintf,utl_hprintf>
	EXTNEAR	<utl_tokify,utl_tokid,utl_parsesw>
	EXTNEAR	<utl_getdev,utl_getcsn,utl_load,utl_start,utl_stop,utl_end>
	EXTNEAR	<utl_waitend,utl_yield,utl_sleep,utl_wait,utl_endwait>
	EXTNEAR	<utl_sound>
	EXTNEAR	<utl_hotkey,utl_lock,utl_unlock,utl_qrymem,utl_term>
	EXTNEAR	<utl_getdate,utl_gettime,utl_incdate,utl_editln,utl_restart>
	EXTNEAR	<utl_tprintf>
	EXTNEAR	<utl_qryscb,utl_segself>
	EXTNEAR	<func_none>

	DEFLBL	FUNCTBL,word
	dw	psp_term,    tty_echo,    tty_write,   aux_read		;00-03
	dw	aux_write,   prn_write,   tty_io,      tty_in		;04-07
	dw	tty_read,    tty_print,   tty_input,   tty_status	;08-0B
	dw	tty_flush,   dsk_flush,   dsk_setdrv,  fcb_open		;0C-0F
	dw	fcb_close,   fcb_ffirst,  fcb_fnext,   fcb_delete	;10-13
	dw	fcb_sread,   fcb_swrite,  fcb_create,  fcb_rename	;14-17
	dw	func_none,   dsk_getdrv,  dsk_setdta,  func_none	;18-1B
	dw	func_none,   func_none,   func_none,   func_none	;1C-1F
	dw	func_none,   fcb_rread,   fcb_rwrite,  fcb_size	;20-23
	dw	fcb_setrel,  msc_setvec,  psp_copy,    fcb_rbread	;24-27
	dw	fcb_rbwrite, fcb_parse,   msc_getdate, msc_setdate	;28-2B
	dw	msc_gettime, msc_settime, func_none,   dsk_getdta	;2C-2F
	dw	msc_getver,  func_none,   func_none,   msc_setctrlc	;30-33
	dw	func_none,   msc_getvec,  dsk_getinfo, msc_getswc	;34-37
	dw	func_none,   fsd_mkdir,   fsd_rmdir,   dsk_chdir	;38-3B
	dw	hdl_create,  hdl_open,    hdl_close,   hdl_read		;3C-3F
	dw	hdl_write,   fsd_delete,  hdl_seek,    fsd_attr		;40-43
	dw	hdl_ioctl,   hdl_dup,     func_none,   dsk_getcwd	;44-47
	dw	mem_alloc,   mem_free,    mem_realloc, psp_exec		;48-4B
	dw	psp_return,  psp_retcode, dsk_ffirst,  dsk_fnext	;4C-4F
	dw	psp_set,     psp_get,     msc_getvars, func_none	;50-53
	dw	func_none,   psp_create,  fsd_rename,  hdl_time		;54-57
	DEFABS	FUNCTBL_SIZE,<($ - FUNCTBL) SHR 1>

	DEFLBL	UTILTBL,word
	dw	utl_strlen,  utl_strstr,  utl_strupr,  utl_printf	;00-03
	dw	utl_hprintf, utl_dprintf, utl_sprintf, utl_tprintf	;04-07
	dw	utl_itoa,    utl_atoi16,  utl_atoi32,  utl_atoi32d	;08-0B
	dw	utl_tokify,  utl_tokify,  utl_tokid,   utl_parsesw	;0C-0F
	dw	utl_getdev,  utl_getcsn,  utl_qryscb,  utl_load		;10-13
	dw	utl_start,   utl_stop,    utl_end,     utl_waitend	;14-17
	dw	utl_yield,   utl_sleep,   utl_wait,    utl_endwait	;18-1B
	dw	utl_hotkey,  utl_lock,    utl_unlock,  utl_qrymem	;1C-1F
	dw	utl_term,    utl_restart, utl_getdate, utl_gettime	;20-23
	dw	utl_incdate, utl_editln,  utl_sound,   utl_segself;24-27
	dw	utl_segself						;28
	DEFABS	UTILTBL_SIZE,<($ - UTILTBL) SHR 1>

DOS	ends

	end
