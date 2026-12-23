#!/bin/bash
#
# Usage: tools/tests/mmutest.sh [8088] [real] [pm] [r3] [386] [r386] [multi] [pool] [tools]
#
# Runs quick.sh's floppy tests (FPUTESTS through PRINTF, with CPUTESTS, R3TESTS, and DLLTESTS last), followed by V86TESTS (in V86.COM's
# V86 machine, which only the "386" and "r386" machines have), on these test machines:
#
#   8088    an IBM PC XT (ibm5160), where CPU keeps only what an 8088 needs
#   real    a 2Mb IBM PC AT (ibm5170) with a "CPU=8088" line, where CPU acts as it does on an 8088, so BASIC-DOS runs in
#           real mode; it also runs a DLL's DOS stub (LINK's default one, whose stack is very small), which must print its message
#   pm      a 2Mb IBM PC AT, where CPU manages extended memory and BASIC-DOS runs in protected mode, by default, with
#           a "RING=0" line, so that programs run at ring 0 and every test runs (including CPUTESTS and HARDERR's INT 13h
#           hook tests)
#   r3      the same machine without the "RING=0" line, so that programs (and COMMAND.COM) run at ring 3, as they do
#           by default in protected mode, where CPUTESTS and HARDERR's hook tests print that they were skipped instead
#   386     a 2Mb COMPAQ DeskPro 386 (compaq386) with a "RING=0" line, where CPU uses the 80386's features, by default
#           (CPUTESTS also tests its selectors beyond 64K)
#   r386    the same machine without the "RING=0" line
#   multi   the "r3" machine with a second console (on its video adapter), since sysinit then loads the first SHELL from
#           another session's LDT; it runs only R3TESTS, since some tests (eg, HARDERR) won't run beside another session
#   pool    the "r3" machine with 9 sessions and a "CPU=80286" line, where MEMTESTS fills the system area's pool of PMBs and LDT descriptors
#           from 7 sessions at once, and checks that their LDTs can move, and that the system recovers
#   tools   the "r3" machine with a hard disk, where MAKE rebuilds PRIMES.EXE and SLEEP.COM with the protected-mode build
#           tools in src/tools/bd/bin (see tools/misc/mkne.js), which must match the binaries of the last build, runs EXEMOD
#           and MAPSYM, which must succeed, and builds MEM32.EXE, FIND16.EXE, and FIND32.EXE with src/os/sdk's MK.BAT and makefile (MASM5, LINK386, CL386
#           and MAPSYM32, which are OS/2 programs that use the libraries in BD\DLL, and LINK), each with a symbol file, and runs FIND16 (an OS/2 program, too; the 32-bit
#           programs need an 80386)
#
# By default, it runs all nine.  Every machine except "8088" boots a modified copy of the configuration, in
# tools/pc/disks/tmp-mmupm, which is deleted afterward.  The exit code is non-zero if any test failed.
#
cd "$(dirname "$0")/../.." || exit 1
. tools/runtime.sh
fpe=src/configs/console/serial/fpe
tmp=tools/pc/disks/tmp-mmupm
tools/tests/prep.sh $fpe || exit 1
ok='IF ERRORLEVEL = 0 THEN PRINT "EXITOK" ELSE PRINT "EXITBAD"'
abort='IF ERRORLEVEL = 255 THEN PRINT "ABORTOK" ELSE PRINT "ABORTBAD"'
m='\TESTS\REGRESS\'
cmds="VER;MEM;${m}FPUTESTS;$ok;${m}DOSTESTS;$ok;${m}BUFTESTS;${m}STRFUN;${m}STRPOOL;${m}ARRAYS;${m}FLOW;${m}EXPRERR;${m}CMDS;${m}VARS;${m}FILEIO;${m}RUNFILE;${m}PRTUSING;${m}MOVES;${m}ATTRS;${m}FCBTESTS;$ok;${m}HARDERR;$abort;${m}IOERR.COM;$ok;${m}PRINTF;$ok;${m}CPUTESTS;$ok;${m}R3TESTS;$ok;${m}DLLTESTS;$ok;V86 \\TESTS\\MISC\\V86TESTS;SLEEP 1;QUIT"
log=$(mktemp)
failed=
for name in ${@:-8088 real pm r3 386 r386 multi pool tools}; do
    meta="HARDERR metadata passed"; seek="HARDERR seek passed"; above="BUFTESTS passed"; r3t="R3TESTS skipped"
    v86="V86 mode not available"; dll="DLLTESTS skipped"; stub=; run=$cmds
    case $name in
        8088)   args="ibm5160 $fpe"; cpu="CPU type 0 (hardware 0)" ;;
        real)   rm -rf $tmp
                cp -R $fpe $tmp || exit 1
                echo CPU=8088 >> $tmp/CONFIG.BD
                cp src/os/dll/os2/OBJ/KBDCALLS.DLL $tmp/STUB.EXE || exit 1
                stub="This program cannot be run in DOS mode."; run="VER;STUB;$cmds"
                args="ibm5170 $tmp --ram=2M"; cpu="CPU type 0 (hardware 2)" ;;
        multi)  rm -rf $tmp
                cp -R $fpe $tmp || exit 1
                grep -v "^SKIP=" $fpe/CONFIG.BD > $tmp/CONFIG.BD
                echo 'SHELL=BD\BIN\COMMAND.COM' >> $tmp/CONFIG.BD
                $runtime tools/pc/pc.js ibm5170 $tmp --ram=2M "VER;MEM;\TESTS\REGRESS\R3TESTS;$ok;SLEEP 1;QUIT" --sys=bd:2 --floppy --serial --normalize --nosync | tee "$log"
                if ! grep -q "R3TESTS passed" "$log" || ! grep -q "EXITOK" "$log"; then
                    failed="$failed $name"
                fi
                continue ;;
        pool)   rm -rf $tmp
                cp -R $fpe $tmp || exit 1
                grep -v "^SESSIONS=" $fpe/CONFIG.BD > $tmp/CONFIG.BD
                printf 'CPU=80286\nSESSIONS=9\n' >> $tmp/CONFIG.BD
                $runtime tools/pc/pc.js ibm5170 $tmp --ram=2M "VER;\TESTS\MISC\MEMTESTS;MEM;TYPE CONFIG.BD | FIND \"CPU\";SLEEP 1;QUIT" --sys=bd:2 --floppy --serial --normalize --nosync | tee "$log"
                if ! grep -q "MEMTESTS passed" "$log" || ! grep -q "MEMTESTS pool full" "$log" || grep -q "CPU fault" "$log" ||
                   grep -q "MEMTESTS failed" "$log" || ! grep -q "^CPU=80286" "$log"; then
                    failed="$failed $name"
                fi
                continue ;;
        tools)  rm -rf $tmp
                src=src
                mkdir -p $tmp/MT/MISC/OBJ $tmp/MT/OBJ $tmp/OS/INC $tmp/TOOLS || exit 1
                printf 'SKIP=VKD\nCON=COM1:9600,N,8,1\nPATH$="C:\\BD\\BIN;C:\\BD\\BAS;C:\\TOOLS"\nSHELL=BD\\BIN\\COMMAND.COM\n' > $tmp/CONFIG.BD
                tools/tests/prep.sh $tmp || exit 1
                cp $src/tools/dos/bin/*.EXE $tmp/TOOLS/ && cp $src/tools/os2/bin32/* $tmp/TOOLS/ && cp $src/tools/bd/bin/*.EXE $tmp/TOOLS/ || exit 1
                cp $src/os/inc/*.inc $tmp/OS/INC/ && cp $src/tests/misc/primes.asm $src/tests/misc/PRIMES.DEF $tmp/MT/MISC/ &&
                    cp $src/os/util/misc/sleep.asm $tmp/MT/ || exit 1
                cp $src/tests/misc/OBJ/PRIMES.EXE $tmp/MT/REF.EXE && cp $src/os/util/misc/OBJ/SLEEP.COM $tmp/MT/REF.COM || exit 1
                mkdir -p $tmp/OS/SDK && cp $src/os/sdk/*.asm $src/os/sdk/*.c $src/os/sdk/*.h $src/os/sdk/*.DEF $src/os/sdk/makefile $src/os/sdk/mk.bat $tmp/OS/SDK/ || exit 1
                #
                # These rules use the same commands and switches as the rules in the TESTS and UTIL\MISC makefiles.
                #
                sed 's/$/\r/' > $tmp/MT/MAKEFILE <<'EOF'
MISC\OBJ\PRIMES.EXE: MISC\PRIMES.ASM MISC\PRIMES.DEF
	MASM5 /MX /R /D$(REL) /I..\OS\INC MISC\$*.ASM,MISC\OBJ\$*.OBJ,NUL;
	LINK MISC\OBJ\$*.OBJ,OBJ\$*.EXE;
	LINK MISC\OBJ\$*.OBJ,$@/ALIGN:16,MISC\OBJ\$*.MAP/MAP,,MISC\$*.DEF;
	DEL MISC\OBJ\$*.OBJ
	DEL OBJ\$*.EXE
	CD MISC\OBJ
	MAPSYM $*.MAP
	CD ..\..

OBJ\SLEEP.COM: SLEEP.ASM
	MASM5 /MX /R /D$(REL) /I. /I..\OS\INC $*.ASM,OBJ\$*.OBJ,NUL;
	LINK OBJ\$*.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	EXE2BIN OBJ\$*.EXE $@
	CD OBJ
	MAPSYM $*.MAP
	CD ..

M.SYM: OBJ\SLEEP.COM
	LINK OBJ\SLEEP.OBJ,M.EXE,M.MAP/MAP;
	EXEMOD M.EXE /MIN 400
	MAPSYM M
EOF
                $runtime tools/pc/pc.js ibm5170 $tmp --ram=2M "VER;CD MT;MAKE REL=$(cat tools/pc/disks/mkmode) MAKEFILE;$ok;COMP MISC\OBJ\PRIMES.EXE REF.EXE;COMP OBJ\SLEEP.COM REF.COM;DIR M.SYM;DIR MISC\OBJ\*.SYM;DIR OBJ\*.SYM;CD \OS\SDK;MK $(cat tools/pc/disks/mkmode);$ok;DIR *.EXE;DIR *.SYM;FIND16 /C NAME MEM32.DEF;SLEEP 1;CD \;QUIT" \
                    --sys=bd:2 --target=10M --serial --normalize --nosync --speed=8 | tee "$log"
                if ! grep -q "Assembler Version 5.10BD" "$log" || ! grep -q "Linker  Version 5.01.17BD" "$log" || ! grep -q "Utility  Version 4.07BD" "$log" ||
                   ! grep -q "Utility  Version 4.02BD" "$log" || ! grep -q "Generator  Version 4.00BD" "$log" ||
                   [ "$(grep -c "^EXITOK" "$log")" -ne 2 ] || grep -q "EXITBAD" "$log" || grep -q "CPU fault" "$log" ||
                   [ "$(grep -c "Files compare ok" "$log")" -ne 2 ] || ! grep -q "Linker  Version 1.01.015" "$log" ||
                   ! grep -q "^M  *SYM " "$log" || ! grep -q "^PRIMES  *SYM " "$log" || ! grep -q "^SLEEP  *SYM " "$log" || ! grep -q "^FIND16  *SYM " "$log" || ! grep -q "^MEM32  *SYM " "$log" || ! grep -q "^FIND32  *SYM " "$log" || ! grep -q "Generator  Version 6.01" "$log" || ! grep -q "^MEM32  *EXE " "$log" || ! grep -q "^FIND32  *EXE " "$log" || ! grep -q "^MEM32\.DEF: 1" "$log" ||
                   ! grep -q "386 C Compiler" "$log"; then
                    failed="$failed $name"
                fi
                continue ;;
        pm|r3|386|r386)
                rm -rf $tmp
                cp -R $fpe $tmp || exit 1
                dll="DLLTESTS passed"
                case $name in
                    *386) args="compaq386 $tmp --ram=2M"; cpu="CPU type 3 (hardware 3)"; v86="V86TESTS passed" ;;
                    *)    args="ibm5170 $tmp --ram=2M"; cpu="CPU type 2 (hardware 2)" ;;
                esac
                if [ $name = pm ] || [ $name = 386 ]; then
                    echo RING=0 >> $tmp/CONFIG.BD
                    above="BUFTESTS block above 1Mb"
                else
                    cpu="CPUTESTS skipped"; meta="HARDERR hook tests skipped"; seek=$meta; r3t="R3TESTS passed"
                fi ;;
        *)      echo "usage: $0 [8088] [real] [pm] [r3] [386] [r386] [multi] [pool] [tools]" >&2; exit 1 ;;
    esac
    $runtime tools/pc/pc.js $args "$run" --sys=bd:2 --floppy --serial --normalize --nosync | tee "$log"
    if grep -q "Floating-point .*installed" "$log" || grep -q "failed" "$log" || grep -q "EXITBAD" "$log" ||
       [ "$(grep -c "EXITOK" "$log")" -lt 7 ] || ! grep -q "$cpu" "$log" || ! grep -q "$dll" "$log" || ! grep -Fq "$stub" "$log" ||
       ! grep -q "STRFUN passed" "$log" || ! grep -q "STRPOOL passed" "$log" ||
       ! grep -q "ARRAYS passed" "$log" || ! grep -q "FLOW passed" "$log" || ! grep -q "EXPRERR passed" "$log" ||
       ! grep -q "CMDS passed" "$log" || ! grep -q "VARS passed" "$log" ||
       ! grep -Fq 'I% = -2147483647' "$log" || ! grep -Fq 'I# = 1.25' "$log" ||
       ! grep -Fq 'S$ = "hello"' "$log" || ! grep -Fq 'E$ = ""' "$log" ||
       ! grep -Fq 'A%(0 TO 2, 0 TO 3)' "$log" || ! grep -Fq 'Q%(1 TO 3)' "$log" ||
       ! grep -q "BUFTESTS passed" "$log" || ! grep -q "$above" "$log" ||
       ! grep -q "MOVES passed" "$log" || ! grep -q "ATTRS passed" "$log" || ! grep -q "FILEIO passed" "$log" ||
       ! grep -q "RUNFILE passed" "$log" || ! grep -q "PRTUSING passed" "$log" || ! grep -q "FCBTESTS passed" "$log" ||
       ! grep -q "HARDERR passed" "$log" || ! grep -q "$meta" "$log" ||
       ! grep -q "$seek" "$log" || ! grep -q "IOERR passed" "$log" || ! grep -q "$r3t" "$log" ||
       ! grep -q "ABORTOK" "$log" || grep -q "ABORTBAD" "$log" ||
       ! grep -q "hello world!" "$log" || ! grep -q "$v86" "$log"; then
        failed="$failed $name"
    fi
done
rm -rf $tmp
rm -f "$log"
if [ -n "$failed" ]; then
    echo "TESTS FAILED:$failed"; exit 1
fi
echo "TESTS PASSED"
