#!/bin/bash
#
# Usage: ./boot.sh [config] [pc.js arguments...]
#
# Builds and boots BASIC-DOS with one of the configurations in src/configs/console, after
# tools/tests/prep.sh copies the test binaries into it.  Any additional arguments are passed to pc.js
# (eg, --halt, or a list of commands to run, such as "VER;MEM", which pc.js adds to CONFIG.BD's SHELL
# line, or if they don't fit, to AUTOEXEC.BAT).  Changes to the boot disk are NOT saved back to the
# config folder (--nosync).
#
# The machine is a 2Mb IBM PC AT (ibm5170 with --ram=2M, which pc.js splits into 640K of conventional memory and 1408K
# of extended memory, unless another --ram is given), whose real-time clock sets the date and time.  No
# configuration's CONFIG.BD has a "CPU=8088" line, so BASIC-DOS runs in protected mode, the default on an 80286 or
# later (press R at the boot message for real mode, or see tools/tests/mmutest.sh's real machine).
#
# "86box" doesn't use pc.js: it boots the 1.44M release diskette in 86Box (the build with the internal debugger
# window, unless BOX86 is the path of another one), on a 233Mhz Pentium with an Award BIOS, 64Mb of memory, a VGA
# (Voodoo3), and a PS/2 mouse, with the 20Mb hard disk of the demo machines as C:.  Any additional arguments are passed
# to 86Box.  The machine's folder is tools/pc/disks/86box, where "gulp 86box" builds both disks every time, from the
# same files as the ones in disks/current but with the latest build's binaries (FINAL or DEBUG), so changes that the
# machine makes to them aren't kept.  The folder's configuration starts as a copy of tools/86box/86box.cfg, and then
# keeps whatever you change in 86Box; delete the folder to start over.
#
#   fpe     floppy, console on COM1, no FPU (the default)
#   fpu     floppy, console on COM1, with an 80287
#   hd      10Mb hard disk (C:), console on COM1 (see tools/tests/testhd.sh for booting BASIC-DOS from
#           a diskette with an MS-DOS-formatted hard disk instead)
#   86box   1.44M release diskette (BASICDOS-1440K) and 20Mb hard disk (BASICDOS-20MB) in 86Box
#
cd "$(dirname "$0")" || exit 1
name=${1:-fpe}
[ $# -gt 0 ] && shift
machine=ibm5170
case "$name" in
    fpe)    cfg=serial/fpe; opts="--floppy --serial" ;;
    fpu)    cfg=serial/fpu; opts="--floppy --serial --fpu" ;;
    hd)     cfg=serial/hd;  opts="--target=10M --serial" ;;
    86box)
        box=${BOX86:-$HOME/Projects/GitHub/emulators/86Box/idw/src/86Box.app/Contents/MacOS/86Box}
        if [ ! -x "$box" ]; then echo "error: $box not found" >&2; exit 1; fi
        vm=tools/pc/disks/86box
        mkdir -p $vm || exit 1
        [ -f $vm/86box.cfg ] || cp tools/86box/86box.cfg $vm || exit 1
        export PCJS=${PCJS:-$PWD/../pcjs}
        #
        # "gulp watch" uses the same staging folders, so let it finish any updates first.
        #
        while [ -e tools/pc/disks/watch.busy ] && kill -0 "$(cat tools/pc/disks/watch.pid)" 2>/dev/null; do sleep 1; done
        echo "building the disks..."
        if ! npx gulp 86box --silent > /dev/null; then
            echo "error: unable to build the disks (run \"npx gulp 86box\" for details)" >&2; exit 1
        fi
        chmod u+w $vm/*.img || exit 1           # (pc.js makes raw images read-only)
        exec "$box" --vmpath "$PWD/$vm" --image "a:$PWD/$vm/BASICDOS-1440K.img" "$@" ;;
    *)      echo "usage: $0 [fpe|fpu|hd|86box] [pc.js arguments...]" >&2; exit 1 ;;
esac
cfg=src/configs/console/$cfg
ram=--ram=2M
case " $* " in *" --ram="*) ram= ;; esac
tools/tests/prep.sh $cfg || exit 1
tools/pc/pc.js $machine $cfg "$@" --sys=bd:2 $opts $ram --normalize --nosync
