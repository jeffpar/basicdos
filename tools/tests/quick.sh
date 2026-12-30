#!/bin/bash
# echo This command boots a BASIC-DOS test floppy (like ./boot.sh), runs FPUTESTS, DOSTESTS, BUFTESTS, CPUTESTS (CPU functions),
# R3TESTS (which, outside protected mode at ring 3, only says it was skipped), DLLTESTS (NE libraries, skipped in real mode), STRFUN, STRPOOL,
# ARRAYS, FLOW, EXPRERR (expression errors), CMDS (commands, pipes, redirection, and HELP), VARS (variable listings), FILEIO (sequential and random files),
# RUNFILE (RUN file), PRTUSING (PRINTF USING), MOVES (file and directory moves), ATTRS (file attributes), FCBTESTS (FCB
# functions), HARDERR (INT 24h hard error handling, using the empty drive B:; its ABORT test ends it with exit code 255),
# and PRINTF,
# and then quits; it then boots a test floppy
# on a machine with an 8087 (like ./boot.sh fpu), and runs FPUTESTS, VARS, STRFUN, and CMDS (again, for the HELP tests
# that the first floppy skips, since it has no HELP.TXT; see prep.sh).
# With FINAL binaries, it also boots that floppy on a machine with 64K, using the BDCONF of the 64K VT100 demo (DEBUG
# binaries don't fit in 64K), since the drivers, the kernel, and COMMAND.COM's core have little room to grow there.
# Finally, it boots a hard disk with both floppy drives empty (like ./boot.sh hd),
# and runs HARDERR from C:\TESTS\REGRESS to check hard disk data and metadata recovery, and ARCS (DIR, COPY, and TYPE of archives).
# IOERR checks BASIC file errors and VI save failures on both disk types.
# It's a very quick (and dirty) set of confidence tests.
# The exit code is non-zero if any test failed.
#
# NOTE: The BASIC-DOS boot sector's "Diskette loading..." message times out after 2 seconds (machine time),
# so the tests run unattended.
#
# The first command must be an internal command (eg, VER), because pc.js converts only the first
# command into a path (eg, "\DOSTESTS.COM"), which BASIC-DOS doesn't understand.  Also, since output
# at the end of a session may be truncated by QUIT, the last test is followed by SLEEP 1 (SLEEP.COM from os/util/misc).
#
cd "$(dirname "$0")/../.." || exit 1
. tools/runtime.sh
tools/tests/prep.sh src/configs/console/serial/fpe || exit 1
tools/tests/prep.sh src/configs/console/serial/fpu || exit 1
tools/tests/prep.sh src/configs/console/serial/hd || exit 1
log=$(mktemp)
#
# Since only DEBUG builds of COMMAND.COM display "Return code" after a program ends, we check
# ERRORLEVEL after each test program instead.
#
ok='IF ERRORLEVEL = 0 THEN PRINT "EXITOK" ELSE PRINT "EXITBAD"'
abort='IF ERRORLEVEL = 255 THEN PRINT "ABORTOK" ELSE PRINT "ABORTBAD"'
#
# The tests in TESTS\REGRESS aren't on PATH$, so they're run by path (commands containing backslashes must be
# separated with semicolons).
#
m='\TESTS\REGRESS\'
#
# run runs pc.js with the given arguments, appending its output to $log (and copying it to the console).  A DEBUG
# build halts after reporting an assertion failure, and one reported before a session has a console may appear only
# on a video display, so if this run reports one, halts (eg, because COMMAND.COM didn't fit in memory), or produces no
# output for 90 seconds, run stops pc.js and notes why in $log, which fails the checks below.
#
run() {
    local start off size idle=0 why pid
    start=$(($(wc -c < "$log")))
    off=$start
    $runtime tools/pc/pc.js "$@" <&0 >> "$log" &
    pid=$!
    while kill -0 $pid 2>/dev/null; do
        sleep 1
        size=$(($(wc -c < "$log")))
        if [ $size -gt $off ]; then
            tail -c +$((off + 1)) "$log" | head -c $((size - off))
            off=$size idle=0
        else
            idle=$((idle + 1))
        fi
        if tail -c +$((start + 1)) "$log" | grep -q "Assertion failure"; then
            why="an assertion failure"
        elif tail -c +$((start + 1)) "$log" | grep -q "System halted"; then
            why="the system halted"
        elif [ $idle -ge 90 ]; then
            why="90 seconds without output"
        else
            continue
        fi
        sleep 2
        kill $pid
        [ -t 0 ] && stty sane
        echo "quick.sh: stopped pc.js after $why" >> "$log"
        break
    done
    wait $pid
    tail -c +$((off + 1)) "$log"
}
run ibm5160 src/configs/console/serial/fpe "VER;MEM;${m}FPUTESTS;$ok;${m}DOSTESTS;$ok;${m}BUFTESTS;${m}CPUTESTS;$ok;${m}R3TESTS;$ok;${m}DLLTESTS;$ok;${m}STRFUN;${m}STRPOOL;${m}ARRAYS;${m}FLOW;${m}EXPRERR;${m}CMDS;${m}VARS;${m}FILEIO;${m}RUNFILE;${m}PRTUSING;${m}MOVES;${m}ATTRS;${m}FCBTESTS;$ok;${m}HARDERR;$abort;${m}IOERR.COM;$ok;${m}PRINTF;$ok;SLEEP 1;QUIT" --system=bd --version=2 --floppy --serial --normalize --nosync
run ibm5160 src/configs/console/serial/fpu "VER;MEM;${m}FPUTESTS;$ok;${m}VARS;${m}STRFUN;${m}CMDS;SLEEP 1;QUIT" --fpu --system=bd --version=2 --floppy --serial --normalize --nosync
m64=
if [ "$(cat tools/pc/disks/mkmode 2>/dev/null)" = FINAL ]; then
    m64=1
    run ibm5160 src/configs/console/serial/fpu "VER;MEM;QUIT" --config=machines/demos/bd/term/BDCONF --ram=64K --system=bd --version=2 --floppy --serial --normalize --nosync
