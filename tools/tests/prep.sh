#!/bin/bash
#
# Copies the BASIC-DOS test binaries and batch files into the specified configuration folder
# (eg, src/configs/console/serial/fpe) before boot.sh (in the repository root) or another script in tools/tests boots it.
#
# The files come from manifest.txt (nothing from ROOT or BD/BIN's COMMAND.COM or COMMAND.OVL, since pc.js adds the system files, and each configuration
# has its own BDSYS and, if needed, AUTOEXEC.BAT): programs (and HELP.TXT) from BD/BIN in BD\BIN, BASIC utilities from BD/BAS in BD\BAS, drivers from BD/SYS in BD\SYS, fonts from BD/FNT in BD\FNT, the libraries from BD/DLL in BD\DLL, the BD/DEMOS and TESTS
# files together in TESTS (only TESTS on a diskette; see below),
# the TESTS/REGRESS files (the regression tests) in TESTS\REGRESS, the TESTS/MISC files (other test programs) in
# TESTS\MISC, and the TOOLS files (except MSBASIC, and SYMDEB on a diskette) in TOOLS.  A test configuration's BDSYS sets PATH$ to all of
# them except TESTS and its subfolders (eg, "A:\BD\BIN;A:\BD\BAS;A:\TOOLS"); the tests are run by path or after CD \TESTS
# (or CD \TESTS\REGRESS), and those in TESTS\REGRESS by REGRESS.BAT (in TESTS), too.  There's no BD\SAMPLES folder, since only the release diskettes
# and the hard disk (see disks/disks.json) include the PC DOS BASIC samples.
#
# Only BDSYS and AUTOEXEC.BAT are tracked in those folders (see src/configs/.gitignore);
# everything else is copied here, so build the sources first (see mk.sh) to make sure the copies are current.
#
root=$(cd "$(dirname "$0")/../.." && pwd)
src="$root/src"
dir="$1"
if [ ! -f "$dir/BDSYS" ]; then
    echo "usage: $0 [configuration folder containing BDSYS]" >&2
    exit 1
fi
#
# manifest [section]
#
# Prints the files in a section of manifest.txt, with wildcards expanded.
#
manifest() {
    local f
    for f in $(awk -v s="[$1]" '/^\[/ {on = ($1 == s); next} on && NF && $1 !~ /^#/ {print $1}' "$root/manifest.txt"); do
        echo "$root"/$f
    done
}
files_bin=($(manifest BD/BIN | grep -v -E '/COMMAND\.(COM|OVL)$'))
files_bas=($(manifest BD/BAS))
files_sys=($(manifest BD/SYS))
files_fnt=($(manifest BD/FNT))
files_dll=($(manifest BD/DLL))
files_tests=($(manifest BD/DEMOS) $(manifest TESTS))
files_regress=($(manifest TESTS/REGRESS))
files_misc=($(manifest TESTS/MISC))
#
# A diskette configuration (whose PATH$ is on A:) leaves out the BD/BAS utilities that work on entire volumes (CHKDSK,
# DISKCOPY, FORMAT, LABEL, and SYS) or that no diskette test runs (ATTRIB, CLAUDE, COMP, FETCH, FTP, MODE, NET, PING, TERM, and WEB, plus HEXDUMP, whose CMDS.BAT tests are skipped where it isn't found), BD/SYS's drivers (VDISK.SYS, which only the demo machines use, along with BD/BIN's MOUNT.COM, and TCP.SYS, SMB.SYS, NE2000.SYS, E100.SYS, and RTL8139.SYS, which only the network utilities use), BD/FNT's fonts (which only MODE uses), BD/BIN's DEBUG.COM (the largest EXT program, which no diskette test uses), SERVER.COM (which needs a network), ARCHIVE.COM (with the ARCS test, which quick.sh runs on the hard disk), and V86.COM (which only mmutest.sh uses, and which only fpe keeps; see below), the BD/DEMOS files (eg, DIR.BAS and PAINT.BAS), and the TESTS files that only run by
# hand (BENCH.BAS, STRESS.BAT, GFXTESTS.BAS, MICRO.BAS, PRIMES.BAT, PRIMES.EXE, WINTESTS.EXE, and CDTESTS.BAS, which needs a CD-ROM
# drive; bench.sh copies its own BENCH.BAS), which no diskette test uses, to keep enough free space on a 360K test floppy for MOVES, FCBTESTS,
# and HARDERR; use the hd configuration for them.  It also has only one of the BD\DLL libraries, DOSCALLS.DLL (which DLLTESTS needs), since only LINK386 uses the others.
#
if grep -q 'PATH\$="A:' "$dir/BDSYS"; then
    files_bas=($(printf '%s\n' "${files_bas[@]}" | grep -v -E '/(ATTRIB|CHKDSK|CLAUDE|COMP|DISKCOPY|FETCH|FORMAT|FTP|HEXDUMP|LABEL|MODE|NET|PING|SYS|TERM|WEB)\.BAS$'))
    files_sys=()
    files_fnt=()
    files_bin=($(printf '%s\n' "${files_bin[@]}" | grep -v -E '/(ARCHIVE\.COM|DEBUG\.COM|MOUNT\.COM|SERVER\.COM|V86\.COM)$'))
    files_dll=($(printf '%s\n' "${files_dll[@]}" | grep -E '/DOSCALLS\.DLL$'))
    files_tests=($(manifest TESTS | grep -v -E '/(BENCH\.BAS|STRESS\.BAT)$'))
    files_regress=($(printf '%s\n' "${files_regress[@]}" | grep -v -E '/ARCS\.(ARC|BAS|ZIP)$'))
    files_misc=($(printf '%s\n' "${files_misc[@]}" | grep -v -E '/((CDTESTS|GFXTESTS|MICRO)\.BAS|PRIMES\.(BAT|EXE)|WINTESTS\.EXE)$'))
