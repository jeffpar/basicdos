@ECHO OFF
REM CMDS.BAT: BASIC-DOS command tests (prints "failed" on error)
REM Output that a command must display, including the errors that some
REM tests expect, goes to E.TMP, and GOSUB 900 checks it for M$; the rest
REM of the errors displayed (SED, TR, FIND, and pipe and redirection errors)
REM are expected, too, since they go to the console, not to E.TMP.
FAILS = 0
X = 1 ' X = 2
IF X <> 1 THEN PRINT "remark failed" : FAILS = FAILS + 1
IF &H1F<>31 THEN PRINT "hex constant failed" : FAILS = FAILS + 1
A$ = "it's" : IF LEN(A$) <> 4 THEN PRINT "quote failed" : FAILS = FAILS + 1
COMMON CV:CV = 5
IF CV <> 5 THEN PRINT "COMMON colon failed" : FAILS = FAILS + 1
PRINT;"A";:PRINT ,"B",,"C" :> T.TMP
OPEN "T.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1
T$ = CHR$(9) : IF L$ <> "A"+T$+"B"+T$+T$+"C" THEN PRINT "PRINT separators failed" : FAILS = FAILS + 1
SOUND 440,1
DIR \BD\BIN\TR.COM > T.TMP
TYPE T.TMP | TR a-z A-Z > E.TMP
C$ = "TYPE | TR" : M$ = "1 FILES" : GOSUB 900
DIR \BD\BIN\TR.COM | TR a-z A-Z > E.TMP
C$ = "DIR | TR" : M$ = "1 FILES" : GOSUB 900
DIR \BD\BIN\TR.COM | MORE > E.TMP
C$ = "DIR | MORE" : M$ = "TR       COM" : GOSUB 900
DEL T.TMP
PRINT "hello,  world" :> T.TMP
TYPE T.TMP | TR a-z A-Z > T2.TMP
OPEN "T2.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1
IF L$ <> "HELLO,  WORLD" THEN PRINT "TR translate failed" : FAILS = FAILS + 1
TYPE T.TMP | TR a-z X > T2.TMP
OPEN "T2.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1
IF L$ <> "XXXXX,  XXXXX" THEN PRINT "TR short set2 failed" : FAILS = FAILS + 1
TYPE T.TMP | TR /D lo > T2.TMP
OPEN "T2.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1
IF L$ <> "he,  wrd" THEN PRINT "TR delete failed" : FAILS = FAILS + 1
TYPE T.TMP | TR /S " " > T2.TMP
OPEN "T2.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1
IF L$ <> "hello, world" THEN PRINT "TR squeeze failed" : FAILS = FAILS + 1
TYPE T.TMP | TR /C /D a-z\r\n > T2.TMP
OPEN "T2.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1
IF L$ <> "helloworld" THEN PRINT "TR complement failed" : FAILS = FAILS + 1
SED "s/\(l*\)o/[\1]/g" T.TMP > T2.TMP
OPEN "T2.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1
IF L$ <> "he[ll],  w[]rld" THEN PRINT "SED groups failed" : FAILS = FAILS + 1
TYPE T.TMP | SED p | SED /N "$=;/^h/s/  */ /gp" > T2.TMP
OPEN "T2.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : LINE INPUT #1, M$ : CLOSE #1
IF L$ + M$ <> "hello, world2" THEN PRINT "SED addresses failed" : FAILS = FAILS + 1
SED "s/,  */\n/" T.TMP > T2.TMP
OPEN "T2.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : LINE INPUT #1, M$ : CLOSE #1
IF L$ + M$ <> "helloworld" THEN PRINT "SED line break failed" : FAILS = FAILS + 1
TYPE T.TMP | SED p | UNIQ /C > T2.TMP
OPEN "T2.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1
IF L$ <> "      2 hello,  world" THEN PRINT "UNIQ failed" : FAILS = FAILS + 1
FIND /R /I "^H[a-z]*,  *W.*D$" T.TMP > T2.TMP
IF ERRORLEVEL THEN PRINT "FIND /R failed" : FAILS = FAILS + 1
S$ = ",  w" : F$ = "T.TMP"
FIND S$ F$ > T2.TMP
IF ERRORLEVEL THEN PRINT "FIND variable failed" : FAILS = FAILS + 1
FIND hello T.TMP > T2.TMP
IF ERRORLEVEL THEN PRINT "FIND literal failed" : FAILS = FAILS + 1
SED "s/[a/b/" T.TMP
IF ERRORLEVEL <> 2 THEN PRINT "SED error failed" : FAILS = FAILS + 1
FIND hello NOFILE.TMP > T2.TMP
IF ERRORLEVEL <> 2 THEN PRINT "FIND missing file failed" : FAILS = FAILS + 1
TR a-z A-Z < T.TMP > T2.TMP
OPEN "T2.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1
IF L$ <> "HELLO,  WORLD" THEN PRINT "input redirection failed" : FAILS = FAILS + 1
TR a-z A-Z < T.TMP | TR /D L > T2.TMP
OPEN "T2.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1
IF L$ <> "HEO,  WORD" THEN PRINT "input pipe failed" : FAILS = FAILS + 1
TR a-z A-Z < T.TMP EXTRA > T2.TMP
IF ERRORLEVEL = 0 THEN PRINT "input argument failed" : FAILS = FAILS + 1
OPEN "T2.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1
IF L$ <> "HEO,  WORD" THEN PRINT "input syntax output failed" : FAILS = FAILS + 1
TR a-z A-Z < NOFILE.TMP
IF ERRORLEVEL = 0 THEN PRINT "missing input failed" : FAILS = FAILS + 1
DEL T?.TMP
PRINT 1 :> T1.TMP
PRINT 2 :> T2.TMP
F$ = "T1.TMP"
TR a-z A-Z < F$ > "T2.TMP"
OPEN "T2.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1
IF VAL(L$) <> 1 THEN PRINT "redirection string failed" : FAILS = FAILS + 1
DEL "T1.TMP" + F$ > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "DEL expression failed" : FAILS = FAILS + 1
DEL T?.TMP
DIR /W \BD\BIN\T*.COM > T.TMP
OPEN "T.TMP" FOR INPUT AS #1
FOR I = 1 TO 4 : LINE INPUT #1, L$ : NEXT : CLOSE #1
IF LEFT$(L$, 22) <> "TEE.COM         TR.COM" THEN PRINT "DIR /W failed" : FAILS = FAILS + 1
DIR /W \TOOLS > T.TMP
OPEN "T.TMP" FOR INPUT AS #1
FOR I = 1 TO 4 : LINE INPUT #1, L$ : NEXT : CLOSE #1
IF LEFT$(L$, 19) <> ".\              ..\" THEN PRINT "DIR /W dir failed" : FAILS = FAILS + 1
D$ = "\T*.*"
LS /R D$ > T.TMP
OPEN "T.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1
IF L$ <> "\TOOLS\" THEN PRINT "LS failed" : FAILS = FAILS + 1
REM DIR /T sorts newest first, /Z largest first, /N by name, and /R
REM reverses any of them (and does nothing alone: Z2 is first in the directory)
COPY \BD\BIN\TR.COM Z2.TMP > E.TMP
PRINT 1 :> Z1.TMP
R$ = ""
DIR /T Z?.TMP > T.TMP
GOSUB 800
DIR /T /R Z?.TMP > T.TMP
GOSUB 800
DIR /Z Z?.TMP > T.TMP
GOSUB 800
DIR /Z /R Z?.TMP > T.TMP
GOSUB 800
DIR /N Z?.TMP > T.TMP
GOSUB 800
DIR /N /R Z?.TMP > T.TMP
GOSUB 800
DIR /R Z?.TMP > T.TMP
GOSUB 800
IF R$ <> "Z1Z2Z2Z1Z1Z2Z2" THEN PRINT "DIR /N /T /Z /R failed: "; R$ : FAILS = FAILS + 1
DIR /F /N /R Z?.TMP > T.TMP
OPEN "T.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : LINE INPUT #1, M$
LINE INPUT #1, F$ : E = EOF(1) : CLOSE #1
IF MID$(L$,2,2)+RIGHT$(L$,7)+RIGHT$(M$,7) <> ":\\Z2.TMP\Z1.TMP" OR NOT E THEN PRINT "DIR /F failed" : FAILS = FAILS + 1
N = CVL(MID$(DIR$("Z1.TMP"),6)) + CVL(MID$(DIR$("Z2.TMP"),6))
IF LEFT$(F$,15) <> "       2 total " OR VAL(MID$(F$,16,11)) <> N OR MID$(F$,27) <> " bytes total" THEN PRINT "DIR /F totals failed" : FAILS = FAILS + 1
DEL Z?.TMP
MD ZD : MD ZD\B : MD ZD\A
OPEN "ZD\B\X.TMP" FOR OUTPUT AS #1 : PRINT #1, "A" : CLOSE #1
OPEN "ZD\A\X.TMP" FOR OUTPUT AS #1 : PRINT #1, "BC" : CLOSE #1
DIR /F /S /N ZD\*.TMP > T.TMP
OPEN "T.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : LINE INPUT #1, M$
LINE INPUT #1, F$ : E = EOF(1) : CLOSE #1
IF F$ <> "       2 total           7 bytes total" THEN PRINT "DIR /F /S totals failed" : FAILS = FAILS + 1
IF INSTR(L$,"\ZD\A\") = 0 OR INSTR(M$,"\ZD\B\") = 0 OR NOT E THEN PRINT "DIR /S /N failed" : FAILS = FAILS + 1
REM DIR /S's totals omit directories
DIR /S ZD > E.TMP
C$ = "DIR /S" : M$ = "       2 total           7 bytes total" : GOSUB 900
DEL ZD\A\X.TMP : DEL ZD\B\X.TMP : RD ZD\A : RD ZD\B : RD ZD
DIR /F /W > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "DIR /F /W failed" : FAILS = FAILS + 1
DIR /T /Z > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "DIR /T /Z failed" : FAILS = FAILS + 1
DIR /N /T > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "DIR /N /T failed" : FAILS = FAILS + 1
REM A BAS file writing more than a pipe holds must not wait for the reader
LS \BD\BIN | SORT /R > T.TMP
OPEN "T.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1
IF L$ <> "WC.COM" THEN PRINT "BAS pipe failed" : FAILS = FAILS + 1
REM HEXDUMP.BAS isn't on every diskette (eg, the demo diskettes; it's on
REM release Disk 2), so its tests are skipped where it isn't found
IF NOT EXISTS("\BD\BAS\HEXDUMP.BAS") THEN GOTO 100
OPEN "T1.TMP" FOR OUTPUT AS #1 : PRINT #1, "0123456789"; : CLOSE #1
HEXDUMP T1.TMP /S 2 /N 3 > T.TMP
OPEN "T.TMP" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1
IF LEFT$(L$, 24) <> "0000:0000       32 33 34" OR MID$(L$, 60, 5) <> "  234" THEN PRINT "HEXDUMP failed" : FAILS = FAILS + 1
DEL T1.TMP
100	TYPE NOFILE.TMP | SORT > E.TMP
IF ERRORLEVEL = 0 THEN PRINT "deferred error failed" : FAILS = FAILS + 1
C$ = "deferred error" : M$ = "Unable to find NOFILE.TMP" : GOSUB 900
REM A BAT or BAS file can't be the target of a pipe
VER | LS
IF ERRORLEVEL = 0 THEN PRINT "BAS pipe target failed" : FAILS = FAILS + 1
REM A loaded program ends without running if the rest of its pipeline fails
TR a b | NOFILE
IF ERRORLEVEL <> 1 THEN PRINT "failed pipeline failed" : FAILS = FAILS + 1
REM and what follows it in a redirected BAT file is still redirected
OPEN "T1.BAT" FOR OUTPUT AS #1 : PRINT #1, "TR a b | NOFILE" : PRINT #1, "VER" : CLOSE #1
T1 > E.TMP
C$ = "redirected BAT" : M$ = "BASIC-DOS" : GOSUB 900
DEL T1.BAT
REM VI needs a console for its input, too
VI < E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "VI input failed" : FAILS = FAILS + 1
DEL T.TMP
P$ = "paths":\BD\BIN\SLEEP.COM 0
IF ERRORLEVEL THEN PRINT "absolute command failed" : FAILS = FAILS + 1
\BD\BIN\SLEEP.COM 0
IF ERRORLEVEL THEN PRINT "leading path command failed" : FAILS = FAILS + 1
BD\BIN\SLEEP.COM 0
IF ERRORLEVEL THEN PRINT "relative command failed" : FAILS = FAILS + 1
REM Drive prefix immediately after a statement separator (dual-session startup)
P$ = "drive":A: :\BD\BIN\SLEEP.COM 0
IF ERRORLEVEL THEN PRINT "compound drive command failed" : FAILS = FAILS + 1
A:\BD\BIN\SLEEP.COM 0
IF ERRORLEVEL THEN PRINT "drive path command failed" : FAILS = FAILS + 1
SLEEP 0
IF ERRORLEVEL THEN PRINT "bare command failed" : FAILS = FAILS + 1
REM An invalid drive is reported the same way by commands and BAS utilities,
REM but a BAS utility's message goes to STDERR, so E.TMP should be empty
TYPE Z:X > E.TMP
IF ERRORLEVEL = 0 THEN PRINT "invalid drive failed" : FAILS = FAILS + 1
C$ = "TYPE Z:" : M$ = "Invalid drive" : GOSUB 900
VOL Z: > E.TMP
IF ERRORLEVEL <> 77 THEN PRINT "VOL invalid drive failed" : FAILS = FAILS + 1
OPEN "E.TMP" FOR INPUT AS #1
IF NOT EOF(1) THEN PRINT "VOL STDERR failed" : FAILS = FAILS + 1
CLOSE #1
TIME /D > E.TMP
C$ = "TIME /D" : M$ = "Elapsed time is" : GOSUB 900
MEM /D > E.TMP
C$ = "MEM /D" : M$ = " bytes for DOS" : GOSUB 900
M$ = " bytes for COMMAND" : GOSUB 900
M$ = " bytes used" : GOSUB 900
M$ = " bytes available" : GOSUB 900
M$ = " bytes free" : GOSUB 900
REM HELP.TXT isn't on the fpe test floppy (see prep.sh), so the tests of
REM HELP, and of the usage lines it displays, are skipped where it isn't found
IF NOT EXISTS("\BD\BIN\HELP.TXT") THEN GOTO 110
HELP SQR > E.TMP
C$ = "HELP SQR" : M$ = "Returns the square root" : GOSUB 900
HELP > E.TMP
IF ERRORLEVEL THEN PRINT "HELP failed" : FAILS = FAILS + 1
C$ = "HELP" : M$ = "Prints help for" : GOSUB 900
REM A colon after a switch of any length doesn't end the command, unlike others
110	P$ = "x"
SLEEP 0 /ALIGN:P$ = "y"
SLEEP 0/ALIGN:P$ = "y"
IF P$ <> "x" THEN PRINT "long switch failed" : FAILS = FAILS + 1
SLEEP 0 /W>TX:P$ = "y"
IF P$ <> "y" THEN PRINT "colon after switch failed" : FAILS = FAILS + 1
DEL TX
REM A colon that ends the line keeps a redirection's device (not a file)
SLEEP 0 /W>NUL:
IF DIR$("NUL") <> "" THEN PRINT "device after > failed" : FAILS = FAILS + 1 : DEL NUL
REM Invalid switches are syntax errors, in any position, and valid ones work;
REM a syntax error displays the usage (after the redirections) and sets 1
OPEN "T.TMP" FOR OUTPUT AS #1 : PRINT #1, "x" : CLOSE #1
TYPE /Z T.TMP > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "TYPE /Z failed" : FAILS = FAILS + 1
COPY T.TMP T1.TMP /Z > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "COPY /Z failed" : FAILS = FAILS + 1
COPY T.TMP T1.TMP X > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "COPY extra failed" : FAILS = FAILS + 1
DIR /? T.TMP > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "DIR /? failed" : FAILS = FAILS + 1
TYPE T.TMP/.. > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "TYPE /.. failed" : FAILS = FAILS + 1
TYPE T.TMP / > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "TYPE / failed" : FAILS = FAILS + 1
TYPE T.TMP/1 > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "TYPE /1 failed" : FAILS = FAILS + 1
IF NOT EXISTS("\BD\BAS\HEXDUMP.BAS") THEN GOTO 120
HEXDUMP T.TMP /N 1 | MORE > E.TMP
IF ERRORLEVEL THEN PRINT "BAS switch before pipe failed" : FAILS = FAILS + 1
C$ = "HEXDUMP | MORE" : M$ = "0000:0000 78" : GOSUB 900
120	DIR /W>T1.TMP
IF ERRORLEVEL THEN PRINT "DIR /W> failed" : FAILS = FAILS + 1
DEL T1.TMP
PRINT "Displayed by :> @1" :> @1
IF ERRORLEVEL THEN PRINT ":> @1 failed" : FAILS = FAILS + 1
PRINT "Displayed by > @1">@1
IF ERRORLEVEL THEN PRINT "> @1 failed" : FAILS = FAILS + 1
COPY E.TMP @99
IF ERRORLEVEL = 0 THEN PRINT "COPY @99 failed" : FAILS = FAILS + 1
TYPE @1
IF ERRORLEVEL = 0 THEN PRINT "TYPE @1 failed" : FAILS = FAILS + 1
PRINT "x" :> @X
OPEN "@X" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE #1 : DEL @X
IF L$ <> "x" THEN PRINT ":> @X failed" : FAILS = FAILS + 1
KILL 99 > E.TMP
IF ERRORLEVEL = 0 THEN PRINT "KILL 99 failed" : FAILS = FAILS + 1
C$ = "KILL 99" : M$ = "Invalid session" : GOSUB 900
KILL 1X > E.TMP
IF ERRORLEVEL = 0 THEN PRINT "KILL 1X failed" : FAILS = FAILS + 1
C$ = "KILL 1X" : M$ = "Invalid session" : GOSUB 900
KILL 1 2 > E.TMP
IF ERRORLEVEL = 0 THEN PRINT "KILL 1 2 failed" : FAILS = FAILS + 1
C$ = "KILL 1 2" : M$ = "Invalid session" : GOSUB 900
KILL 0 > E.TMP
IF ERRORLEVEL = 0 THEN PRINT "KILL 0 failed" : FAILS = FAILS + 1
C$ = "KILL 0" : M$ = "Invalid session" : GOSUB 900
KILL /Z > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "KILL /Z failed" : FAILS = FAILS + 1
KILL > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "KILL failed" : FAILS = FAILS + 1
EXIT /R X > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "EXIT /R X failed" : FAILS = FAILS + 1
EXIT /Z > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "EXIT /Z failed" : FAILS = FAILS + 1
START /R > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "START /R failed" : FAILS = FAILS + 1
START > E.TMP
IF ERRORLEVEL THEN PRINT "START failed" : FAILS = FAILS + 1
REM The list names the BAS or BAT file a session is running (CMDS, even though
REM LS and VOL ran before this; see saveChains)
C$ = "START" : M$ = "COMMAND CMDS" : GOSUB 900
REM A filter shares the console of the session that started the pipeline
START | MORE > E.TMP
C$ = "START | MORE" : M$ = "2       @1 " : GOSUB 900
LIST SESSIONS > E.TMP
IF ERRORLEVEL THEN PRINT "LIST SESSIONS failed" : FAILS = FAILS + 1
C$ = "LIST SESSIONS" : M$ = "COMMAND CMDS" : GOSUB 900
LIST FILES > E.TMP
IF ERRORLEVEL THEN PRINT "LIST FILES failed" : FAILS = FAILS + 1
C$ = "LIST FILES" : M$ = ":E.TMP         RW         *1  COMMAND" : GOSUB 900
M$ = " files open" : GOSUB 900
LIST MODULES > E.TMP
C$ = "LIST MODULES" : M$ = " modules loaded" : GOSUB 900
LIST DRIVES > E.TMP
IF ERRORLEVEL THEN PRINT "LIST DRIVES failed" : FAILS = FAILS + 1
C$ = "LIST DRIVES" : M$ = "     360K  FAT12       1K  " : GOSUB 900
LIST FILES X > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "LIST FILES X failed" : FAILS = FAILS + 1
COPY /B T.TMP T1.TMP
IF ERRORLEVEL THEN PRINT "COPY /B failed" : FAILS = FAILS + 1
DEL T1.TMP
COPY T.TMP /B T1.TMP
IF NOT EXISTS("T1.TMP") THEN PRINT "COPY middle /B failed" : FAILS = FAILS + 1
DEL T1.TMP
COPY \BD\BIN\SLEEP.COM /B
IF NOT EXISTS("SLEEP.COM") THEN PRINT "COPY trailing /B failed" : FAILS = FAILS + 1
DEL SLEEP.COM
REM COPY /S creates directories (but never copies the output into itself),
REM and only a COPY that was typed asks before overwriting files (empty files
REM and NUL: save disk space)
MD Z3 : MD Z3\Z4
TYPE NUL: > Z3\Z4\T.TMP
COPY Z3\*.TMP Z3\Z5 /S > NUL:
COPY Z3 Z3\Z5 /S > NUL:
IF ERRORLEVEL OR NOT EXISTS("Z3\Z5\Z4\T.TMP") THEN PRINT "COPY /S failed" : FAILS = FAILS + 1
RD Z3\Z5\Z5
IF ERRORLEVEL = 0 THEN PRINT "COPY /S into itself failed" : FAILS = FAILS + 1
COPY Z3\*.ZZZ Z3\Z5 /S > NUL:
IF ERRORLEVEL <> 1 THEN PRINT "COPY /S missing failed" : FAILS = FAILS + 1
DEL Z3\Z5\Z4\T.TMP : DEL Z3\Z4\T.TMP
RD Z3\Z5\Z4 : RD Z3\Z5 : RD Z3\Z4 : RD Z3
IF ERRORLEVEL THEN PRINT "COPY /S cleanup failed" : FAILS = FAILS + 1
FIND /Z x T.TMP
IF ERRORLEVEL <> 1 THEN PRINT "FIND /Z failed" : FAILS = FAILS + 1
TR /Z a b < T.TMP
IF ERRORLEVEL <> 1 THEN PRINT "TR /Z failed" : FAILS = FAILS + 1
SORT /R+1 T.TMP > T1.TMP
IF ERRORLEVEL THEN PRINT "SORT switches failed" : FAILS = FAILS + 1
DEL T1.TMP
REM An internal command, like a BAS file, can't be the target of a pipe
VER | DIR
IF ERRORLEVEL = 0 THEN PRINT "internal pipe target failed" : FAILS = FAILS + 1
TREE /Z > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "TREE /Z failed" : FAILS = FAILS + 1
REM TOUCH updates matching files (keeping their contents), and creates a file
REM only if its name has no wildcards (fpe has no TOUCH.BAS; see prep.sh)
IF NOT EXISTS("\BD\BAS\TOUCH.BAS") THEN GOTO 125
OPEN "T1.TMP" FOR OUTPUT AS #1 : PRINT #1, "touched" : CLOSE #1
DOS &H3D02, 0, 0, "T1.TMP" : H = DOS(0) : DOS &H5701, H, 0, 33 : DOS &H3E00, H
TOUCH T1.* T2.TMP
IF ERRORLEVEL OR NOT EXISTS("T2.TMP") THEN PRINT "TOUCH failed" : FAILS = FAILS + 1
D$ = DATE$ : D = (VAL(MID$(D$, 7)) - 1980) * 512 + VAL(D$) * 32 + VAL(MID$(D$, 4))
L$ = DIR$("T1.TMP")
IF CVI(MID$(L$, 4)) <> D OR CVL(MID$(L$, 6)) <> 9 THEN PRINT "TOUCH date failed" : FAILS = FAILS + 1
DEL T1.TMP : DEL T2.TMP
TOUCH *.ZZZ > E.TMP
IF ERRORLEVEL <> 53 THEN PRINT "TOUCH *.ZZZ failed" : FAILS = FAILS + 1
TOUCH T2.TMP /Z > E.TMP
IF ERRORLEVEL <> 1 OR EXISTS("T2.TMP") THEN PRINT "TOUCH /Z failed" : FAILS = FAILS + 1
125	REM The help of an internal or COM command with a usage error goes to the
REM BAT's output (a BAS utility in T2.BAT would nest too deeply to compile;
REM see genMore), and a switch is a usage error for HELP, too
OPEN "T2.BAT" FOR OUTPUT AS #1 : PRINT #1, "TYPE /Z" : PRINT #1, "FIND /Z x"
PRINT #1, "HELP /U VOL" : CLOSE #1
T2 > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "usage ERRORLEVEL failed" : FAILS = FAILS + 1
IF NOT EXISTS("\BD\BIN\HELP.TXT") THEN GOTO 130
C$ = "TYPE /Z" : M$ = "Usage: TYPE" : GOSUB 900
C$ = "TYPE /Z help" : M$ = "Prints the contents of" : GOSUB 900
C$ = "FIND /Z" : M$ = "Usage: FIND" : GOSUB 900
C$ = "HELP /U" : M$ = "Usage: HELP" : GOSUB 900
130	DEL T2.BAT
REM END sets ERRORLEVEL (0 by default), and falling off the end leaves it alone
OPEN "T1.BAS" FOR OUTPUT AS #1 : PRINT #1, "IF 1 THEN END 7 ELSE PRINT 1" : CLOSE #1
T1
IF ERRORLEVEL <> 7 THEN PRINT "END 7 failed" : FAILS = FAILS + 1
OPEN "T1.BAS" FOR OUTPUT AS #1 : PRINT #1, "DEL NOFILE.TMP : END" : CLOSE #1
T1 > E.TMP
IF ERRORLEVEL THEN PRINT "END failed" : FAILS = FAILS + 1
C$ = "END" : M$ = "Unable to find NOFILE.TMP" : GOSUB 900
REM SYSTEM is the same as END
OPEN "T1.BAS" FOR OUTPUT AS #1 : PRINT #1, "SYSTEM 5 : END 6" : CLOSE #1
T1
IF ERRORLEVEL <> 5 THEN PRINT "SYSTEM failed" : FAILS = FAILS + 1
REM A runtime error sets ERRORLEVEL to 1 (and ends any BAT file, too, hence COMMAND)
OPEN "T1.BAS" FOR OUTPUT AS #1 : PRINT #1, "ERROR 5" : CLOSE #1
COMMAND /C T1 > E.TMP
IF ERRORLEVEL <> 1 THEN PRINT "ERROR 5 failed" : FAILS = FAILS + 1
REM LINE INPUT reads each line of redirected input (the 2nd one is blank)
OPEN "T.TMP" FOR OUTPUT AS #1 : PRINT #1, "ab" : PRINT #1, "" : PRINT #1, "cd" : CLOSE #1
OPEN "T1.BAS" FOR OUTPUT AS #1 : PRINT #1, "LINE INPUT A$ : LINE INPUT B$ : LINE INPUT C$"
PRINT #1, "PRINT C$;B$;A$" : CLOSE #1
T1 < T.TMP > E.TMP
C$ = "LINE INPUT" : M$ = "cdab" : GOSUB 900
DEL T1.BAS
DEL T.TMP
DEL E.TMP
IF FAILS THEN PRINT "CMDS failed" ELSE PRINT "CMDS passed"
END
REM Add the first two characters of T.TMP's 4th line (DIR's first file) to R$
800	OPEN "T.TMP" FOR INPUT AS #1
FOR I = 1 TO 4 : LINE INPUT #1, L$ : NEXT : CLOSE #1
R$ = R$ + LEFT$(L$, 2) : RETURN
REM Check E.TMP for M$ (eg, an error message), and report C$ if it isn't there
900	F = 0 : OPEN "E.TMP" FOR INPUT AS #1
910	IF EOF(1) THEN GOTO 920
LINE INPUT #1, L$ : IF INSTR(L$, M$) = 0 THEN GOTO 910
F = 1
920	CLOSE #1 : IF F = 0 THEN PRINT C$; " message failed" : FAILS = FAILS + 1
RETURN
