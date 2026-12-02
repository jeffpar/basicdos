---
layout: sheet
title: BASIC-DOS Clock Commands
permalink: /docs/bdman/cmd/device/clock/
---

{% include header.html %}

Clock commands include:

- [DATE](#date)
- [TIME](#time)
- [TIMER](#timer)

The [DATE$](../../basic/func/#date) and [TIME$](../../basic/func/#time) functions return the current date and time as strings.

### DATE

> DATE [*date*] [/P]

Sets the system date to *date* and then displays it, or without a *date*, displays the current date; /P displays the current date and then prompts for a new one (press Enter to keep it).  A PC or PC XT, which has no real-time clock, prompts for the date and time at startup, unless it's running in PCjs, which supplies them (see [COMMAND](../../external/command/#startup-commands)).

The date must be entered as M-D-Y or M/D/Y, where M is 1-12, D is 1-31, and Y is 0-99 or 1980-2099.  If D or Y are omitted, current values are assumed.

	DATE 10-5-26
	Current date is Mon 10-05-2026

### TIME

> TIME [*time*] [/D] [/P]

Sets the system time to *time* and then displays it, or without a *time*, displays the current time; /P displays the current time and then prompts for a new one (press Enter to keep it).  /D displays only the time elapsed since TIME last displayed the time (or since midnight, if TIME hasn't been used).

The time must be entered as H:M:S.D, where H is 0-23, M is 0-59, S is 0-59, and D is 0-99 (hundredths of a second).  If M, S, or D are omitted, zeros are assumed.

	TIME 13:30
	Current time is 13:30:00.00

### TIMER

> TIMER ON\|OFF\|STOP

TIMER ON starts counting the seconds of [ON TIMER(*seconds*) GOSUB](../../basic/#on-key), which then calls its handler each time they pass (counting starts again when the handler is set, too), TIMER OFF stops counting, and TIMER STOP keeps counting, but waits for TIMER ON to call the handler.  TIMER is also a function, which returns the number of seconds since midnight (see [TIMER](../../basic/func/#timer)).

{% include footer.html prev="Device Commands:../" next="Keyboard Commands:../keyboard/" %}
