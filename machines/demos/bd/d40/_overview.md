The BASIC-DOS 40-Column Demo diskette's **CONFIG.BD** defines two 40-column consoles side by side, each running its own copy of COMMAND.COM.  The left console runs HELLO.BAT, a batch file that displays a colorful greeting, while the right console runs DIR, which lists the diskette's root directory, and then waits at a prompt for your next command.

Both consoles are configured with borders, and a double-wide border indicates which console has keyboard focus.  Use **SHIFT-TAB** to toggle focus.

{{ include.options }}

### **CONFIG.BD** from the BASIC-DOS 40-Column Demo Diskette

```
{% include_relative CONFIG.BD %}
```
{% include listings.html %}
