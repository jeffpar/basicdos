The hard disk's CONFIG.BD (below) has a startup menu for the debugger, after the console layout's and before networking's; its default is `No debugger`, so type the number of `Install debugger on COM2` and press **Enter**.  That choice's `DEVICE=` line loads `DEBUG.COM` (in the **BD\\BIN** directory) before any other driver, independently of BASDEV.  It opens and exclusively claims COM2; subsequent attempts to open that port fail.

Since the debugger is installed first, the system reports every driver, program, and library that's loaded after it, and the debugger loads each one's [symbol file](/docs/bdman/cmd/external/debug/#symbols) from the same directory (the hard disk has one for every binary, hidden and last in each directory).  `LM` lists the loaded modules and their segments, `LN` displays the nearest symbol at or below an address, and any address can be a symbol (eg, `U COMMAND!cmdDir`).

Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** (or BREAK).  The local machine stops and the terminal displays the interrupted registers, the current instruction, and a `-` prompt.  Type `?` for help, `R` to display registers, `U` to disassemble, `T` to single-step, `P` to step over a call, or `G` to resume the local session.  Breakpoints and any other INT 1 or INT 3 also enter the debugger.

Memory dumps use SYMDEB's segmented addresses, uppercase hex, groups of eight bytes, and an ASCII column.  All numbers are hexadecimal:

- `D 0:400 L 80` displays 128 bytes of BIOS data.
- `D CS:0 L 40` displays 64 bytes at the interrupted code segment.
- `D B800:0 FF` displays the first 256 bytes of color display memory.
- `D` continues the preceding dump for another 128 bytes.

Other commands, as in DEBUG and SYMDEB:

- `U CS:IP` disassembles 32 bytes of 8086 instructions; `U` continues.
- `BP1 1234:0100` sets breakpoint 1 of 9 (without the number, BP picks a free one), `BL` lists them, and `BC 1` (or `BC *`) clears them.
- `G 0123:0456` resumes with a temporary breakpoint (breakpoint 0, which stays set until execution stops there); a breakpoint at CS:IP is stepped past first.
- `T 5` executes 5 instructions, displaying each next instruction (`TR 5` displays the registers, too); a memory operand's address follows the instruction at CS:IP (eg, `; EA = 0070:0123`).
- `P` steps like `T`, but runs a CALL, INT, LOOP, or REP string instruction to completion (with the temporary breakpoint after it).
- `E DS:200 41 42 "text"` stores bytes; `E DS:200` prompts for each byte.
- `R AX 1234` changes AX; `R CS`, `R IP`, and even `R SS` and `R SP` work (prompting if no value is given), and `R F` prompts for flag names such as `CY ZR`.

Breakpoints use INT 3, so they work only in RAM.  While stopped, interrupts and the scheduler are suspended; `G` restores the interrupted state.  XON/XOFF and optional RTS/CTS are honored by the polling serial output.  Ordinary characters typed while running are ignored.

The resident driver uses local string and hex formatting with polling serial I/O.  The kernel's public `SPRINTF` and `ITOA` utilities enable interrupts and enter through the DOS dispatcher, so they are unsafe when the debugger has stopped inside DOS or an IRQ handler.  This deliberately duplicates a small amount of formatting code to keep inspection independent of the suspended kernel.  A selectable kernel formatter would first need a reentrant entry point that keeps interrupts disabled.  Only initialization calls DOS.

The hard disk's **TESTS\\MISC** directory has DBGTESTS.  Run `C:\TESTS\MISC\DBGTESTS` on the local console to check that COM2 is reserved and registers and flags survive INT 3; resume with `G` at each of its two stops.  The local console should report `DBGTESTS passed`.

A successful build (`./mkdos.sh` or `./mk.sh`, with or without `debug`) updates the hard disk's image automatically (if PCJS is set; see gulpfile.js).  DEBUG kernel builds provide runtime assertions; the driver also works with release builds.  If the full DEBUG build reaches MASM's symbol-space limit in the command shell, the kernel and driver can still be built separately and used with the release shell.

{{ include.options }}

### **CONFIG.BD** from the BASICDOS-20MB Hard Disk

```
{% include_relative CONFIG.BD %}
```
{% include listings.html %}
