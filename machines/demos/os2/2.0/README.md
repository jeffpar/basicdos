---
layout: page
title: Microsoft OS/2 2.0 (Pre-Release) on a COMPAQ DeskPro 386
permalink: /machines/demos/os2/2.0/
redirect_from: /demos/os2/2.0/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-vga-4mb.json
    debugger: available
    drives: '[{name:"OS/2 2.0 Pre-Release (47Mb)",type:5,path:"/disks/historical/os2/2.0/pr2/MSOS2-2.0-PR2-47MB.json"},{name:"68Mb Hard Disk",type:4}]'
---

The machine below is a COMPAQ DeskPro 386 with a 16Mhz 80386, 4Mb of memory (640K of conventional memory, 384K of "COMPAQ Built-in Memory" used for ROM Relocation and CEMM, and 3Mb of extended memory), a VGA Color Display, a 1.2Mb and a 1.44Mb diskette drive, a 47Mb hard disk, an empty 68Mb hard disk, and a serial mouse on COM1.  The hard disk contains Microsoft's second pre-release of OS/2 2.0 (revision 6.78, May 1990), which is running below to help us make some comparisons between BASIC-DOS and OS/2 2.0 capabilities.

While [BASIC-DOS](/machines/demos/bd/hd/386/) has no graphical user interface (yet), it does have the ability to run 16-bit and 32-bit protected-mode programs, as well as DOS programs in V86-mode.  Take a look at the `SDK` folder in [BASIC-DOS on a COMPAQ DeskPro 386](/machines/demos/bd/hd/386/) for some examples.

{% include machine.html id="deskpro386" %}

OS/2 boots from the hard disk into Presentation Manager, whose Desktop Manager can start OS/2 sessions and DOS sessions, in a window or full screen; type `ver` in either kind of session to display "The Operating System/2 Version is 2.00".  Click the screen to capture the mouse, and press **Esc** to release it.