fi
run ibm5160 src/configs/console/serial/hd "VER;CD TESTS\REGRESS;HARDERR;$abort;IOERR.COM;$ok;ARCS;SLEEP 1;QUIT" --system=bd --version=2 --target=10M --serial --normalize --nosync
if grep -q "Assertion failure" "$log" || grep -q "quick.sh: stopped" "$log" ||
   grep -q "Floating-point .*installed" "$log" || grep -q "failed" "$log" || grep -q "EXITBAD" "$log" || [ "$(grep -c "EXITOK" "$log")" -lt 10 ] ||
   [ "$(grep -c "STRFUN passed" "$log")" -lt 2 ] || ! grep -q "STRPOOL passed" "$log" ||
   ! grep -q "ARCS passed" "$log" || ! grep -q "ARRAYS passed" "$log" || ! grep -q "FLOW passed" "$log" || ! grep -q "EXPRERR passed" "$log" || [ "$(grep -c "CMDS passed" "$log")" -lt 2 ] ||
   [ "$(grep -c "VARS passed" "$log")" -lt 2 ] ||
   ! grep -Fq 'I% = -2147483647' "$log" || ! grep -Fq 'I# = 1.25' "$log" ||
   ! grep -Fq 'S$ = "hello"' "$log" || ! grep -Fq 'E$ = ""' "$log" ||
   ! grep -Fq 'A%(0 TO 2, 0 TO 3)' "$log" || ! grep -Fq 'Q%(1 TO 3)' "$log" ||
   ! grep -q "BUFTESTS passed" "$log" || ! grep -q "CPUTESTS passed" "$log" || ! grep -q "R3TESTS skipped" "$log" || ! grep -q "DLLTESTS skipped" "$log" ||
   ! grep -q "MOVES passed" "$log" || ! grep -q "ATTRS passed" "$log" || ! grep -q "FILEIO passed" "$log" || ! grep -q "RUNFILE passed" "$log" || ! grep -q "PRTUSING passed" "$log" || ! grep -q "FCBTESTS passed" "$log" ||
   [ "$(grep -c "HARDERR passed" "$log")" -lt 2 ] || [ "$(grep -c "HARDERR metadata passed" "$log")" -lt 2 ] ||
   [ "$(grep -c "HARDERR seek passed" "$log")" -lt 2 ] ||
   [ "$(grep -c "IOERR passed" "$log")" -lt 2 ] ||
   [ "$(grep -c "ABORTOK" "$log")" -lt 2 ] || grep -q "ABORTBAD" "$log" ||
   { [ -n "$m64" ] && ! grep -q "65,536 bytes total" "$log"; } ||
   ! grep -q "hello world!" "$log"; then
    echo "TESTS FAILED"; rm -f "$log"; exit 1
fi
echo "TESTS PASSED"; rm -f "$log"
