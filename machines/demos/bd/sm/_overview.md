The diskette's **CONFIG.BD** starts only **SM.EXE**, the BASIC-DOS Session Manager (a work in progress), as its SHELL, with **DONKEY.BAS** on its command line, which SM starts in the first room, with the keyboard (press the space bar to play, and **SHIFT-TAB** to return to SM); every other room starts out empty.  Click an empty room to draft a new one: pick one of the three programs offered (BASIC programs, or **COMMAND**, which starts a BASIC-DOS prompt), and it starts in a new session, in that room.  When a BASIC program ends, press any key to close its session, which empties the room (in a **COMMAND** room, type **EXIT**).  SM switches the {% if include.hw == "at" %}EGA to its 640x350 graphics mode (or a VGA to its 640x480 mode){% else %}VGA to its 640x480 graphics mode (or an EGA to its 640x350 mode){% endif %} and draws the system as the blueprint of a house, with each session in a room and SM's own session in the Entrance Hall.  Click a room (or select it with the arrow keys and press **Enter**) to show its console in the window at the top right (its text, and what BASIC programs draw in SCREEN 1) and type in its session (programs in the other rooms keep running); press **SHIFT-TAB** to return to SM{% if include.hw == "at" %} (with a VGA, another **SHIFT-TAB** switches the screen to the next console, but nothing can hide an EGA's graphics screen, so here SM keeps it){% else %}, and again to switch the screen to the next console{% endif %}.  Click the screen to capture the mouse, and press **Esc** to release it (SM itself ignores **Esc** here, since it's the SHELL, and its exit would close its session).

{{ include.options }}

### **CONFIG.BD** from the BASIC-DOS Session Manager Demo Diskette

```
{% include_relative CONFIG.BD %}
```
{% include listings.html %}
