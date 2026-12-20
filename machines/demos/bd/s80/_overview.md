The BASIC-DOS Single Screen Demo diskette's **CONFIG.BD** doesn't define any consoles, so BASIC-DOS creates a single 80-column, 25-row console, running COMMAND.COM, which runs **HELLO.BAT** to display a colorful greeting.  Type **HELP** for a list of commands, **DIR** to list the files on the diskette, and **PRIMES.BAS** to run the BASIC version of PRIMES.

The machines also have a serial mouse on COM1, which the MOUSE driver finds at boot.  Type **PAINT** to draw with it: click the screen to capture the mouse, hold the left button down to draw, and press **Esc** twice to exit (see [PAINT](/src/demos/paint/) for more).

{{ include.options }}

### BASIC Samples

The machines have release Disk 2 in drive B:, whose **BD\\SAMPLES** directory has text copies of the BASIC samples from the PC DOS 1.00 diskette, such as DONKEY.BAS; BASIC-DOS can run those (eg, `B:\BD\SAMPLES\DONKEY` or `B:\BD\SAMPLES\CIRCLE`), although not all of them run yet.  To try DONKEY, type `B:\BD\SAMPLES\DONKEY`, press the space bar to switch lanes, and press ESC to exit.  When DONKEY ends, BASIC-DOS restores the original display mode.  See the DONKEY.BAS checklist in the [Project Status](/#basic-samples) for what was needed to run it.  BASIC-DOS can also load the originals on the PC DOS 1.00 diskette (from the machine's diskette list), which are in the *tokenized* format that IBM BASIC saves.

For comparison, **MSBASIC** (built from Microsoft's GW-BASIC sources) is on the BASIC-DOS Tests diskette, in its **TOOLS** directory, so you can load that diskette in drive B: and type `B:\TOOLS\MSBASIC` to run BASIC the conventional way, and then type `SYSTEM` to return to BASIC-DOS.

**DONKEY.BAS**, the game that Bill Gates and Neil Konzen wrote for the IBM PC in 1981, was the first BASIC sample from the PC DOS 1.00 diskette that BASIC-DOS was able to load and run to completion.  BASIC-DOS doesn't interpret BASIC at all: it compiles each program into native 8086 code before running it, and its graphics statements write directly to video memory, so it runs them with better overall performance than BASICA, GW-BASIC, and other more conventional BASIC interpreters (see [Performance](/machines/demos/preview/part6/)).  BASIC programs are also just another kind of command, run directly from the DOS prompt, alongside COM, EXE, and BAT files.

### **CONFIG.BD** from the BASIC-DOS Single Screen Demo Diskette

```
{% include_relative CONFIG.BD %}
```
{% include listings.html %}