fi
#
# The fpe configuration keeps V86.COM, which mmutest.sh runs on every machine (V86TESTS needs an 80386, and elsewhere it
# must report that V86 mode isn't available), but leaves out HELP.TXT (about 41K), so that there's still enough free space
# for DOSTESTS, BUFTESTS, and EXPRERR; CMDS.BAT skips its HELP tests where HELP.TXT isn't found, and quick.sh runs CMDS
# on the fpu configuration, too.  It also leaves out TOUCH.BAS, whose CMDS.BAT tests are skipped in the same way, and
# MSDOS.COM, which no script runs there.
#
if [ "$(basename "$dir")" = fpe ]; then
    files_bin=($(manifest BD/BIN | grep -v -E '/(ARCHIVE\.COM|COMMAND\.(COM|OVL)|DEBUG\.COM|HELP\.TXT|MOUNT\.COM|MSDOS\.COM|SERVER\.COM)$'))
    files_bas=($(printf '%s\n' "${files_bas[@]}" | grep -v '/TOUCH\.BAS$'))
fi
#
# The fpu configuration, which has HELP.TXT instead, leaves out TESTS\MISC (which no script runs there; use fpe for
# those programs), MSDOS.COM and VI.COM (which no test that quick.sh runs there uses), and the regression tests that
# need the most free space themselves (BUFTESTS, FCBTESTS, FILEIO, HARDERR, IOERR, and MOVES, which quick.sh runs on
# fpe, and which REGRESS.BAT can't find here), so that there's enough free space for CMDS (eg, the directories its
# COPY /S test creates), even with the larger system files of a DEBUG build.
#
# The m64 configuration, whose AUTOEXEC.BAT runs only MEM, leaves out the same files, since otherwise its files don't
# fit on a 360K diskette.
#
if [ "$(basename "$dir")" = fpu ] || [ "$(basename "$dir")" = m64 ]; then
    files_bin=($(printf '%s\n' "${files_bin[@]}" | grep -v -E '/(MSDOS|VI)\.COM$'))
    files_regress=($(printf '%s\n' "${files_regress[@]}" | grep -v -E '/((BUFTESTS|FCBTESTS|HARDERR|IOERR)\.COM|(FILEIO|IOERR|MOVES)\.BAS)$'))
    files_misc=()
fi
#
# MSBASIC.EXE isn't needed in a test configuration (bench.sh copies its own), and leaving it out keeps enough free
# space on a 360K test floppy for FCBTESTS, which writes a 16643-byte file.  No test uses SYMDEB.EXE either, so a
# diskette configuration leaves it out too, to keep enough free space for HARDERR, which extends a file to 12288 bytes.
#
files_tools=($(manifest TOOLS | grep -v '/MSBASIC\.EXE$'))
if grep -q 'PATH\$="A:' "$dir/BDSYS"; then
    files_tools=($(printf '%s\n' "${files_tools[@]}" | grep -v '/SYMDEB\.EXE$'))
fi
#
# copy [subfolder] [files...]
#
# Older versions of this script copied everything into the root (including HELP.TXT, which is now in BD), so we
# also remove any root copy of a file that now belongs in a subfolder.
#
copy() {
    local sub="$1"; shift
    local target="$dir${sub:+/$sub}"
    mkdir -p "$target" || exit 1
    for f in "$@"; do
        if [ -f "$f" ]; then
            cp -p "$f" "$target/"
            [ -n "$sub" ] && rm -f "$dir/$(basename "$f")"
        else
            echo "warning: ${f#$root/} not found (has it been built?)" >&2
        fi
    done
}
#
# Older versions of this script also used BASIC, BIN, EXT (now BD), and SAMPLES folders, so remove those copies; BD,
# TESTS, and TOOLS are recreated, since older versions put the test programs (and the tools) in other folders, and BD
# may hold utilities that this configuration leaves out.
#
rm -rf "${dir:?}/BASIC" "${dir:?}/BIN" "${dir:?}/EXT" "${dir:?}/SAMPLES" "${dir:?}/BD" "${dir:?}/TESTS" "${dir:?}/TOOLS"
copy BD/BIN "${files_bin[@]}"
copy BD/BAS "${files_bas[@]}"
[ ${#files_sys[@]} -gt 0 ] && copy BD/SYS "${files_sys[@]}"
[ ${#files_fnt[@]} -gt 0 ] && copy BD/FNT "${files_fnt[@]}"
copy BD/DLL "${files_dll[@]}"
copy TESTS "${files_tests[@]}"
copy TESTS/REGRESS "${files_regress[@]}"
[ ${#files_misc[@]} -gt 0 ] && copy TESTS/MISC "${files_misc[@]}"
copy TOOLS "${files_tools[@]}"
if [ ! -f "$dir/TESTS/REGRESS/DOSTESTS.COM" ]; then
    echo "error: DOSTESTS.COM is missing from $dir/TESTS/REGRESS" >&2
    exit 1
fi
