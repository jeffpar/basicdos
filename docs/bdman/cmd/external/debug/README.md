---
layout: sheet
title: DEBUG
permalink: /docs/bdman/cmd/external/debug/
---

{% include header.html %}

> DEBUG [/H] [*program* [*arguments*]]  
> DEBUG /*command*  
> DEVICE=BD\BIN\DEBUG.COM COM*n*:*baud*,*parity*,*databits*,*stopbits*[,*options*] [/H] [/*command*]...

DEBUG.COM is a debugger that can be used in two ways:

- [As a program](#running-debug-as-a-program), run from the prompt, it debugs a program that it loads, using the session's console
- [As a device driver](#loading-debug-as-a-driver), loaded by a line in CONFIG.BD, it debugs the whole system (other drivers, BASIC-DOS itself, and the programs in every session), using a terminal connected to a serial port

Either way, it displays the registers and the next instruction, and then accepts [commands](#commands) at a prompt that shows the current session's number (in hex, as [DL](#dl) lists it), bracketed by the processor's mode, as the [command prompt](../../../intro/) is: eg, `<1>` in real mode, `[1]` in protected mode, or `(1)` in V86 mode (eg, when DEBUG runs in a [V86](../v86/) machine, or the driver has stopped one).  As a program, the session is DEBUG's own; as a driver, it's the session that was running when the machine stopped (and there's no number before the first session starts, eg, at a `/H` stop).

### Running DEBUG as a Program

`DEBUG \BD\BIN\SLEEP.COM 5` loads the program without starting it (the program's name must be a full filename, including its extension, and PATH$ isn't searched), with the rest of the line as its command tail, and displays the registers as of the program's start:

	DEBUG \BD\BIN\SLEEP.COM 5
	AX=0000 BX=0000 CX=0000 DX=0000 SP=055E BP=0000 SI=0000 DI=0000
	DS=0E2F ES=0E2F SS=0E2F CS=0E2F IP=0100 NV UP EI PL ZR NA PE NC
	0E2F:0100 BE8100        MOV     SI,0081
	-

G runs the program, and when it terminates, DEBUG reports `Program terminated normally` and exits with the program's exit code.  Q (or QUIT) ends the program and DEBUG at any time.  A change to a register before the program's first G, T, or P isn't applied, since the program always starts at its loaded entry point.

In protected mode on an 80386, *program* can also be a 32-bit (LE) program (eg, `DEBUG \BD\BIN\MEM32.EXE`), which is loaded only when programs run at [ring 3](#ring-3).  DEBUG stops at its entry point, in its 32-bit code, just as [the driver](#loading-debug-as-a-driver) stops in one: the registers are the program's 32-bit ones, its code is disassembled (and assembled) as 32-bit code, and every address is a linear address in the program's own memory, with or without `%` (eg, `U 10012`, `D ESP+8`, `E %00012000 0`, or `DB DS:11000`).  T and P step it (over an INT, so a DOS call is one step), BP and G *address* take its addresses, and the program's own INT 3 or failed assertion stops there, too, with G continuing past it (if the driver is also loaded, it stops first at a failed assertion, and with `/H`, at any INT 3).  A change to a register is applied even before the first step.  [BR, BW](#br-and-bw), and [BE](#be) display `?` while a 32-bit program is loaded.  If the program has a [symbol file](#symbols), its symbols are those addresses:

	DEBUG \BD\BIN\MEM32.EXE
	EAX=00000000 EBX=00036000 ECX=0001A000 EDX=00010000
	ESP=00036000 EBP=00000000 ESI=00000000 EDI=00000000
	SS=007F DS=007F ES=0057 FS=0000 GS=0000 PS=00000000 V0 D0 I0 T0 S0 Z0 A0 P0 C0
	MEM32!START:
	%00010000 891D8C100100  MOV     [0001108C],EBX	; EA = %0001108C
	[1]

If the program can't be loaded, DEBUG displays `Unable to find` or `Unable to load` and its name (or `Invalid drive`, if its drive doesn't exist), and exits.

Without a program, DEBUG allocates 32K of memory (or less, if that's all there is), and CS, DS, and ES are its segment, so it's free for the [A](#a), [E](#e-eb-ew-and-ed), and [LS](#ls) commands to use at any offset from 100 (eg, `A 100` or `LS A: 0 1 100`).  CS:IP is offset 100, which holds a RET, so G exits; the [L](#l) command frees that memory and loads a program, as if it had been named on DEBUG's command line.

A command can also be given as a switch, which DEBUG performs (without displaying the registers) before exiting; eg, `DEBUG /DB 40:0` dumps the BIOS data area, `DEBUG /DM` displays the memory map, and `DEBUG /?` lists the commands.  `/H` changes nothing, since DEBUG always halts at the prompt.

Since the console uses DOS, breakpoints in DOS itself should be set only with the driver, and INT 00h is the only vector that [VT](#vt) can trap in program mode.  CTRL-C cancels a line that's being typed at DEBUG's prompt, stops a command's output and returns to the prompt (see [CTRL-C](#ctrl-c)), and while the program is running, it ends the program, and DEBUG, too.

### Loading DEBUG as a Driver

As a driver, DEBUG.COM is loaded by a [DEVICE](../../../cfg/#device) line in CONFIG.BD.  Its first argument is the settings of the serial port that the terminal is connected to, using the same format as a COM [CON](../../../cfg/#con) (the debugger's output is plain text, so a terminal type is optional; VT100 clears a VT100's screen and turns on its auto-wrap first):

	DEVICE=BD\BIN\DEBUG.COM COM2:9600,N,8,1

The debugger claims the port, so no other program or console can open it.  Once installed, it displays this on the terminal:

	BASIC-DOS Debugger 2.10
	CTRL-C or BREAK to stop, ? for help

Any switches after the port's settings (using the current [SWITCHAR](../../../cfg/#switchar)) are commands, which the debugger performs on the terminal as soon as it's installed, before startup continues; eg, `DEVICE=BD\BIN\DEBUG.COM COM2:9600,N,8,1 /BP 70:100` sets a breakpoint.  Breakpoints should be set only in code that's already loaded (eg, in other device drivers or the operating system), since loading a program over one replaces it.

- `/H` stops the machine after those commands, instead of continuing startup, so that more commands can be typed (G resumes it); the banner is then followed by `Startup stopped by /H, G to continue` (with the current switch character), since the stop is neither a fault nor a failed assertion.  `/H` also makes the debugger stop at a DBGBRK (an INT 3 that DEBUG builds of BASIC-DOS can use to mark a spot); without `/H`, it stops only at its breakpoints, an assertion failure, an exception that VT traps or that would stop the machine, or a CTRL-C (or BREAK)
- `/G` is ignored

On the terminal, CTRL-C (or BREAK) stops the machine as soon as it arrives, as do breakpoints, single-steps, any other INT 1 or INT 3, and the exceptions that VT traps.  The debugger then displays the registers and the instruction at CS:IP (preceded by `Startup stopped by /H, G to continue` at a `/H` stop, `Assertion failure` if the INT 3 was a failed assertion in a DEBUG build, `V0000: Division error` for a divide error, `V0400: Overflow error` for an overflow, or `Vvv00: CPU fault vv (EC=xxxx) at cccc:iiii` for a protected-mode fault, with its vector and error code), and waits for commands.

When CTRL-C (or BREAK) interrupts a [V86](../v86/) machine, the driver stops in the machine instead of in the system's handler for that interrupt: the registers are the machine's (eg, `&00B3:0111` for its CS:IP), U, D, E, and A use its memory unless given another address, the prompt is in parentheses (eg, `(1)`), and G resumes the machine, with any register that R changed.  T and P step the machine (T steps through an INT instruction, rather than into it, so a DOS call is one step), and BP and G *address* accept the machine's addresses (eg, `BP CS:IP+2`, or `G &1BC:105`), which BL lists as they were set (eg, `&00B3:0111`) while & means that machine, and otherwise (eg, at a stop in another session) at their physical (`%%`) addresses; while the machine is being stepped, or has a breakpoint, its own single-step traps and INT 3s stop the debugger, too.  A breakpoint in a machine can be set only while it's stopped there.

A stop in a 32-bit (LE) program is similar: when CTRL-C (or BREAK) interrupts one, or it issues an INT 3 (which stops the driver as any other does: one that follows a NOP always, as a failed assertion, and any other only with `/H`; without `/H`, the driver leaves it to the program's own debugger, if DEBUG is also running it [as a program](#running-debug-as-a-program)), or it causes a fault that VT traps (eg, `VT E` for page faults), the driver stops in the program's 32-bit code.  The registers are the program's, the prompt is the protected-mode one (eg, `[1]`), and since the program's addresses are linear addresses, the instruction at EIP is displayed with one (eg, `%0001009D`), and an *address* with no prefix is a linear address, as if it began with `%`: up to 8 hex digits or a register (including EAX through EDI and EIP), with any terms added or subtracted (eg, `U 10012`, `D ESP+8`, or `BP 100B3`), or *selector*`:`*offset*, which is the selector's base plus the offset (eg, `D ES:80`, or `U CS:EIP`).  U and the instruction that R, T, and P display decode that memory as 32-bit code (operands and addresses are 32-bit unless a 66h or 67h prefix makes them 16-bit, and a jump's target is a linear address), and the effective address of a memory operand is a linear address, too (eg, `; EA = %0001108A`).  T and P step the program (stepping over an INT, so a DOS call is one step), BP and G *address* accept its linear addresses, which BL lists as they were set while the program is the one stopped (and otherwise at their physical addresses), and a breakpoint can be set there only while the driver is stopped in the program.  At a trapped fault, G runs the instruction again (eg, after R changes a register), and GT passes the fault on, which ends the program, as a fault that VT doesn't trap does; without the driver, a failed assertion ends the program, too, as a fault with vector 03h.  A assembles 32-bit code at the program's addresses: operands are 32-bit unless one is a 16-bit register or has WORD PTR (eg, `MOV AX,1234` gets a 66h prefix, and `PUSH 5`, `RET`, and `CALL 102F1` are 32-bit), memory always has 32-bit addressing (eg, `[EBX+ECX*4+10]`, or `[11000]` for a direct address; `[BX]` is an error), a jump's or call's target is a linear address, or *selector*`:`*offset* for a far one (eg, `JMP 67:102F1`), and the mnemonics that U displays for 16 bits there are assembled that way (CBW, CWD, PUSHA, POPA, PUSHF, POPF, IRET, JCXZ, and string instructions ending in W; CWDE, CDQ, PUSHAD, POPAD, PUSHFD, POPFD, IRETD, JECXZ, and those ending in D are 32-bit).

The driver's device name is DEBUG, and data written to it is sent to the terminal; DEBUG builds of BASIC-DOS send their diagnostic (DPRINTF) messages there.

See the [DEBUG demo](/machines/demos/bd/hd/at/debug/) for a machine with a VT100 terminal, whose hard disk's startup menus install the driver.

### Typing Commands

A command line can have up to 79 characters.  As a program, DEBUG has the same [editing keys](../../../intro/#typing-commands) as the command prompt, except that **Up Arrow** (or F3) recalls only the last line that was typed (at any of DEBUG's prompts), **Down Arrow** erases the line, and **Tab** counts as a space.  The driver can't use DOS to read a line, so it has only a few of those keys: BACKSPACE (or DEL) erases a character, CTRL-X (or the terminal's **Down Arrow**) erases the line, [CTRL-E](#ctrl-a-and-ctrl-e) (or **Up Arrow**) replaces the line with the last command, which can then be changed (from its end) before pressing **Enter**, and [CTRL-A](#ctrl-a-and-ctrl-e) repeats the last command; any other control characters and keys (eg, the other cursor keys) are ignored.  Either way, CTRL-C cancels the line.  Commands can be typed in either case (the debugger reads letters as upper case, except inside quotes), and the last command is recalled as it was typed.  A command that isn't valid displays `?`.

All numbers in commands are hexadecimal, and any number may also be a 16-bit register name, such as DS or DX, or a sum or difference of numbers and register names, with no spaces (eg, `IP+2` or `SP-6`).  An *address* is [*segment*:]*offset* (eg, `DS:DX`), or the name of a [symbol](#symbols), and a *range* is *address* [*end* \| L *count*].  Bytes that can't be read (eg, past the end of a segment) are displayed as `??`.

On an 80286 or later, unless real mode is requested (see [CPU](../../../cfg/#cpu)), the debugger works in either of the processor's modes: an *address* may start with `&` for a real-mode segment (eg, `&40:0`) or `#` for a protected-mode selector (eg, `#20:0`), and otherwise has the processor's current mode, and every address it displays starts with `&` or `#`.  In protected mode, when the session that was running has a [V86](../v86/) machine, a real-mode address is in the machine's memory, as its code sees it (eg, `U &1BC:100`), where only its memory and the ROMs are mapped; BP and G don't accept one, since an INT 3 in the machine goes to the machine's own vector.  On any processor, an *address* may also be any 32-bit linear address, preceded by `%` (eg, `%C00900E0`), or physical address, preceded by `%%` (eg, `%%100000`, or on an 8088, any address below 1Mb), which may be a register or have terms added or subtracted, too (eg, `%ESP+8`), and after `%`, *selector*`:`*offset* is the selector's base plus the offset (eg, `%ES:80`), which D, E, LN, and U accept (but BP and G don't, since a breakpoint needs a segment).  Linear and physical addresses are the same unless paging is on (in protected mode on an 80386), when a linear address goes through the current page directory, as the processor's addresses do (eg, at a V86 machine stop, the machine's memory is at linear 0), and a page that isn't present displays `??`.  A physical address beyond the machine's memory (eg, `%%FFFE0000`, where a PC may have a ROM) can be read then, but not changed, and a word that crosses a 4K boundary there displays `????`.  The segment bases that R displays, and the GDTR and IDTR (GD and ID), are linear addresses, and the addresses that DM and LN display are physical.

### Commands

The L, LS, and Q (or QUIT) commands exist only in program mode, the commands marked "Driver" exist only in the driver, and the commands marked "Not at ring 3" aren't available in program mode in [protected mode](#ring-3).  [?](#help) lists the commands that are available.

| Command | Description | Available |
|---------|-------------|-----------|
| [A](#a) | Assemble instructions | Always |
| [BC](#bc) | Clear breakpoints | Always |
| [BE](#be) | Set an execution breakpoint | In protected mode on an 80386 |
| [BL](#bl) | List breakpoints | Always |
| [BP](#bp) | Set a breakpoint | Always |
| [BR, BW](#br-and-bw) | Set a read/write or write breakpoint | In protected mode on an 80386 |
| [D, DB, DW, DD](#d-db-dw-and-dd) | Display memory as bytes, words, or dwords | Always |
| [DG](#dg) | Display the GDT, or a selector's descriptor | Driver, in protected mode |
| [DI](#di) | Display the IDT | Driver, in protected mode |
| [DL](#dl) | Display a session's LDT | Driver, in protected mode |
| [DM](#dm) | Display the memory map | Always |
| [DS](#ds) | Display disk sectors | Always |
| [E, EB, EW, ED](#e-eb-ew-and-ed) | Store bytes, words, dwords, and strings in memory | Always |
| [G](#g) | Resume, optionally to an address | Always |
| [GT](#gt) | Pass on the exception that stopped the debugger | Not at ring 3 |
| [I, IW, ID](#i-iw-and-id) | Read an I/O port | Not at ring 3 |
| [K](#k) | Display a stack trace | Always |
| [L](#l) | Load a program | Program mode |
| [LM](#lm) | List the symbol files in memory, or one's symbols | Always |
| [LN](#ln) | Name the memory at an address, and the nearest symbol | Always |
| [LS](#ls) | Load disk sectors | Program mode |
| [O, OW, OD](#o-ow-and-od) | Write an I/O port | Not at ring 3 |
| [P, PR](#p-and-pr) | Step over an instruction | Always |
| [Q, QUIT](#q) | Quit | Program mode |
| [R](#r) | Display or change the registers | Always |
| [T, TR](#t-and-tr) | Trace an instruction | Always |
| [U](#u) | Disassemble instructions | Always |
| [VC](#vc) | Clear traps | Not at ring 3 |
| [VL](#vl) | List traps | Not at ring 3 |
| [VT](#vt) | Set traps | Not at ring 3 |
| [?](#help) | List the commands | Always |
| [CTRL-A, CTRL-E](#ctrl-a-and-ctrl-e) | Repeat or recall the last command | Driver |
| [CTRL-C](#ctrl-c) | Stop a command's output | Always |

#### A

> A [*address*]

Assembles instructions, one per line, at *address* (whose default segment is CS), or after the last A, or at CS:IP after the debugger stops.  Each line is prompted with its address, and an empty line ends A:

	-A 100
	0E2F:0100 MOV AX,[BX+SI+10]
	0E2F:0103 REP MOVSB
	0E2F:0105 JNZ 100
	0E2F:0107 
	-

A accepts the instructions that [U](#u) displays, for the processor it's running on (eg, PUSH 5 needs an 80186 or later, and SETZ AL or EAX an 80386), and 80x87 instructions on any processor, using the same syntax:

- Numbers are hexadecimal, up to 8 digits (and never a register's value), and an immediate value may be negative (eg, `MOV AL,-1`)
- Memory is `[`*base*`+`*index*`+`*displacement*`]`, with BX or BP, SI or DI, and displacements in any order (eg, `[BP-2]` or `[1234]`), or with 32-bit addressing (a 67h prefix), any 32-bit register as the base, and any but ESP as the index, which may have a scale of `*2`, `*4`, or `*8` (eg, `[EBX+ESI*4+10]`); 16-bit and 32-bit registers can't be mixed.  A segment override can come before it (eg, `ES:[DI]`) or before the instruction, and BYTE PTR, WORD PTR, DWORD PTR, QWORD PTR, or TBYTE PTR must come before it when the size isn't otherwise clear (eg, `INC BYTE PTR [BX]` or `FLD QWORD PTR [BX]`), and FAR when it holds a far address (eg, `CALL FAR [BX]`)
- A 32-bit register (EAX through EDI), DWORD PTR, or a value that doesn't fit in 16 bits makes the operands 32-bit (a 66h prefix; eg, `MOV EAX,[BX]`, `PUSH DWORD PTR 5`, or `PUSH 12345678`), except in MOV with CR0-CR7, DR0-DR7, or TR0-TR7 (eg, `MOV CR0,EAX`), and in an 80x87 instruction, where DWORD PTR is just the size of memory
- A jump or call to a *segment*:*offset* is far, and otherwise, A uses the shortest form that reaches the address, unless SHORT or NEAR comes before it (eg, `JMP NEAR 200`); the address is relative to where the instruction is assembled
- String instructions need a size suffix (eg, MOVSB or LODSW), and a D suffix on one of them, or on PUSHA, POPA, PUSHF, POPF, or IRET, adds a 66h prefix (eg, PUSHAD)
- LOCK, REP, REPZ (REPE), REPNZ (REPNE), and segment overrides (eg, `CS:`) can each be a line by themselves, or come before an instruction (eg, `REP STOSW`)
- The usual alternative mnemonics are accepted, eg, JE for JZ, JNC for JNB, LOOPE for LOOPZ, SAL for SHL, SETNE for SETNZ, and FWAIT for WAIT
- 80x87 registers are ST (or ST(0)) and ST(1) through ST(7) (eg, `FADD ST,ST(1)` or `FSTP ST(1)`); A doesn't add a WAIT before an 80x87 instruction (an 8087 needs one before many of them: use WAIT or FWAIT), except that FINIT, FCLEX, FSTSW, FSTCW, FSTENV, FSAVE, FENI, and FDISI are a WAIT (9Bh) followed by FNINIT, FNCLEX, and so on
- `INT 3` is the one-byte INT 3 (CCh)
- DB stores bytes and quoted strings, and DW words, separated by spaces or commas (eg, `DB 0D,0A,"Hi$"`)

When there's a choice of encodings of the same length, A may not choose the one that another assembler would (eg, `MOV AX,BX` is 8BC3).  A line that can't be assembled displays `^ Error` below the place where it went wrong, and the same address is prompted again.

#### BC

> BC *n* [*n*...]  
> BC \*

Clears the listed breakpoints (0 is the temporary one), or with `*`, all of them.

#### BE

> BE [*n*] *address*

Sets breakpoint *n* (1-9), or the first free one, on the instruction at *address* (its first byte, which is its first prefix, if it has any), whose default segment is CS.  It stops *before* the instruction executes, as [BP](#bp) does, but it uses one of the 80386's four debug registers, as [BR and BW](#br-and-bw) do (so those commands' limits apply to it, too, and it takes no length), and nothing is stored in memory: use it where BP's breakpoint can't be written (eg, in a ROM), or would be noticed (eg, by code that reads or checksums itself), or to stop at an address that isn't in memory yet.  A stop displays the breakpoint first, and G, P, and T continue past it:

	[1]BE 3 109
	[1]G
	3 0097:0109 BE
	EAX=FFFF0000 EBX=00000200 ECX=00000057 EDX=00000057
	ESP=0000FFFE EBP=00000000 ESI=0000FFFE EDI=00000000
	SS=0057 DS=0057 ES=003F FS=0000 GS=0000 PS=00000202 V0 D0 I1 T0 S0 Z0 A0 P0 C0
	0097:0109 90            NOP

Like BR and BW, the address is watched in every session, so if the system, or another session's program, executes the instruction while the debugger is a program at ring 3 (which stops only for its own program), that session can't get past it until the debugger's program stops or ends, which is when its breakpoints are disabled.

#### BL

> BL

Lists the breakpoints, including the temporary one (0), with the instruction at each:

	-BL
	1 0E2F:0111 7217          JB      012A
	5 0E2F:0120 E303          JCXZ    0125

#### BP

> BP [*n*] *address*

Sets breakpoint *n* (1-9, or 0 for the temporary breakpoint), or the first free one (1-9), at *address*, whose default segment is CS.  If none is free, BP displays `?`.  Breakpoints are stored in memory only while the machine is running, so they don't appear in what D or U displays.  The driver's breakpoints in ring 3 code are HLT instructions, rather than INT 3s, so that they stop the driver even when a ring 3 program in that session has its own INT 3 handler (eg, DEBUG run as a program), and while the driver steps a session (T or P), its single-step traps come to the driver, not to any ring 3 program's INT 1 handler.

#### BR and BW

> BR [*n*] *address* [*length*]  
> BW [*n*] *address* [*length*]

Sets breakpoint *n* (1-9), or the first free one, on the data at *address*, whose default segment is DS: BW stops after any instruction that writes it, and BR after any that reads or writes it.  *length* is 1 (the default), 2, or 4 bytes, and the address must be a multiple of the length.  These breakpoints use the 80386's debug registers, so there can be only four at a time (they share BP's numbers, and BC clears them), nothing is stored in memory, and a stop displays the breakpoint, followed by the registers and the instruction *after* the one that touched the data:

	[1]BW DS:200 2
	[1]G
	1 0057:0200 BW 2
	EAX=FFFF0000 EBX=00000200 ECX=00000057 EDX=00000057
	ESP=0000FFFE EBP=00000000 ESI=0000FFFE EDI=00000000
	SS=0057 DS=0057 ES=003F FS=0000 GS=0000 PS=00000202 V0 D0 I1 T0 S0 Z0 A0 P0 C0
	0097:0105 8B4702        MOV     AX,[BX+02]	; EA = 0057:0202

BL lists each one the same way (its number, address, command, and length).  The address is watched wherever it's touched, by any program in any session, and by the system: as a driver, the debugger stops there, too, and as a program (even at ring 3), it stops only for its own program's instructions, and the system's are ignored.  A physical (`%%`) address isn't accepted, a linear (`%`) address is (eg, in a 32-bit program, where every address is one), and a [V86](../v86/) machine's address can be used only while the debugger is stopped in that machine.  Both commands display `?` on any other processor, in real mode (see [CPU](../../../cfg/#cpu)), in a V86 machine's own DEBUG, and in DEBUG as a program while it has a 32-bit program loaded.  [BE](#be) is their breakpoint on execution.

#### D, DB, DW, and DD

> DB [*range*]  
> DW [*range*]  
> DD [*range*]  
> D [*range*]

DB displays memory as hex bytes, DW as hex words, and DD as hex dwords (32 bits); D uses the last format (initially bytes).  They display 128 bytes by default, continuing from the last D; the default segment is DS as of the last stop.  Each row has up to 16 bytes, starting at a multiple of 16 (or for words and dwords, up to 1 or 3 more than a multiple of 16, if that keeps each one whole), and ends with the same bytes as characters, with a period for each byte outside 20h-7Eh.

	-DB 40:0 L20
	0040:0000 F8 03 F8 02 00 00 00 00-00 00 00 00 00 00 00 00  ................
	0040:0010 61 04 A0 80 02 00 00 00-00 00 1E 00 1E 00 00 00  a...............
	-DW CS:100 L10
	0E2F:0100 81BE AC00 203C FB74 093C F774 B44E CD0B  ....< t.<.t.N...
	-DD CS:100 L10
	0E2F:0100 AC0081BE FB74203C F774093C CD0BB44E  ....< t.<.t.N...

Since D is also a hex digit, DD must be followed by a space, unless the *range* starts with `&`, `#`, or `%` (`DD0:0` is D with the address D0:0).

#### DG

> DG [*selector*]

Displays the entries of the GDT that are in use (those that are present, other than the interrupt and trap gates of the IDT, which the GDT's limit also covers), each as its selector, a colon, and what its descriptor holds, as the PCjs Debugger's DS command does: its base and limit (or for a gate, its selector, offset, and parameter count), its type and what that means, the 80386 flags in its extended byte, and its DPL.  It then displays the number of entries in use, the number of entries, and the size of the table in bytes (all in hex).

With a *selector*, which can be a register name (eg, `DG ES`), it displays just that entry, without the totals, whichever table it's in: an LDT selector is in the LDT of the session that was interrupted (use [DL](#dl) for another session's).  The entry's selector is displayed with its low 2 bits (the RPL) cleared.  An entry that isn't in use, or isn't in the table, displays `?`.  DG exists only in the driver, and only in protected mode.

	-DG 60
	0060: seg=0058 off=00C0 cnt=00 type=04 (call gate) ext=0000 dpl=03

#### DI

> DI [*vector*]

Displays the entries of the IDT that are in use, or just the one for *vector*, as [DG](#dg) does, with the vector in place of a selector.

	-DI 21
	0021: seg=0188 off=06D8 cnt=00 type=06 (int gate286) ext=0000 dpl=03

#### DL

> DL [*session* [*selector*]]

Without arguments, lists each session with a program: its number, its program, and its console in brackets (eg, `*01 COMMAND  [VKD]`), with `*` beside each session whose LDT is the active one, if it has any entries.  These are the same session numbers that [START](../../system/#start) displays (and [KILL](../../system/#kill) uses), starting at 1, but in hex, as all of DEBUG's numbers are (eg, 0A for KILL's session 10).  A session that CONFIG.BD started (eg, a SHELL) has an LDT of its own, whose number is 1 less than the session's, and is the number in a [DM](#dm) owner (eg, 8000 for the first session's COMMAND.COM), and a session that a program started (eg, the next program in a pipeline) shares that program's LDT.

Otherwise, displays the entries of a session's LDT that are in use, or just the one for *selector*, as [DG](#dg) does (*session* is in hex).  An LDT holds the selectors of the ring 3 programs in the sessions that share it, and of their consoles' video memory, so with `RING=0`, where every program runs at ring 0, only the first LDT has entries, if any.  A number from 1 to 20 (hex) that isn't in the list displays nothing, and any other number displays `?`.

	-DL
	 01 COMMAND  [VKD]
	*02 COMMAND  [VKD]
	-DL 1
	0004: base=00100000 limit=B22F type=13 (data,writable,accessed) ext=0000 dpl=03
	000C: base=00100000 limit=B22F type=1B (code,readable,accessed) ext=0000 dpl=03
	0002 of 0020 entries in use, 0100 bytes

#### DM

> DM

Displays memory in address order, as the CPU driver describes it: each block's address, length (in bytes), and owner (a PSP, or in protected mode, a ring 3 program's session number plus 80h, then its program number; eg, 8000 for session 0's COMMAND.COM), and its name (eg, COMMAND, or DEBUG for either the program or its driver) or type (eg, FREE, SYS, RSVD for video memory and ROMs, CPU for the CPU driver's system area at the top of conventional memory, one of COMMAND's VAR, STR, TEXT, or CODE blocks (CODE also being the copy of itself that DEBUG runs at ring 3), ENV for the environment COMMAND builds for programs, or DATA for any other memory a program allocated).  The system's memory is shown as a row for each driver in it (eg, CPU, VKD, or FDD, from the driver chain), DOS for the memory DOS is in, and SYS for the rest, including, on an 8088 (or with [CPU](../../../cfg/#cpu)=8088), the memory below the blocks (the interrupt vectors, the BIOS data, and BASIC-DOS's low memory).  A driver loaded by a DEVICE line owns its block, which is named after its device (eg, DEBUG) once the driver has been initialized; until then (eg, at a `/H` stop), the block is still SYS.

As a program at [ring 3](#ring-3), DEBUG gets the blocks from DOS, and reads the driver chain by address, so it displays the same rows.  In a [V86](../v86/) machine, DM displays the machine's own memory: the memory below its first block (the vectors, the BIOS data, and V86.COM's default handlers) and V86.COM's own blocks, as V86, and then the machine's programs and their memory, as MEM sees them there.  When the driver has stopped a V86 machine, DM still displays the system's memory.

	-DM
	Addr   Length Own  Name
	000000 000970 0008 <SYS>
	000970 000510 0008 CPU
	000E90 000020 0008 NUL
	000EB0 000CA0 0008 COM1
	001B50 000050 0008 COM2
	001BA0 0003F0 0008 CLOCK
	001F90 0008A0 0008 FDD
	002830 0001F0 0008 PIPE
	002A20 0017A0 0008 FPU
	0041D0 005B70 0008 <DOS>
	009D50 0001B0 0008 <SYS>
	009F10 001090 09F1 COMMAND
	00AFB0 003330 0AFB DEBUG
	00E2F0 091C50 0000 <FREE>
	09FF50 0000B0 09F1 <ENV>

#### DS

> DS *drive*: *sector* [*count*]

Reads *count* sectors of a drive (1 by default), starting at *sector*, and displays them as [DB](#d-db-dw-and-dd) displays bytes, with each row's offset in its sector (0000 through 01F0) in place of an address.  Both numbers are in hex, and *sector* is relative to the start of the volume, as [LS](#ls)'s is (eg, 0 is the boot sector).  Each sector is read into a buffer of DEBUG's own, so no memory changes, and D still continues from where it left off (as bytes).  `Unable to read sector` means that a sector couldn't be read (eg, it's past the end of the volume), which ends the command, and `Invalid drive` means that there's no such drive.

	-DS A: 0
	0000 E9 96 00 50 43 4A 53 2E-4F 52 47 00 02 02 01 00  ...PCJS.ORG.....
	0010 02 70 00 D0 02 FD 02 00-09 00 02 00 00 00 00 00  .p..............

As a program, DEBUG reads the sectors with DOS, as LS does, so an empty drive displays the usual `Abort, Retry, Fail?` prompt first, and a drive with a file open for writing can't be read.

The driver can't use DOS, so it asks the drive's own driver for the sector, which is safe only when the machine wasn't stopped while DOS was using a disk (or doing anything else that can't be interrupted), or while a hardware interrupt was being handled.  If it was (eg, at a breakpoint in a disk driver, or when a CTRL-C interrupted a DIR), DS displays `Unable to read sector`; resume with G and stop again (eg, when the system is waiting at a prompt).  The driver displays the same message for a diskette drive that BASIC-DOS hasn't used yet (eg, drive B: before the first DIR B:), and for a drive that isn't a FAT volume with 512-byte sectors (eg, a CD-ROM or network drive).

#### E, EB, EW, and ED

> E *address* [*list*]  
> EB *address* [*list*]  
> EW *address* [*list*]  
> ED *address* [*list*]

Stores a list of bytes (or with EW, words, or with ED, 32-bit dwords) and quoted strings (with `"` or `'`), separated by spaces or commas, at *address*, whose default segment is the one that D would use (eg, `E 200 "Hi" 21`).  Without a list, E displays each byte (or word or dword) and prompts for its replacement, which can be a list, too; an empty line ends.  E is the same as EB, whatever format D last used.  A string is always stored a byte at a time.  EB and ED must be followed by a space, unless *address* starts with `&`, `#`, or `%`, as DD must.

#### G

> G [*address*]

Resumes, after setting the breakpoints.  An *address* (whose default segment is CS) sets the temporary breakpoint (0) there, replacing any earlier one (see [P](#p-and-pr)), and the temporary breakpoint stays set until the debugger stops at its address, however it gets there.

#### GT

> GT

Passes on the exception that stopped the debugger (see [Exceptions and Faults](#exceptions-and-faults)).  If an exception didn't stop it, GT displays `?`.

#### I, IW, and ID

> I *port*  
> IW *port*  
> ID *port*

Reads a byte (or with IW, a word, or on an 80386, with ID, a 32-bit dword) from I/O port *port* and displays it (eg, `I 21` displays the interrupt mask of the first interrupt controller).  ID must be followed by a space, since D is also a hex digit (`ID21` reads a byte from port D21h).  IB is the same as I.

#### K

> K [*count*]

Displays a stack trace: the current address (CS:IP), as [LN](#ln) displays it, and then, the same way, each return address that it finds on the stack, from the most recent call to the earliest, until it has displayed *count* addresses (20 by default, which is 14 in hex).  For example, with the driver stopped by CTRL-C while SLEEP.COM is waiting, K shows where the system is, and how it got there from the program (through DOS, the CLOCK driver, and DOS again):

	[1]K
	#0148:3EF0 00D5E0 <DOS>    BASDOS!scb_yield+0018
	#0148:0410 009B00 <DOS>    BASDOS!dos_check+003F
	#0148:3F84 00D674 <DOS>    BASDOS!scb_wait+001B
	#0148:04FB 009BEB <DOS>    BASDOS!int_util+0014
	#00F8:00EE 00620E CLOCK    CLKDEV!ddclk_ctlin+0085
	#00F8:0068 006188 CLOCK    CLKDEV!ddclk_req+001A
	#0148:0C66 00A356 <DOS>    BASDOS!dev_request+006D
	#0148:4ABC 00E1AC <DOS>    BASDOS!utl_sleep+000D
	#0148:0410 009B00 <DOS>    BASDOS!dos_check+003F
	#005F:0156 100E16 SLEEP

K reads the stack a word at a time, from SS:SP up, and takes a word for a return address only if the instruction that ends at that address is one that would have pushed it:

- A word and the word after it are a far return address (offset and segment) if a far CALL or an INT ends there; after an INT, the next word must also look like the flags
- Otherwise, a word is a near return address, in the segment of the address displayed before it, if a near CALL ends there

In protected mode, a far return address in another ring's code means that the processor switched stacks on the way in (eg, from a ring 3 program to DOS, at ring 0), so the SP and SS that it pushed are next, and K continues on that stack, which is how the trace above gets from DOS's code to the program's (the address after SLEEP's INT), and it would go on to the program's own callers, if SLEEP had any.  Since code is only ever called from its own ring or an outer one, K ignores an address in an inner ring's code, and one in an outer ring's code that isn't followed by the address of a stack for that ring.  In a 32-bit program's code, K reads dwords from ESP, each a linear address that a near CALL must precede.

The trace also ends at the end of the stack, where one can be found (in protected mode, the limit of the stack's selector; in real mode, the end of the memory that the stack is in, as [DM](#dm) divides it, or of its segment), or after 512 bytes of stack with no return address.

A stack has no record of what its words are, so K can be wrong in both directions.  Any word that happens to follow a CALL is displayed, too (eg, a return address left over from an earlier call, in memory that a later function reserved but hasn't written, or a pointer to code), and a far one changes the segment that the near addresses after it are looked for in.  And an address that no CALL or INT precedes isn't displayed: the address that a hardware interrupt or a fault returns to, or one that code pushed itself.  Where the stack is followed by other data in the same memory (eg, at a `/H` stop), the addresses after the first few are usually noise; a smaller *count* shows just the first few (eg, `K 5`).

#### L

> L *program* [*arguments*]

Available only in program mode.  L loads a program, if none is loaded, as if it had been named on DEBUG's command line.  If it can't be loaded, the error is displayed, and DEBUG stops again, with no program.

#### LM

> LM [*map*]

"List maps" displays each segment of every [symbol file](#symbols) in memory, as *map*!*segment*, followed by the segment's address, if DEBUG knows where the segment is (eg, `SLEEP!CODE 21E5:0000`, or for a 32-bit program's, its linear address in the program's memory, such as `MEM32!_TEXT %00010000`); only those segments' symbols have addresses.  The built-in drivers' maps are first (they're first in memory, too), followed by the other files in the order they were loaded: DEVICE= drivers, BASIC-DOS itself, and then programs and libraries.

With *map* (a name that LM displays before a `!`), only that map's segments are displayed, each followed by its symbols, in address order, one to a line: the symbol's address and name (eg, `21E5:0100 main`), or in a segment without an address, its offset and name (eg, `0100 main`).

#### LN

> LN [*address*]

"List near" displays *address* (CS:IP by default), its linear address, the name of the memory it's in, as DM shows it (in 8 columns, so that the symbols of successive lines, such as [K](#k)'s, line up), and the nearest [symbol](#symbols) at or below it in its segment, with its distance from the symbol, if any (eg, `21E5:0123 021F73 FIND     FIND!main+0023`).  As a program at [ring 3](#ring-3), DEBUG has no linear addresses, so LN displays just the address and the symbol (eg, `005F:0123 FIND!main+0023`), and so does [K](#k).

#### LS

> LS *drive*: *sector* *count* *address*

Available only in program mode, whether or not a program is loaded.  "Load sectors" opens the drive for reading, reads *count* 512-byte sectors, starting at logical sector *sector* of the drive's volume (0 is its boot sector), into memory at *address*, and closes the drive (eg, `LS A: 0 1 100`; [DS](#ds) displays sectors instead, without storing them).  As with E, an *address* without a segment uses DS; without a program, that's [memory that DEBUG allocated](#running-debug-as-a-program), and otherwise, choose an address that the program isn't using.  `Invalid drive` means that there's no such drive, and `Unable to read A:` means that the drive couldn't be opened (eg, a file on it is open for writing) or a sector couldn't be read (eg, it's past the end of the volume), in which case any earlier sectors have been stored.  An empty drive displays the usual `Abort, Retry, Fail?` prompt first.  An invalid *count* or *address* (eg, sectors that wouldn't fit in the segment) displays `?`.

#### O, OW, and OD

> O *port* *value*  
> OW *port* *value*  
> OD *port* *value*

Writes the byte *value* (or with OW, the word *value*, or on an 80386, with OD, the 32-bit dword *value*) to I/O port *port* (eg, `O 80 12`).  O displays `?` if *value* doesn't fit in a byte.  OD must be followed by a space, as ID must, and OB is the same as O.

With OD and ID, you can read a PCI device's configuration registers: `OD CF8 80000000` selects the first register of the first device, and `ID CFC` displays it (its low word is the vendor's ID, and its high word is the device's).

#### P and PR

> P [*count*]  
> PR [*count*]

Steps as T (or TR) does, except that a CALL, INT, LOOP (or LOOPZ or LOOPNZ), or string instruction with a REP prefix (eg, REP MOVSB) runs to completion: P sets the temporary breakpoint after it (or for an INT 2Bh that prints, after the format string that follows it, as the PRINTF macro stores it) and resumes, with the other breakpoints set, too (so a stop at another one ends the P, and the temporary breakpoint stays set).

#### Q

> Q  
> QUIT

Available only in program mode.  Ends the loaded program, if any, and exits.

#### R

> R  
> R *reg* [*value*]  
> R F

R displays the registers, and the instruction at CS:IP, followed, if it has a memory operand, by the operand's effective address, using any segment override (eg, `; EA = 0AC6:0120`).  On an 8088 (or in real mode on an 80286), it uses DEBUG's format, and on an 80286, unless real mode is requested (see [CPU](../../../cfg/#cpu)), it also displays the MSW, GDTR, and IDTR.  On an 80386 (or in protected mode on an 80286), it uses the PCjs Debugger's format, with the flags as 0 or 1 (eg, `Z1`), and no CS or IP in real (or V86) mode, since the instruction shows them; an 80386's registers are 32-bit (EAX through EDI, and PS, the flags), and include FS and GS:

	<1>R
	EAX=7FFF985E EBX=00005320 ECX=00000001 EDX=0000104A
	ESP=00000FDA EBP=00001014 ESI=0000103C EDI=00001014
	SS=104A DS=0601 ES=104A FS=0000 GS=0300 PS=00000202 V0 D0 I1 T0 S0 Z0 A0 P0 C0
	0601:04E3 83C40A        ADD     SP,+0A

In protected mode, each segment register is followed by its base (a linear address, for `%`) and limit, as `[base,limit]`, and then come the LDTR, GDTR, IDTR, TR, and A20, and CR0, CR2, and CR3:

	[1]R
	EAX=000868B0 EBX=000068F6 ECX=00000001 EDX=000001A0
	ESP=0000033A EBP=0000033E ESI=000003B2 EDI=0000038A
	SS=01A0[C0015300,244F] DS=0110[C00098B0,FFFF] ES=0110[C00098B0,FFFF]
	CS=0118[C00098B0,FFFF] FS=0000 GS=0000
	LD=0010[C0099FDE,00FF] GD=[C00900E0,F807] ID=[C00908E0,07FF] TR=0068 A20=ON
	CR0=FFFFFFF1 CR2=00000000 CR3=0008B000 PS=00000283 V0 D0 I1 T0 S1 Z0 A0 P0 C1
	#0118:4228 7204         JB      422E

A segment register with no valid selector (eg, FS=0000) has no `[base,limit]`.  On an 80286, the bases have 6 digits, A20 follows ES, and the MSW takes the place of the control registers, so the display is a line shorter (like the PCjs Debugger's):

	[1]R
	AX=0000 BX=0000 CX=0000 DX=0000 SP=FFFE BP=0000 SI=0000 DI=0000
	SS=0057[01B1B0,FFFF] DS=0057[01B1B0,FFFF] ES=0057[01B1B0,FFFF] A20=ON
	CS=0077[01B1B0,FFFF] LD=0010[099FDE,00FF] GD=[0900E0,F807] ID=[0908E0,07FF]
	TR=0068 MS=FFF1 PS=0202 V0 D0 I1 T0 S0 Z0 A0 P0 C0
	#0077:0101 C3           RET

R *reg* changes a register (AX, BX, CX, DX, SP, BP, SI, DI, DS, ES, SS, CS, IP, FS, or GS), displaying it and prompting if there's no *value*; an empty line leaves it unchanged.  On an 80386, a change to a 16-bit register leaves the upper half of its 32-bit register unchanged, and *reg* can also be a 32-bit register (EAX, EBX, ECX, EDX, ESP, EBP, ESI, EDI, or EIP, which has an upper half only in a 32-bit program), with a *value* of up to 8 hex digits (eg, `R EBX 11000`).

R F displays the flags and prompts for new flag names (eg, `CY ZR`).  An empty line leaves them unchanged.

| Flag | Clear | Set |
|------|-------|-----|
| Overflow | `NV` | `OV` |
| Direction | `UP` | `DN` |
| Interrupt | `DI` | `EI` |
| Sign | `PL` | `NG` |
| Zero | `NZ` | `ZR` |
| Auxiliary carry | `NA` | `AC` |
| Parity | `PO` | `PE` |
| Carry | `NC` | `CY` |

#### T and TR

> T [*count*]  
> TR [*count*]

Executes *count* instructions (default 1), displaying the next instruction after each (TR displays the registers, too, as R does).  Like DEBUG, T steps into an INT by simulating it, except that it steps over an INT 3 (or any other INT the debugger handles itself), as if it had returned; an INT that VT can report (eg, INT 13h) goes straight to its previous handler, without a report.

On an 8088 or 8086, a pending hardware interrupt takes priority over a step (an 80286 or later completes the step first), which would stop T at the first instruction of the interrupt's handler, so on those processors, each step runs with hardware interrupts masked.  T performs an IN or OUT of a byte itself there, so that code which reads or writes the interrupt mask (port 21h) still works, and it steps over a HLT, which no interrupt could end.

#### U

> U [*range*]

Disassembles instructions as the processor runs them: 80386 instructions on an 80386 or later (even in real mode), 80286 instructions on an 80286, and 8086 instructions on an 8088 or 8086 (where, for example, opcode 0Fh is POP CS).  Code is disassembled as 16-bit code (except at a stop in a 32-bit program, whose code is disassembled as 32-bit code; see [Loading DEBUG as a Driver](#loading-debug-as-a-driver)), so a 66h prefix makes operands 32-bit (eg, `EAX`, `PUSHAD`, or `MOVSD`), and a 67h prefix makes addresses 32-bit (eg, `[EBX+ECX*4+10]`); ESC opcodes (D8h-DFh) are 80387 instructions on any processor (eg, `FLD QWORD PTR [BX]` or `FSUB ST(1),ST`, with Intel's operand order), and a WAIT before one is displayed by itself (eg, FINIT is `WAIT` and then `FNINIT`); an effective address shows only the low 16 bits of the offset, and none is shown for an FS or GS override.  U displays 32 bytes by default, continuing from the last U, or from CS:IP.  An INT 2Bh that prints (eg, from the PRINTF macro) is followed by a tab, a semicolon, and its format string in quotes (with `\r`, `\n`, `\t`, or `\x`*nn* for each character that isn't printable), and the next instruction starts after the string.

	-U
	0E2F:0100 BE8100        MOV     SI,0081
	0E2F:0103 AC            LODSB
	0E2F:0104 3C20          CMP     AL,20
	0E2F:0106 74FB          JZ      0103

#### VC

> VC *number* [*number*...]  
> VC \*

Clears the listed traps (see [VT](#vt)), or with `*`, all of them.

#### VL

> VL [*vector*]

Lists the vectors that VT can trap, or only what belongs to one *vector* (hex, or decimal with a trailing period), with `*` before whatever it's trapping, and what each one is.  INT 13h and INT 21h get one line each, with `*` if any of their functions is trapped, and `VL 13` or `VL 21` lists those functions.  In real mode, only exceptions 00 and 04 reach the debugger, and the other exceptions occur only in protected mode.

	-VL
	  00:   Division error
	  02:   Nonmaskable interrupt
	  04:   Overflow error
	  05:   BOUND range exceeded
	  06:   Invalid opcode
	  07:   No coprocessor
	  08:   Double fault
	  09:   Coprocessor overrun
	  0A:   Invalid TSS
	  0B:   Segment not present
	  0C:   Stack fault
	* 0D:   General protection
	  0E:   Page fault
	* 13:   BIOS disk functions (see VL 13)
	  21:   DOS functions (see VL 21)
	-VL 13
	* 1302: BIOS disk reads
	  1303: BIOS disk writes

#### VT

> VT *number* [*number*...]

Traps what VL lists: an exception's vector (hex, or decimal with a trailing period; eg, `VT 0D` or `VT 13.`), so that it stops the debugger instead of being passed on (see [Exceptions and Faults](#exceptions-and-faults)), or a software interrupt's function (eg, `VT 1302`), so that each call is reported (see [Function Reports](#function-reports)).  A vector that has functions in the list selects all of them (eg, `VT 21` for all of INT 21h's functions, or `VT 13` for INT 13h's), and `VC` accepts the same numbers.

#### ? {#help}

> ?
> *letter*?

Lists the commands that are available, with the breakpoint, dump, edit, and vector commands (BC, BE, BL, BP, BR, and BW; D, DB, DW, DD, and the other D commands; E, EB, EW, and ED; and VC, VL, and VT) grouped into one line each (`B?`, `D?`, `E?`, and `V?`), followed by a line for [CTRL-A and CTRL-E](#ctrl-a-and-ctrl-e), or in program mode, `See HELP KEYS for a list of all line-editing keys`.  A command letter followed by `?` lists just the commands that start with it (eg, `D?` lists the dump commands, and `L?` in program mode lists L, LN, and LS).  A letter that isn't a command displays `?`.

#### CTRL-A and CTRL-E

In the driver, CTRL-A at an empty prompt displays the last command, as it was typed, and performs it again, so pressing CTRL-A repeatedly repeats a command (eg, T or P).  CTRL-E (or **Up Arrow**) displays the last command without performing it, in place of anything already typed, so that it can be changed first: BACKSPACE erases from its end, and **Enter** performs it (eg, to dump the next range of memory, or to set a breakpoint like the last one).  The last command is the last one typed at the debugger's own prompt, not an answer to a command's prompt (eg, a value for E or R), though both keys work at those prompts, too.

As a program, DEBUG uses DOS's [editing keys](#typing-commands), where CTRL-A moves the cursor left one word, and CTRL-E (or **Up Arrow**) recalls the last line, so press CTRL-E and then **Enter** to repeat a command.

#### CTRL-C

CTRL-C while a command is displaying something stops the command and returns to the prompt (eg, a long D, U, or [DI](#di), or a T or P with steps remaining).  In the driver, a BREAK does, too, even if the terminal has paused the output with XOFF, anything else typed since the command started is discarded, and while the system is running, CTRL-C stops it and displays the prompt, as usual.  As a program, DEBUG gets the CTRL-C from DOS, which displays `^C` first.

### Exceptions and Faults

An exception (eg, a divide error, or in protected mode, a general protection fault) is passed on to DOS, which ends the program (as it would without the debugger), unless VT traps its vector.  After a trapped exception, GT passes it on, since resuming would only run the instruction again (eg, a DIV, on an 80286 or later; an 8086 or 8088 reports the instruction after the DIV instead), while T, P, and G resume at CS:IP (eg, after changing IP with R).

A protected-mode fault that DOS can't handle (one outside the current program's own code, eg, in a driver or the operating system) would stop the machine, so the debugger stops for it first, whether or not VT traps it: G runs the instruction again (eg, after you fix the problem), and GT has the system report the fault and stop (`System halted`).  The debugger then keeps control, displaying the fault and `System halted`, and waits for CTRL-C (or BREAK) before displaying the registers and its prompt; G, P, and T then resume at CS:IP (eg, after you fix the problem), and GT keeps the system halted (the debugger displays the fault and `System halted` and waits again), so the debugger never gives up control.  Fixing the problem (eg, the register that the faulting instruction uses) is safer than skipping the code that faulted, which can leave the system in an inconsistent state.

### Function Reports

A software interrupt function that VT traps doesn't stop the machine: the driver displays a report on the terminal as each call is made, with values from the caller's registers (in hex), and the call then proceeds as usual.  Each report starts with `Vxxyy:`, where *xx* is the interrupt and *yy* is the function, as the messages for trapped exceptions do, with 00 for *yy*.

`VT 1302` and `VT 1303` report INT 13h's functions 02h and 03h, disk reads and writes, with the drive, the number of sectors, the cylinder, head, and sector, and the address of the buffer (eg, `V1302: Disk 00 reading 09 sectors at 0008:01:01 into 0D19:3300` or `V1303: Disk 00 writing 01 sectors at 0000:00:06 from 0A88:0010`).  In protected mode, the address is the one that BASIC-DOS gives the ROM, which isn't the program's own (eg, `0040:3AFE` for a diskette).

INT 21h's file functions are reported as shown below (eg, `V213D: DOS Open "A:\CONFIG.BD"`).  Names are in quotes, and an FCB's name is shown with its drive, unless that's the default drive (eg, `"A:FOO.TXT"`), for an extended FCB, too.  A name is empty if its address isn't valid, and a name that would reach column 68 is cut off, so that a report fits on one line.  Reports include the calls that BASIC-DOS itself makes (eg, opening a program to load it), which can repeat a name.  While any INT 21h function is trapped, every DOS call is slower, until VC clears the trap.

| Number | Report (values in hex) |
|--------|------------------------|
| 210F, 2110 | `FCB Open` or `FCB Close` *"name"* |
| 2111, 2112 | `FCB FindFirst` or `FCB FindNext` *"name"* |
| 2113, 2116 | `FCB Delete` or `FCB Create` *"name"* |
| 2114, 2115 | `FCB SeqRead` or `FCB SeqWrite` *"name"* `at` *block*`:`*record* `size` *recordsize* |
| 2117 | `FCB Rename` *"name"* `to` *"newname"* |
| 2121, 2122 | `FCB RandRead` or `FCB RandWrite` *"name"* `at` *record* `size` *recordsize* |
| 2123 | `FCB Size` *"name"* `size` *recordsize* |
| 2124 | `FCB SetRandom` *"name"* `at` *block*`:`*record* `size` *recordsize* |
| 2127, 2128 | `FCB BlockRead` or `FCB BlockWrite` *"name"* *count* `records at` *record* `size` *recordsize* |
| 2139, 213A, 213B | `DOS MkDir`, `DOS RmDir`, or `DOS ChDir` *"name"* |
| 213C | `DOS Create` *"name"* `attr` *attributes* |
| 213D, 2141 | `DOS Open` or `DOS Delete` *"name"* |
| 213E | `DOS Close #`*handle* |
| 213F, 2140 | `DOS Read` or `DOS Write #`*handle* *count* `bytes at` *segment*`:`*offset* |
| 2142 | `DOS Seek #`*handle* `to` *high*`:`*low* `from` *method* |
| 2143 | `DOS Attr` *AL* *"name"* `attr` *attributes* (AL is 0 to get them, and 1 to set them) |
| 2144 | `DOS IOCTL #`*handle* `func` *AL* *CX* *DX* |
| 214E | `DOS FindFirst` *"name"* `attr` *attributes* |
| 214F | `DOS FindNext` |
| 2156 | `DOS Rename` *"name"* `to` *"newname"* |
| 2157 | `DOS FileTime` *AL* `#`*handle* *CX* *DX* (AL is 0 to get the time and date, which CX and DX then don't hold, and 1 to set them) |

Each report shows the call as it's made, before DOS has acted on it, so it doesn't show the result, and values that DOS returns (eg, an FCB's file size) aren't known yet.

Interrupts are disabled while a report is sent, so a slow terminal can make the system lose clock ticks.

### Symbols {#symbols}

A symbol file holds the names and addresses of a program's public symbols.  MAPSYM (in **TOOLS\\BIN** on the hard disk) makes one from the map file that LINK writes (eg, `LINK SLEEP,,SLEEP/MAP;` and then `MAPSYM SLEEP` make SLEEP.SYM), and the BASIC-DOS build makes one for every program, driver, and library it links, next to the binary in its OBJ folder (eg, **SRC\\UTIL\\MISC\\OBJ\\FIND.SYM** on the hard disk).  The hard disk and the [DEBUG release diskette](/disks/release/) (BASICDOS-1440K-DEBUG) also have each one beside its binary (eg, **BD\\BIN\\FIND.SYM**); the other release diskettes have none, and [SYS](../sys/) doesn't copy them to another drive.  Every symbol file on those two disks is hidden, and they're the last entries of their directories: [DIR](../../disk/#dir) lists them only with `/A`, and a wildcard doesn't match them (eg, `COPY *.*`), but a program can open one by name, as DEBUG does, and one that a build replaces is no longer hidden.  MAPSYM32 (also in **TOOLS\\BIN**) makes one from a map that LINK386 writes for a 32-bit program.

When DEBUG loads a program (`DEBUG` *program*, or [L](#l)), it also loads the program's symbol file, if there is one: the file with the program's path and name and the extension SYM, of less than 64K.  The file is loaded at the top of the program's memory, which is freed when the program ends.  As a driver, DEBUG does the same for everything that DOS loads after it, since DOS tells the driver about each file it loads, where each part of it is, and when its memory is freed:

- Every program, whatever loads it, and every library (DLL) that a program uses; a program's file is freed when it ends, and a library's when the last program that uses it ends.
- Each driver on a DEVICE= line after DEBUG's own, and any driver that's loaded later (eg, TCP.SYS, the first time `TCP:` is used).
- BASIC-DOS itself, once every DEVICE= driver is loaded: BASDOS.SYM (or BASDOS32.SYM, with the 80386 kernel) and BASDEV.SYM, which are in the root of the boot drive, beside the system files.  BASDEV.SYM has a map for each built-in driver (eg, `VKDDEV` and `FDDDEV`), whose segment is `DEV`, as a DEVICE= driver's is (eg, `VDISK!DEV`); DEBUG removes the maps of the ones that aren't in memory (eg, `HDDDEV` on a machine with no hard disk, or `X86DEV` on an 80386), so LM doesn't list them.  Together, the two files take about 26K of memory.

So at any stop, the symbols of everything in memory that has a file are there (up to 16 files); with the driver installed, every load looks for one more file.  Then:

- A line with a symbol's name (eg, `SLEEP!main:`) precedes the instruction at the symbol's address, wherever instructions are displayed (U, T, P, R, and at each stop).
- [LM](#lm) *map* lists a program's symbols and their addresses.
- [LN](#ln) displays the nearest symbol at or below an address.
- A symbol's name is an *address*, to which numbers and register names can be added or subtracted, as with an offset (eg, `U main`, `BP SLEEP!main+2`, or `DB heap L 10`).

A symbol's name is [*map*!]*name*, where *map* is the name that [LM](#lm) displays (the program's).  Names contain letters, digits, and `_`, `?`, `@`, and `$`, and case doesn't matter.  A name that could be a hex number or a 16-bit register (eg, `ADD` or `AX`) is taken as one unless it follows *map*`!`, and without *map*, the first file with the name is used, in LM's order.  Up to 32 characters of a name are compared and displayed.

In real mode, every segment of the program has an address.  In protected mode, each segment has a selector of its own: DOS tells the driver about every segment of an NE program or library, so the driver has all of their addresses, but DEBUG as a program knows only the segment with the program's entry point (which is all of a COM program), so only that segment's symbols have addresses.

A 32-bit program's segments are the parts of its own 4Gb address space, so their symbols are linear addresses there (eg, `%000102E5`), whether the file stores them as 16-bit or 32-bit values (MAPSYM32 uses 32 bits only in a segment with a symbol above 64K).  They apply only while DEBUG is stopped in that program's 32-bit code, where a name is looked for only in that program's file (and other programs' symbols aren't displayed).  DEBUG as a program uses them the same way, for the 32-bit program it loads.

### Ring 3 {#ring-3}

In protected mode, DEBUG.COM run from the prompt runs at ring 3, as other programs do (unless CONFIG.BD has [RING](../../../cfg/#ring)=0), and so does the program it loads, so it can't use the CPU driver, and it has fewer commands than the driver: it can write only memory that a ring 3 program can (eg, the program's own memory, including its code, but not DOS's, the drivers', or the BIOS data area), though it can also read any selector in the GDT whose memory is below 1Mb (eg, `D 40:0`), R displays the registers as it does in real mode (with no system registers, or segment bases and limits), [LN](#ln) and [K](#k) display addresses without their linear addresses or the names of their memory, and there's no GT, I, O, VC, VL, or VT (a ring 3 program can't use I/O ports), and no `&`, `#`, `%`, or `%%` addresses (except in a [32-bit program](#running-debug-as-a-program), whose addresses are all linear ones).  T steps over an INT instruction, as P does, since the INT's handler runs at ring 0.  The driver has none of these limits, and can debug ring 3 programs, too.

Source: [dbgdev.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/dd/dbg/dbgdev.asm), [dbgvec.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/dd/dbg/dbgvec.asm), [dbgdis.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/dd/dbg/dbgdis.asm), [dbgcmd.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/dd/dbg/dbgcmd.asm), [dbgmap.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/dd/dbg/dbgmap.asm), [dbgsym.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/dd/dbg/dbgsym.asm), [dbginit.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/dd/dbg/dbginit.asm), and [dbgr3.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/dd/dbg/dbgr3.asm)

{% include footer.html prev="COMP:../comp/" next="DISKCOPY:../diskcopy/" %}
