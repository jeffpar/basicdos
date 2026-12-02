---
layout: sheet
title: BASIC-DOS Keyboard Commands
permalink: /docs/bdman/cmd/device/keyboard/
---

{% include header.html %}

Keyboard commands include:

- [KEY](#key)

To read keys from a BASIC program, use the [INKEY$](../../basic/func/#inkey) function.  For a summary of the keys used to edit commands, see [Typing Commands](../../../intro/#typing-commands) or type [HELP KEYS](../../external/help/).

To read a line from the keyboard, use the [INPUT](../../basic/#input) or [LINE INPUT](../../basic/#line-input) statement.

### KEY

> KEY ON\|OFF  
> KEY *n*,*string*  
> KEY(*n*) ON\|OFF\|STOP

KEY ON and KEY OFF are accepted for compatibility with Microsoft BASIC, but do nothing, since BASIC-DOS doesn't display function keys.

In Microsoft BASIC, KEY *n*,*string* makes function key *n* (1-10) type the *string*.  BASIC-DOS accepts it, too (a key number other than 1-10 is an "Illegal function call"), but doesn't assign strings to the function keys: they always return their key codes (eg, F1 is CHR$(0)+CHR$(59) for [INKEY$](../../basic/func/#inkey)), as they do in Microsoft BASIC after KEY *n*,"" (which is how programs like COMM.BAS free the function keys for their own use).  KEY *n*,*string* isn't available on low memory systems (see [Low Memory](../../../lang/#low-memory)).

KEY(*n*) ON traps key *n* for [ON KEY(*n*) GOSUB](../../basic/#on-key): keys 1-10 are F1-F10, 11-14 are the Up, Left, Right, and Down cursor keys, and 15-20 are keys that a program defines with KEY *n*,CHR$(*states*)+CHR$(*scan*), where *scan* is the key's scan code (eg, 1 for ESC) and *states* is 0 for none, or the sum of 1 (either SHIFT key; 2 or 3 is the same), 4 (CTRL), and 8 (ALT); other state bits (eg, 20h for NUM LOCK or 40h for CAPS LOCK) are ignored, and the key must be pressed with exactly those states.  A trapped key never reaches the program (eg, INKEY$ doesn't return it).  KEY(*n*) OFF stops trapping it (and forgets a press that the handler hasn't seen yet), and KEY(*n*) STOP traps it, but waits for KEY(*n*) ON to call the handler.  On a serial console, only keys that the terminal sends as escape sequences (the function and cursor keys) and that need no states can be trapped.

	10 KEY 15,CHR$(0)+CHR$(1) : ON KEY(15) GOSUB 100 : KEY(15) ON

{% include footer.html prev="Clock Commands:../clock/" next="Mouse Commands:../mouse/" %}
