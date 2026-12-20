Each machine boots the BASIC-DOS Networking Demo diskette, with release Disk 2 in drive B:, and then connects its network drive (D:) to the WORK share on the network's server.  Both machines are on the same network, whose server is this page, so a file that one machine saves on drive D: is there for the other one, too.  The WORK share keeps its files in your browser, so they're still there the next time you open this page (or any other page of this site with a network).  See the [Networking](/machines/demos/bd/net/{{ include.hw }}/) demo for everything else the network can do.

{{ include.options }}

### Things to Try on Both Machines

- **Save a file on one machine**: `DIR C: > D:LIST.TXT` on the machine on the left saves a listing of its hard disk on D:, and `TYPE D:LIST.TXT` on the machine on the right displays it
- **Run a program from the other machine**: `COPY B:\BD\DEMOS\HELLO.BAT D:` on one machine copies a batch file to D:, and `D:HELLO` runs it on the other
- **Share a BASIC program**: `SAVE "D:MINE"` on one machine saves the program you've written, and `LOAD "D:MINE"` and `RUN` run it on the other
- **Compare statistics**: `NET STAT` on each machine prints its network settings (each has its own address) and counts of what each layer (eg, IP and TCP) has received, sent, and found errors in
- **Play BROGUE together**: `B:\BD\DEMOS\BROGUE /M:BASICDOS.COM` on both machines puts both players on the same map, where each one sees the other as a number (see [Playing BROGUE](/docs/bdman/intro/#playing-brogue))

### **CONFIG.BD** from the BASIC-DOS Networking Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-NET"] }}
```
{% include listings.html %}
