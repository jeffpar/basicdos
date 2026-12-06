The BASIC-DOS Networking diskette has the programs and drivers that the other demo diskettes leave out: [FETCH](/docs/bdman/cmd/external/fetch/), which displays a web page (or saves a copy of one), [WEB](/docs/bdman/cmd/external/web/), which browses web pages as text, [FTP](/docs/bdman/cmd/external/ftp/), which gets files from an FTP server, [TERM](/docs/bdman/cmd/external/term/), a terminal program for the modem, and TCP.SYS and NE2000.SYS, the drivers they use (in **EXT\SYS**).  The first program that opens a `TCP:` connection loads TCP.SYS, which uses the NE2000 network adapter if the machine has one (CONFIG.SYS loads its driver, NE2000.SYS, which isn't installed on a machine without one), or else the modem on COM2, which it dials (555-0100) whenever a connection is open.

{% if include.hw == "pc" or include.hw == "xt" %}On this machine, which has no network adapter, connections use the modem: watch for the pause while it dials.{% else %}On this machine, connections use its NE2000, which is much faster than the modem (although CLAUDE still uses the modem).{% endif %}{% if include.hw != "pc" %}  It also has a hard disk, so BASIC-DOS starts on drive C:, with the hard disk's folders in its PATH$, including **C:\DEMOS**, which has [CLAUDE](/docs/bdman/cmd/external/claude/), and **C:\TOOLS\BIN**, which has some vintage DOS tools (eg, ARC and PKZIP){% if include.hw == "at" %}; that's also why this PC AT runs BASIC-DOS in real mode, where such programs run{% endif %}.{% endif %}

### Things to Try on the Network

- **Browse the web as it was**: `WEB /D:1996-12-01 www.microsoft.com` displays Microsoft's home page as it was in 1996, and `WEB yahoo.com` displays Yahoo's from around 1998, the network's default date; press **Enter** for the next screen, `-` for the previous one, type a link's number (eg, `12`) to follow it, `B` to go back, or `Q` to quit
- **Fetch a page**: `FETCH basicdos.com/LICENSE.txt` displays a page from this site, and `FETCH basicdos.com/LICENSE.txt > LICENSE.TXT` saves a copy of it
- **Get a file by FTP**: `FTP ftp.bitsavers.org` connects to the network's FTP server, whose files are [bitsavers.org](https://bitsavers.org/)'s archive of old computer software and documentation; press **Enter** to log in as anonymous, and then `cd /bits/IBM/PC/SCRIPT_PC_1.00` and `dir` list a folder's files{% if include.hw == "pc" %} (which the diskette has no room for){% else %}, `get 1502413.ZIP` copies one to the hard disk{% endif %}, and `quit` ends FTP
- **Call a bulletin board**: `TERM` connects you to the modem on COM2, which can dial hosts on the Internet: type `ATDT telehack.com` for Telehack, a re-creation of the 1980s ARPANET and Usenet, or `ATDT vert.synchro.net` for Vertrauen, Synchronet's home BBS; **CTRL-]** ends TERM and hangs up
{% if include.hw != "pc" %}- **Ask Claude**: `CLAUDE who designed the IBM PC` asks Claude a question (using your own Claude API key, which the page asks for the first time)
{% endif %}- **Write your own**: a BASIC program can open a connection to any host and port as a file (eg, `OPEN "TCP:basicdos.com:80" AS #1`); see FETCH.BAS and WEB.BAS in **EXT\BAS** for examples

The network is this page: its name server finds every host name, and its web server answers requests for this site's host names (basicdos.com and www.basicdos.com) with this site's pages, and for any other host's pages with the [Internet Archive](https://web.archive.org/)'s capture of that page nearest the date that WEB asks for (`/D:`*date*), or else 1998.  See [The Network](/docs/bdman/cmd/external/fetch/#the-network) for how it works, and how to connect the same network to a machine in pc.js.

### **CONFIG.SYS** from the BASIC-DOS Networking Diskette

```
{% include_relative CONFIG.SYS %}
```
