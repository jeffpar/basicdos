The diskette's **BDSYS** starts only **SM.EXE**, the BASIC-DOS Session Manager, as its SHELL.  It works like the Program Selector of OS/2 1.0: one list has the programs you can start (a BASIC-DOS prompt, and every BASIC program on both diskettes), and the other has the ones that are loaded, with details about the one you highlight.

Use the arrow keys (or **Tab**) to move the cursor, or type the start of a program's name to find it (without pausing for more than half a second), and press **Enter**.  The program starts in a new session and has the entire screen, until you press **Ctrl-Esc** to return to the Session Manager; the program keeps running, and pressing **Enter** again returns to it.  Only one program at a time can use graphics, so if you start a second one (eg, **CIRCLE**, while **DONKEY** is running), the Session Manager returns when that program needs the screen, and lists it as `[Blocked]` until the first one ends.

**Shift-Tab** switches from one session's screen to the next, including the Session Manager's (Windows keeps **Ctrl-Esc** for its Start menu, so use **Shift-Tab** there).  For example, start **DONKEY**, press **Ctrl-Esc**, start **PIECHART** or any other program, and then switch between them.

When a BASIC program ends, press any key to close its session; **COMMAND** starts a prompt, whose session ends when you type **EXIT**.  **F1** displays a summary of the keys.  (SM itself ignores **Esc** here, since it's the SHELL, and its exit would close its session.)

{{ include.options }}

### **BDSYS** from the BASIC-DOS Session Manager Demo Diskette

```
{% include_relative BDSYS %}
```
{% include listings.html %}
