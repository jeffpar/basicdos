#!/bin/bash
#
# This command creates a drive [D:] containing the BASIC-DOS source code.  To
# build the source, at the "C:\>" prompt, type "D:", then "MKDOS", then "QUIT".
# Any modifications will be written back to the src directory.
#
# NOTE: While early BASIC-DOS builds were performed in a browser using a PCjs
# PC XT with PC DOS 2.00, our command-line build environment uses PC.js with a
# COMPAQ DeskPro 386 configuration running MS-DOS 3.20, in part because that
# machine has a real-time clock that MS-DOS 3.20 knows how to use.
#
# Drive D: is 30Mb (--target=30M), since the source directory (including the
# test binaries that tools/tests/prep.sh copies into the configs folders) has
# outgrown 10Mb, and MASM's listing (.LST) files need room, too (a 20Mb drive
# ran out of space; MS-DOS 3.20 volumes can't exceed 32Mb), although listings
# are currently off (each makefile sets LST=NUL).
#
# The --fat option (16-bit FAT, 2K clusters, 512 root entries) is also required
# because by default, pc.js gives a large volume 1024 root entries, which
# MS-DOS 3.20 apparently doesn't honor (it reads the volume as if the root
# directory had 512 entries, so all files appear to be corrupted).
#
# --exclude=MSDOS leaves out src/msdos, an optional clone of the MS-DOS sources
# (https://github.com/microsoft/MS-DOS), which is for reference only and is much
# too large for the drive.
#
# --speed=16 runs the CPU at up to 16 times the DeskPro 386's 16Mhz (pc.js
# simply runs flat out when the host can't keep up, and as of 2026-12-22, a
# higher multiplier is no faster); mk.sh uses the same multiplier.  Both run
# pc.js with bun, if it's installed, or else node (see tools/runtime.sh).
#
# After building, if pc.js exits normally (ie, via QUIT, which a successful
# build runs automatically), check that the drivers aren't too large to boot
# (see checkDrivers in tools/release.sh), and that a FINAL build still boots
# with 64K (see checkMemory), and then update the disk images of
# the build's mode with the new binaries (which requires PCJS; see gulpfile.js): a FINAL build
# updates disks/current (the disks that the web site uses), and a DEBUG build
# updates disks/debug (every disk but the release diskettes,
# BASICDOS-360K-DISK1, BASICDOS-360K-DISK2, and BASICDOS-1440K, and the 64K
# demo disks, BASICDOS-360K-M64 and BASICDOS-360K-TERM, which are FINAL only),
# unless "gulp watch" is running, which updates them itself a couple of seconds
# later.  If a build fails and you don't want the disks
# updated, use pc.js's "abort" command.
#
# Usage: mkdos.sh [FINAL, DEBUG, or ALL] [CLEAN] (in either case; the same
# modes as mk.sh).  FINAL builds non-debug binaries, DEBUG builds the
# traditional DEBUG binaries, and ALL (the default) builds DEBUG and then
# FINAL, so FINAL is the current mode afterward; package.json's "version" sets
# BASIC-DOS version (see tools/release.sh, which updates version.inc).  The C:
# AUTOEXEC.BAT always runs MKDOS without arguments, so for a FINAL build, we
# create an MKFINAL file in the source directory (D:\), which tells MKDOS.BAT
# to build FINAL binaries instead of DEBUG, and we remove it when pc.js exits.
# And since MAKE can't tell that the mode has changed, each mode keeps its own
# build outputs (see setMode in tools/release.sh, which records the last mode
# in tools/pc/disks/mkmode, and saves the other mode's outputs alongside it),
# so switching modes rebuilds only what's changed since that mode's last
# build.
#
# Use "mkdos.sh final clean" (or "mkdos.sh debug clean", or "mkdos.sh all
# clean") for a clean build: # we create a CLEAN file in the source directory,
# which tells MKDOS.BAT to run MKCLEAN.BAT first (which deletes CLEAN and all
# the build outputs).
#
# "mkdos.sh masm4 [FINAL or DEBUG]" (FINAL by default) instead checks that
# everything still assembles with MASM 4.00, whose symbol space is fixed (see
# AGENTS.md): it # copies the source directory to tools/pc/disks/tmp-masm4 and
# does a clean build there, with each component's MKDOS.BAT running
# "MAKE /I ASM=MASM", so that the ASM macro overrides the makefile's
# (ASM=MASM5) and one failure doesn't stop the rest (src, its build outputs,
# and the disk images aren't touched).  BDOS32 (os/dos32) is skipped, since
# it needs MASM 5.10B's larger symbol space.  It then lists every module that
# failed to assemble (or whose next step failed, such as WBOOT's boot sector
# check) or has less than MINFREE bytes of symbol space free, saves
# the build's output in tools/pc/disks/masm4.log, and removes the copy, exiting
# with 1 if any module failed.  It's an occasional check (eg, before a commit),
# not part of every build.
#
cd "$(dirname "$0")" || exit 1
usage() { echo "Usage: $0 [FINAL, DEBUG, or ALL] [CLEAN], or $0 MASM4 [FINAL or DEBUG]" >&2; exit 1; }
[ $# -le 2 ] || usage
. tools/release.sh
src=src
MINFREE=2048
masm4() {
    local dir=tools/pc/disks/tmp-masm4 log=tools/pc/disks/masm4.log start=$SECONDS pid idle=0 size=-1 code
    rm -rf "$dir" "$dir.json"
    rsync -a --exclude=/MKFINAL --exclude=/CLEAN --exclude=/msdos "$src/" "$dir/" || return 1
    find "$dir" -iname mkdos.bat -exec perl -pi -e 's/\bMAKE REL=/MAKE \/I ASM=MASM REL=/' {} +
    perl -pi -e 's/^CD \.\.\\DOS32\b/CD ..\\CMD/' "$dir/os/dos/mkdos.bat"
    touch "$dir/CLEAN"
    [ "$1" = FINAL ] && touch "$dir/MKFINAL"
    echo "Building with MASM 4.00 ($1) in $dir..."
    $runtime tools/pc/pc.js --disk=disks/historical/dos/MSDOS320-C400.json --dir="$dir" --normalize --speed=16 --target=30M --fat=16:2048:512 < /dev/null > "$log" 2>&1 &
    pid=$!
    #
    # A build that runs to the end QUITs, but if a step other than MAKE fails, the batch files stop at
    # a DOS prompt, so we also stop pc.js once a prompt is the last thing it displayed, or after two
    # minutes without any output (or in any case, after an hour).
    #
    while kill -0 $pid 2> /dev/null; do
        sleep 5
        if [ "$(wc -c < "$log")" -ne $size ]; then
            size=$(wc -c < "$log"); idle=0
        else
            idle=$((idle + 5))
        fi
        if tail -c 40 "$log" | tr -d '\r' | tail -1 | grep -Eq '^[A-Z]:\\[^ ]*>$' && [ $idle -ge 10 ] ||
           [ $idle -ge 120 ] || [ $((SECONDS - start)) -ge 3600 ]; then
            kill $pid; break
        fi
    done
    wait $pid 2> /dev/null
    rm -rf "$dir" "$dir.json"
    tr -d '\r' < "$log" | awk -v min=$MINFREE -v mode=$1 -v mins=$(((SECONDS - start + 30) / 60)) '
        / (MASM|masm) .*\.(ASM|asm),/ { for (i = 1; i <= NF; i++) if ($i ~ /\.(ASM|asm),/) { split($i, a, ","); mod = a[1] }; n++ }
        /Out of memory|\) ?: (error|Error)| [-:] error [0-9]+ \(ignored\)/ { bad[mod] = bad[mod] ? bad[mod] : $0 }
        /Bytes symbol space free/ { free[mod] = $1 }
        / [1-9][0-9]* Severe +Errors/ { if (!bad[mod]) bad[mod] = $0 }
        END {
            printf "MASM 4.00 %s build: %d modules in %d minutes\n", mode, n, mins
            for (m in bad) { printf "  %s failed: %s\n", m, bad[m]; nbad++ }
            for (m in free) if (free[m] + 0 < min && !(m in bad)) printf "  %s has %d bytes of symbol space free\n", m, free[m]
            if (!n) print "  (no modules were assembled; see the log)"
            exit (nbad || !n) ? 1 : 0
        }'
    code=$?
    echo "Full output: $log"
    return $code
}
if [ "$(echo "$1" | tr a-z A-Z)" = MASM4 ]; then
    getModes "${2:-FINAL}" && [ "$modes" != "DEBUG FINAL" ] || usage
    masm4 $modes
    exit
fi
getModes "$1" || usage
clean=
case "$(echo "$2" | tr a-z A-Z)" in
    "") ;;
    CLEAN) clean=1 ;;
    *) usage ;;
esac
trap 'rm -f '$src'/MKFINAL '$src'/CLEAN' EXIT
for mode in $modes; do
    setMode $mode
    rm -f $src/MKFINAL $src/CLEAN
    if [ $mode = FINAL ]; then
        touch $src/MKFINAL
    fi
    if [ -n "$clean" ]; then
        touch $src/CLEAN
    fi
    $runtime tools/pc/pc.js --disk=disks/historical/dos/MSDOS320-C400.json --dir=$src --exclude=MSDOS --normalize --speed=16 --target=30M --fat=16:2048:512 || exit
    checkDrivers $mode && checkMemory $mode && updateDisks || exit 1
done
