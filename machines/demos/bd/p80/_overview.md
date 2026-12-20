The BASIC-DOS Multi-Page Demo diskette's **CONFIG.BD** defines three full-screen 80-column consoles, each running its own copy of COMMAND.COM: HELLO.BAT in the first, PIPES.BAT in the second, and PRIMES.BAS in the third.

Consoles fill the screen from the top left corner, so once the first console fills the screen, the next one is placed on the next page of video memory, and so on (BASIC-DOS uses four pages on a color adapter, while a monochrome adapter has only one, so on the [IBM PC](../pc/)'s Monochrome Display, the other consoles get virtual pages in system memory instead).  Only the page of the console with keyboard focus is displayed, but every console keeps running, wherever its page is.  Use **SHIFT-TAB** to move focus to the next console and display its page.

{{ include.options }}

### **CONFIG.BD** from the BASIC-DOS Multi-Page Demo Diskette

```
{% include_relative CONFIG.BD %}
```
{% include listings.html %}
