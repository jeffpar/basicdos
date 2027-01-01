---
layout: sheet
title: BASIC-DOS Mouse Commands
permalink: /docs/bdman/cmd/device/mouse/
---

{% include header.html %}

Mouse commands include:

- [MOUSE](#mouse)

along with the [MOUSE](#mouse-function) function, which returns mouse events, the mouse position, and the mouse buttons.

BASIC-DOS supports a PS/2 mouse through the BIOS, or a Microsoft-compatible serial mouse on any COM port.  At boot, the MOUSE driver tries PS/2 first and then each COM port; if no mouse responds, the driver isn't loaded (and uses no memory).  A serial mouse's port can't be used for anything else (eg, `OPEN "COM1:9600"` fails) unless BDSYS has a [SKIP=MOUSE](../../../cfg/#skip) line.  Most of the [BASIC-DOS Demos](/machines/demos/) machines have a serial mouse on COM1 (try PAINT, or double-click on a point in MBROT to zoom in on it, eg, on the [Single Screen](/machines/demos/bd/s80/at/) demo), while the DeskPro 386/20e uses its PS/2 mouse.  The mouse pointer is drawn in MDA and CGA modes, and in the EGA's 640x350 and the VGA's 640x480 modes (which programs like the session manager use): in text modes, it inverts the colors of a character cell, and in graphics modes (SCREEN 1 and 2, and those two), it's a small arrow.

### MOUSE

> MOUSE ON\|OFF

MOUSE ON resets the mouse, discards any pending events, and displays the mouse pointer (in the center of the screen).  MOUSE OFF resets the mouse, hides the pointer, and turns the mouse off until a program uses it again (as does the end of a program that used MOUSE ON), which in PCjs also releases the browser's pointer.  Like MSBASIC's PEN ON, MOUSE ON does nothing if there's no mouse, and the MOUSE function returns only zeros unless MOUSE ON has found a mouse (so also before MOUSE ON and after MOUSE OFF).

When a BAS program ends, the mouse is turned off if it was turned on.  SCREEN and WIDTH keep the pointer displayed (in the new mode).

So that graphics statements (eg, GET and PAINT) never see the pointer or draw over it, each one hides it, but only if it's near what the statement draws or reads: CIRCLE hides it if it's within the circle's radius (across or down) of the center, and PAINT if the fill reaches the rows that it's on.  Either way, it stays as it is (and doesn't move) until the next MOUSE function, so a program that draws in a loop should use the MOUSE function in that loop, too (as [PAINT.BAS](/machines/demos/bd/mouse/at/) does).  Text that's printed or scrolled over the pointer is preserved when the pointer moves.

### MOUSE Function {#mouse-function}

> MOUSE(*n*)

Like MSBASIC's PEN function, *n* (0-5) selects the value to return:

| *n* | Value |
|-----|-------|
| 0 | The next button event: 0 if none, 1 = left button pressed, 2 = left button released, 3 = right button pressed, or 4 = right button released |
| 1 | The x position of the event last returned by MOUSE(0) |
| 2 | The y position of the event last returned by MOUSE(0) |
| 3 | The current x position |
| 4 | The current y position |
| 5 | The current buttons: 1 = left, 2 = right, 3 = both |

Positions are pixels in graphics modes (eg, 0-319 and 0-199 in SCREEN 1), or a column and row (starting at 1, like LOCATE) in text modes.  Up to 8 button events are saved until they're read.  For example, this program draws a point wherever the left button is pressed, and ends when the right button is pressed:

	SCREEN 1:MOUSE ON
	10 E = MOUSE(0)
	IF E = 1 THEN PSET (MOUSE(1),MOUSE(2))
	IF E <> 3 THEN GOTO 10

{% include footer.html prev="Keyboard Commands:../keyboard/" next="Screen Commands:../screen/" %}