This pre-release came before IBM took over OS/2 2.0's development and added the Workplace Shell, so its desktop looks much like OS/2 1.2's, but it requires an 80386: it uses paging, runs 32-bit programs (built with the SDK's CL386 and LINK386), and runs each DOS session in its own V86 machine.

To compare the two systems, the hard disk has a `C:\TOOLS` folder laid out like the one on the [BASIC-DOS](/machines/demos/bd/hd/386/) hard disk, with the SDK's build tools (CL386, LINK386, NMAKE, etc) in `C:\TOOLS\BIN`, which **CONFIG.SYS** adds to the PATH, and the 386 compiler's include files and libraries in `C:\TOOLS\INC32` and `C:\TOOLS\LIB32`.  `make make386` builds the 32-bit versions of the HELLO and SUCKS demos in `C:\TOOLS\DEMOS` and of BDC (the BASIC-DOS C compiler) in `C:\TOOLS\BDC`, in each folder's `BIN32` subfolder, and `make` alone does the same (MAKE.CMD in `C:\TOOLS\BIN` runs NMAKE with MAKE386 if no makefile is named); for example, in an OS/2 Window, type `cd \tools\demos\hello`, then `make`, and then `bin32\hello`.

### Installation Diskettes

These are the SDK's nine OS/2 2.0 installation diskettes, which you can also load from the diskette list (under "MS OS/2 SDK 2.00 (Pre-Release 2)").

#### Directory of MS OS/2 SDK 2.00 PR2 (INSTALL)

```
 Volume in drive A is OS2 INSTALL
 Directory of A:\

ABIOS    SYS       228   6-01-90  12:00p
ANSICALL DL@       319   6-01-90  12:00p
BKSCALLS DL@       262   6-01-90  12:00p
BMSCALLS DL@       287   6-01-90  12:00p
BVHINIT  DL@      9083   6-01-90  12:00p
BVSCALLS DL@       346   6-01-90  12:00p
CLOCK01  SY@      2597   6-01-90  12:00p
CLOCK02  SY@      2777   6-01-90  12:00p
COUNTRY  SY@      9232   6-01-90  12:00p
DISK01   SY@     25783   6-01-90  12:00p
DISK02   SY@     28028   6-01-90  12:00p
DOSCALL1 DL@     38678   6-01-90  12:00p
F80000   BIO      9728   6-01-90  12:00p
F80100   BIO      9216   6-01-90  12:00p
F80200   BIO     10752   6-01-90  12:00p
F80402   BIO      1536   6-01-90  12:00p
F80600   BIO      9728   6-01-90  12:00p
F80700   BIO      1536   6-01-90  12:00p
F80701   BIO      1536   6-01-90  12:00p
F80702   BIO      1536   6-01-90  12:00p
F80703   BIO      1536   6-01-90  12:00p
F80704   BIO      1024   6-01-90  12:00p
F80902   BIO      1536   6-01-90  12:00p
F80A00   BIO      1536   6-01-90  12:00p
F80A01   BIO      1536   6-01-90  12:00p
F80A02   BIO      1024   6-01-90  12:00p
F80B00   BIO      1024   6-01-90  12:00p
F80C00   BIO      1024   6-01-90  12:00p
F80D00   BIO      1536   6-01-90  12:00p
F81000   BIO      1536   6-01-90  12:00p
F88000   BIO      4096   6-01-90  12:00p
KBD01    SY@     14215   6-01-90  12:00p
KBD02    SY@     14608   6-01-90  12:00p
KBDCALLS DL@       791   6-01-90  12:00p
MONCALLS DL@      2872   6-01-90  12:00p
MOUCALLS DL@       928   6-01-90  12:00p
MSG      DL@       323   6-01-90  12:00p
NAMPIPES DL@       520   6-01-90  12:00p
NLS      DL@       332   6-01-90  12:00p
NPXEMLTR DL@     15994   6-01-90  12:00p
OS2KRNLI        672084   6-01-90  12:00p
OS2LDR      *    29696   5-15-90  11:17a
PMDRAG   DL@     27773   6-01-90  12:00p
PRINT01  SY@      6596   6-01-90  12:00p
PRINT02  SY@      5896   6-01-90  12:00p
QUECALLS DL@     10963   6-01-90  12:00p
SCREEN01 SY@       809   6-01-90  12:00p
SCREEN02 SY@       962   6-01-90  12:00p
SESMGR   DL@     21307   6-01-90  12:00p
SPINBTN  DL@     21833   6-01-90  12:00p
SYSINSTX COM     45905   6-01-90  12:00p
VDISK    SY@      2260   6-01-90  12:00p
VIOCALLS DL@      1855   6-01-90  12:00p
       53 file(s)    1079118 bytes
                      126976 bytes free
```

#### Directory of MS OS/2 SDK 2.00 PR2 (DISK1)

```
 Volume in drive A is OS2 DISK 1
 Directory of A:\

ABIOS    SYS       228   6-01-90  12:00p
ANSICALL DLL       449   6-01-90  12:00p
BACKUP   EXE     29147   6-01-90  12:00p
BKSCALLS DLL       381   6-01-90  12:00p
BMSCALLS DLL       399   6-01-90  12:00p
BVHINIT  DLL     13595   6-01-90  12:00p
BVSCALLS DLL       469   6-01-90  12:00p
CLOCK01  SYS      3412   6-01-90  12:00p
CLOCK02  SYS      3787   6-01-90  12:00p
CMD      EXE     89024   6-01-90  12:00p
CONFIG   SYS       319   6-01-90  12:00p
COUNTRY  SYS     22954   6-01-90  12:00p
DISK01   SYS     36096   6-01-90  12:00p
DISK02   SYS     53637   6-01-90  12:00p
DOSCALL1 DLL     80348   6-01-90  12:00p
F80000   BIO      9728   6-01-90  12:00p
F80100   BIO      9216   6-01-90  12:00p
F80200   BIO     10752   6-01-90  12:00p
F80402   BIO      1536   6-01-90  12:00p
F80600   BIO      9728   6-01-90  12:00p
F80700   BIO      1536   6-01-90  12:00p
F80701   BIO      1536   6-01-90  12:00p
F80702   BIO      1536   6-01-90  12:00p
F80703   BIO      1536   6-01-90  12:00p
F80704   BIO      1024   6-01-90  12:00p
F80902   BIO      1536   6-01-90  12:00p
F80A00   BIO      1536   6-01-90  12:00p
F80A01   BIO      1536   6-01-90  12:00p
F80A02   BIO      1024   6-01-90  12:00p
F80B00   BIO      1024   6-01-90  12:00p
F80C00   BIO      1024   6-01-90  12:00p
F80D00   BIO      1536   6-01-90  12:00p
F81000   BIO      1536   6-01-90  12:00p
F88000   BIO      4096   6-01-90  12:00p
FDISK    COM     46080   6-01-90  12:00p
HARDERR  EXE     17840   6-01-90  12:00p
HPFS     IFS    124442   6-01-90  12:00p
KBD01    SYS     21554   6-01-90  12:00p
KBD02    SYS     18482   6-01-90  12:00p
KBDCALLS DLL      1124   6-01-90  12:00p
KEYBOARD DCP      5177   6-01-90  12:00p
MONCALLS DLL      7588   6-01-90  12:00p
MOUCALLS DLL      1339   6-01-90  12:00p
MSG      DLL       460   6-01-90  12:00p
NAMPIPES DLL       715   6-01-90  12:00p
NLS      DLL       469   6-01-90  12:00p
NPXEMLTR DLL     27155   6-01-90  12:00p
OS2CHAR  DLL     68101   6-01-90  12:00p
OSO001   MSG    109733   6-01-90  12:00p
PRINT01  SYS      9770   6-01-90  12:00p
PRINT02  SYS      8550   6-01-90  12:00p
QUECALLS DLL     22125   6-01-90  12:00p
RECOVER  COM     56800   6-01-90  12:00p
SCREEN01 SYS      1441   6-01-90  12:00p
SCREEN02 SYS      1590   6-01-90  12:00p
SESMGR   DLL     39985   6-01-90  12:00p
SIPANEL1 DLL     19356   6-01-90  12:00p
SYSINST1 EXE      3424   6-01-90  12:00p
SYSINST2 EXE    102272   6-01-90  12:00p
VIOCALLS DLL      2996   6-01-90  12:00p
VTBL850  DCP     10478   6-01-90  12:00p
       61 file(s)    1126267 bytes
                       78336 bytes free
```

#### Directory of MS OS/2 SDK 2.00 PR2 (DISK2)

```
 Volume in drive A is OS2 DISK 2
 Directory of A:\

CHKDSK   COM     71600   6-01-90  12:00p
DOSKRNL  __@     17093   6-01-90  12:00p
FORMAT   COM     61184   6-01-90  12:00p
HMHELP   HL@     14857   6-01-90  12:00p
KEYB     COM     17817   6-01-90  12:00p
KEYBOARD DCP    124233   6-01-90  12:00p
OSO001   MSG    109733   6-01-90  12:00p
SETCOM40 EX@      4148   6-01-90  12:00p
SINGLEQ  SY@      2842   6-01-90  12:00p
SIPANEL2 DLL    182440   6-01-90  12:00p
SIPANEL3 DLL      9132   6-01-90  12:00p
SORT     EX@     28403   6-01-90  12:00p
SPOOL    EX@     18803   6-01-90  12:00p
STARTLW  DLL       382   6-01-90  12:00p
STXTDMPC DL@      9751   6-01-90  12:00p
SUBST    EX@     20497   6-01-90  12:00p
SYSINST  SCD      7613   6-01-90  12:00p
SYSLEVEL OS@       139   6-01-90  12:00p
SYSLOG   EX@     35605   6-01-90  12:00p
SYSLOGH  HL@      6491   6-01-90  12:00p
TRACE    EX@     27299   6-01-90  12:00p
TRACEFMT DL@      6310   6-01-90  12:00p
TRACEFMT EX@     41162   6-01-90  12:00p
TRACEFMT HL@      5515   6-01-90  12:00p
TREE     CO@     29434   6-01-90  12:00p
UHPFS    DLL    168800   6-01-90  12:00p
UNPACK   EXE     54704   6-01-90  12:00p
VIOTBL   DC@     43352   6-01-90  12:00p
XCOPY    EX@     40246   6-01-90  12:00p
       29 file(s)    1159585 bytes
                       47104 bytes free
```

#### Directory of MS OS/2 SDK 2.00 PR2 (DISK3)

```
 Volume in drive A is OS2 DISK 3
 Directory of A:\

CMD      EX@     62903   6-01-90  12:00p
COM01    SY@      9992   6-01-90  12:00p
COM02    SY@     16055   6-01-90  12:00p
COURIER  FO@    202670   6-01-90  12:00p
CPISPFPC DL@     88072   6-01-90  12:00p
DMPC     EX@      2093   6-01-90  12:00p
DOSCALLS LI@     20518   6-01-90  12:00p
DOSRFICO DL@     13150   6-01-90  12:00p
DTM      DL@       958   6-01-90  12:00p
EGA      SY@      2176   6-01-90  12:00p
EXTDSKDD SY@      1763   6-01-90  12:00p
HARDERR  EX@      7157   6-01-90  12:00p
HELP     BA@       608   6-01-90  12:00p
HELP     CM@       523   6-01-90  12:00p
HELPMSG  EX@     30200   6-01-90  12:00p
HPFS     IF@     79639   6-01-90  12:00p
INSTAID  CM@       256   6-01-90  12:00p
INSTAID  CN@       250   6-01-90  12:00p
INSTAID  LI@      9211   6-01-90  12:00p
INSTAID  PR@       229   6-01-90  12:00p
INSTAIDE EX@     65788   6-01-90  12:00p
ISPD     MS@      1196   6-01-90  12:00p
ISPM     MS@       485   6-01-90  12:00p
MOVESPL  EX@     29015   6-01-90  12:00p
MSBUS01  SY@      2024   6-01-90  12:00p
MSINP01  SY@      1652   6-01-90  12:00p
MSSER01  SY@      2278   6-01-90  12:00p
MSSER02  SY@      2621   6-01-90  12:00p
PCMOU01  SY@      2026   6-01-90  12:00p
PCMOU02  SY@      2404   6-01-90  12:00p
PDIMOU01 SY@      1832   6-01-90  12:00p
PDIMOU02 SY@      2066   6-01-90  12:00p
PMCPL    EX@     55081   6-01-90  12:00p
PMCPLH   HL@     23696   6-01-90  12:00p
PMEXEC   EX@     33974   6-01-90  12:00p
PMEXECH  HL@     22814   6-01-90  12:00p
PMFILE   EX@    133760   6-01-90  12:00p
PMFILEH  HL@     48548   6-01-90  12:00p
PMSHELL  EX@      6986   6-01-90  12:00p
PMSHELLH HL@      1318   6-01-90  12:00p
PMSHLTKT DL@     30551   6-01-90  12:00p
PMSPOOLH HL@     23993   6-01-90  12:00p
RECOVER  CO@     40861   6-01-90  12:00p
RESTORE  EX@     26978   6-01-90  12:00p
VDSK     SY@      7531   6-01-90  12:00p
VISION01 SY@      2027   6-01-90  12:00p
VISION02 SY@      2395   6-01-90  12:00p
       47 file(s)    1122323 bytes
                       80896 bytes free
```

#### Directory of MS OS/2 SDK 2.00 PR2 (DISK4)

```
 Volume in drive A is OS2 DISK 4
 Directory of A:\

8514     RC@      5291   6-01-90  12:00p
8514M    RC@      5272   6-01-90  12:00p
ANSI     EX@      9386   6-01-90  12:00p
ANSI     SY@      1951   6-01-90  12:00p
APPEND   EX@      4495   6-01-90  12:00p
ASSIGN   CO@      1526   6-01-90  12:00p
ATTRIB   EX@     29963   6-01-90  12:00p
CGA      RC@      5233   6-01-90  12:00p
COMMAND  CO@     22823   6-01-90  12:00p
COMP     CO@     32666   6-01-90  12:00p
CONVERT  EX@     17704   6-01-90  12:00p
CREATEDD EX@     18961   6-01-90  12:00p
DDINSTAL EX@     50588   6-01-90  12:00p
DISKCOMP CO@     32038   6-01-90  12:00p
DISKCOPY CO@     32755   6-01-90  12:00p
E        EX@     19841   6-01-90  12:00p
EAUTIL   EX@     32401   6-01-90  12:00p
EDLIN    CO@      5665   6-01-90  12:00p
EGA      RC@      5278   6-01-90  12:00p
EHXDDLGS DL@     47771   6-01-90  12:00p
EHXDL    DL@     11357   6-01-90  12:00p
EHXHP    HL@     19558   6-01-90  12:00p
FDISKPM  EX@     54977   6-01-90  12:00p
FDISKPMH HL@      8314   6-01-90  12:00p
FIND     EX@     27236   6-01-90  12:00p
FS       DL@     16325   6-01-90  12:00p
GRAFTABL CO@      5714   6-01-90  12:00p
INI      RC@      2500   6-01-90  12:00p
INISYS   RC@       706   6-01-90  12:00p
JOIN     EX@     20863   6-01-90  12:00p
LABEL    CO@     27260   6-01-90  12:00p
LOGDAEM  EX@     18940   6-01-90  12:00p
MODE     CO@     45202   6-01-90  12:00p
MORE     CO@     28799   6-01-90  12:00p
MOUSE    SY@      8392   6-01-90  12:00p
OSO001H  MS@     70421   6-01-90  12:00p
PATCH    EX@     34343   6-01-90  12:00p
PLASMA   RC@      5273   6-01-90  12:00p
PMMLE    DL@     51922   6-01-90  12:00p
POINTDD  SY@      1841   6-01-90  12:00p
PRINT    CO@     30173   6-01-90  12:00p
PSTAT    EX@     14005   6-01-90  12:00p
REPLACE  EX@     33898   6-01-90  12:00p
UPINI    RC@       476   6-01-90  12:00p
VGA      RC@      5276   6-01-90  12:00p
VGAM     RC@      5272   6-01-90  12:00p
       46 file(s)     930651 bytes
                      270848 bytes free
```

#### Directory of MS OS/2 SDK 2.00 PR2 (DISK5)

```
 Volume in drive A is OS2 DISK 5
 Directory of A:\

8514     DL@    153170   6-01-90  12:00p
BVHWNDW  DL@      9671   6-01-90  12:00p
CGA      DL@     80324   6-01-90  12:00p
EGA      DL@     87737   6-01-90  12:00p
FKA      DL@      9410   6-01-90  12:00p
PMDD     SY@      2801   6-01-90  12:00p
PMGRE    DL@    182183   6-01-90  12:00p
PMGRE    TD@       262   6-01-90  12:00p
PMPRINT  QP@      8354   6-01-90  12:00p
PMSPL    DL@     55490   6-01-90  12:00p
PMSPOOL  EX@     52144   6-01-90  12:00p
PMWIN    DL@    277166   6-01-90  12:00p
PMWIN    TD@      3983   6-01-90  12:00p
SPL1B    DL@      1027   6-01-90  12:00p
SPOOLCP  DL@      7093   6-01-90  12:00p
VCGA     SY@     26849   6-01-90  12:00p
VEGA     SY@     34915   6-01-90  12:00p
VGA      DL@     88448   6-01-90  12:00p
       18 file(s)    1081027 bytes
                      128512 bytes free
```

#### Directory of MS OS/2 SDK 2.00 PR2 (DISK6)

```
 Volume in drive A is OS2 DISK 6
 Directory of A:\

4201     DC@      8056   6-01-90  12:00p
5202     DC@       328   6-01-90  12:00p
CACHE    EX@     10651   6-01-90  12:00p
DOSCALL1 TD@      1369   6-01-90  12:00p
IBM4201  DR@     56632   6-01-90  12:00p
MAKEINI  EXE     71376   6-01-90  12:00p
MONCALLS TD@       520   6-01-90  12:00p
OS2CHAR  TD@      4385   6-01-90  12:00p
OS2KRNL  TD@      5119   6-01-90  12:00p
OS2SM    DL@      1111   6-01-90  12:00p
PICH     HL@     11653   6-01-90  12:00p
PICICHG  EX@     16855   6-01-90  12:00p
PICPH    HL@     24128   6-01-90  12:00p
PICPRINT EX@     68963   6-01-90  12:00p
PICSHOW  EX@     22025   6-01-90  12:00p
PMGPI    DL@    188594   6-01-90  12:00p
PMGPI    TD@      3280   6-01-90  12:00p
PMPIC    DL@     29522   6-01-90  12:00p
PMPIC    TD@       158   6-01-90  12:00p
PMSHAPI  DL@     70280   6-01-90  12:00p
PMSHAPI  TD@      2029   6-01-90  12:00p
PMVDMP   DL@     12376   6-01-90  12:00p
PMVIOP   DL@     33263   6-01-90  12:00p
PSHH     HL@     12484   6-01-90  12:00p
QUECALLS TD@       671   6-01-90  12:00p
SESMGR   TD@       883   6-01-90  12:00p
SHPIINST DL@     37135   6-01-90  12:00p
SYSMONO  FO@     15125   6-01-90  12:00p
TIMES    FO@    358931   6-01-90  12:00p
TRC0004  TF@      1796   6-01-90  12:00p
TRC0005  TF@      8641   6-01-90  12:00p
TRC0006  TF@      4678   6-01-90  12:00p
TRC0007  TF@       578   6-01-90  12:00p
TRC0010  TF@      1946   6-01-90  12:00p
TRC0012  TF@       704   6-01-90  12:00p
TRC0016  TF@      1084   6-01-90  12:00p
TRC0017  TF@      2042   6-01-90  12:00p
TRC0018  TF@     10012   6-01-90  12:00p
TRC00C0  TF@      4984   6-01-90  12:00p
TRC00C2  TF@     10045   6-01-90  12:00p
TRC00C3  TF@       713   6-01-90  12:00p
TRC00C4  TF@       254   6-01-90  12:00p
TRC00C5  TF@      8083   6-01-90  12:00p
       43 file(s)    1123462 bytes
                       79872 bytes free
```

#### Directory of MS OS/2 SDK 2.00 PR2 (DISK7)

```
 Volume in drive A is OS2 DISK 7
 Directory of A:\

BACKUP   EX@     20611   6-01-90  12:00p
BVH8514A DL@      8758   6-01-90  12:00p
BVHCGA   DL@     17078   6-01-90  12:00p
BVHEGA   DL@     22642   6-01-90  12:00p
BVHMPA   DL@     13276   6-01-90  12:00p
BVHVGA   DL@     25264   6-01-90  12:00p
CMDREF   IN@    164344   6-01-90  12:00p
HELV     FO@    287713   6-01-90  12:00p
MAILSLOT DL@      5755   6-01-90  12:00p
NETAPI   DL@    139321   6-01-90  12:00p
NETOEM   DL@     18644   6-01-90  12:00p
NETSPOOL DL@      9487   6-01-90  12:00p
OS2CHAR  DL@     45179   6-01-90  12:00p
PMCPL    DLL     22028   6-01-90  12:00p
PMEXEC   DLL     18520   6-01-90  12:00p
PMFILE   DLL     40172   6-01-90  12:00p
PMSHELL  DLL      3584   6-01-90  12:00p
PMSPOOL  DLL     24912   6-01-90  12:00p
PMTKT    DL@     17771   6-01-90  12:00p
VIEW     EX@     13105   6-01-90  12:00p
VIEWDOC  EX@     12886   6-01-90  12:00p
VIEWH    HL@     13781   6-01-90  12:00p
       22 file(s)     944831 bytes
                      263168 bytes free
```

#### Directory of MS OS/2 SDK 2.00 PR2 (DISK8)

```
 Volume in drive A is OS2 DISK 8
 Directory of A:\

EA DATA   SF*     4096   5-16-90  12:21p
GENERIC  DLL     83456   6-01-90  12:00p
HELPMGR  DL@    132695   6-01-90  12:00p
HP_ADDF  DLL     54272   6-01-90  12:00p
LASERJET DRV    144384   6-01-90  12:00p
MATHSCI0 FNT      3565   5-02-90  10:36a
PICMRI   DLL     68500   6-01-90  12:00p
PMPRINST EXE     59296   6-01-90  12:00p
PMPRINST HLP      4862   6-01-90  12:00p
PMPRINST ICO     11102   6-01-90  12:00p
PMSHAPIM DLL     16592   6-01-90  12:00p
PMSTDDLG DL@     45725   6-01-90  12:00p
PSCRIPT  DRV    384544   6-01-90  12:00p
THKTREE  DL@      5909   6-01-90  12:00p
V8514A   SY@      9716   6-01-90  12:00p
VBIOS    SY@      4546   6-01-90  12:00p
VCMOS    SY@      2776   6-01-90  12:00p
VCOM     SY@      8873   6-01-90  12:00p
VDMA     SY@      1328   6-01-90  12:00p
VEMM     SY@     15269   6-01-90  12:00p
VKBD     SY@     13382   6-01-90  12:00p
VLPT     SY@      7754   6-01-90  12:00p
VMONO    SY@     26083   6-01-90  12:00p
VMOUSE   SY@     13114   6-01-90  12:00p
VNPX     SY@      1178   6-01-90  12:00p
VPIC     SY@     10708   6-01-90  12:00p
VTIMER   SY@      8548   6-01-90  12:00p
VVGA     SY@     35027   6-01-90  12:00p
VXMS     SY@     10751   6-01-90  12:00p
Z1MICRO0 FNT      9988   5-02-90  10:41a
       30 file(s)    1198039 bytes
                       10240 bytes free
```
