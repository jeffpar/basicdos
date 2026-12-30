The diskette's **BDCONF** starts only **SM.EXE**, the BASIC-DOS Session Manager (a work in progress), as its SHELL, with **DONKEY.BAS** on its command line, which SM starts right away, with the keyboard (press the space bar to play).  SM switches the {% if include.hw == "at" %}EGA to its 640x350 graphics mode (or a VGA to its 640x480 mode){% else %}VGA to its 640x480 graphics mode (or an EGA to its 640x350 mode){% endif %} and divides the screen into four quadrants: the programs you can run (top left), the ones that are running (top right), and the consoles of the two sessions you started or selected last, with the latest one, which has the keyboard, on the left (its text, and what BASIC programs draw in SCREEN 1).

Click the screen to capture the mouse (and press **Esc** to release it), and then click a program to start it in a new session, or a running program, or either console, to select its session.  **SHIFT-TAB** selects the next session, and after the last one, SM itself, whose lists you can then use with the arrow keys, **Tab**, and **Enter**.  Programs that aren't shown keep running.  When a BASIC program ends, press any key to close its session; **COMMAND** starts a BASIC-DOS prompt, whose session ends when you type **EXIT**.  (SM itself ignores **Esc** here, since it's the SHELL, and its exit would close its session.)

{{ include.options }}

### **BDCONF** from the BASIC-DOS Session Manager Demo Diskette

```
{% include_relative BDCONF %}
```
{% include listings.html %}
