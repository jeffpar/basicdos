#!/usr/bin/env node
/**
 * Checks that BASDEV.COM still fits where it has to while BASIC-DOS boots (mk.sh and mkdos.sh run this after every
 * build; see checkDrivers in tools/release.sh).  These are limits on addresses, not on memory: nothing checks them
 * at boot, and a BASDEV.COM that exceeds one doesn't boot (at best, it displays "Load error").
 *
 *   1. The boot code loads all of BASDEV.COM (the drivers and devinit) at 970h, in segment 0, so it must end below 64K.
 *   2. On an 80386, whose CPU driver keeps the most code, devinit moves to the end of the drivers, plus room for CDD
 *      to grow (see chk_cpu in src/os/dev/devinit.asm), and its new address must also be below 64K.
 *   3. On a machine with only 64K, the release diskettes' CONFIG.BD, which devinit reads just after itself, must fit in
 *      what's left (FINAL builds only, since those diskettes never have DEBUG binaries).
 *
 * It displays how many bytes the drivers can grow before they reach the first of those limits, and fails if they're
 * past any of them.  It also displays a warning (but doesn't fail) if FDD's track buffer, which follows the drivers in
 * protected mode, would have to be smaller than a track on a machine that keeps every driver (see i9 in devinit.asm).
 *
 * Usage: node tools/misc/chkdev.js [FINAL or DEBUG] [--src=folder] [--devinit=286 or 386]
 *
 * FINAL is the default, --src names another copy of the src folder, and --devinit instead displays the address that
 * devinit moves to on an 80286 or 80386 (for tools/tests/pmboot.sh).
 */

import fs from "fs";
import path from "path";

const LIMIT = 0x10000;
const BIOS_END = 0x970;                 // see bios.inc
const SECTOR = 512;
const PARA = 16;
const CD_SECBYTES = 2048;               // see cdc.inc
const FDD_BUFSECS = 18;                 // see dev.inc
const SBUF8_LEN = 576;                  // see moudev.asm

let mode = "FINAL", src = "src", devinitCPU = "";
for (let arg of process.argv.slice(2)) {
    if (/^(final|debug)$/i.test(arg)) {
        mode = arg.toUpperCase();
    } else if (arg.startsWith("--src=")) {
        src = arg.slice(6);
    } else if (/^--devinit=[23]86$/.test(arg)) {
        devinitCPU = arg.slice(10);
    } else {
        console.error("Usage: chkdev.js [FINAL or DEBUG] [--src=folder] [--devinit=286 or 386]");
        process.exit(1);
    }
}

const root = path.join(path.dirname(new URL(import.meta.url).pathname), "../..");
const obj = path.join(src, "os/dev/OBJ");

function roundUp(n, multiple)
{
    return Math.ceil(n / multiple) * multiple;
}

/**
 * symbol(module, name)
 *
 * Returns the offset of a public symbol from a module's LINK map.
 */
function symbol(module, name)
{
    let map = fs.readFileSync(path.join(obj, module + ".MAP"), "latin1");
    let match = map.match(new RegExp("^ [0-9A-F]{4}:([0-9A-F]{4})\\s+" + name + "\\s*$", "im"));
    if (!match) throw new Error(name + " not found in " + module + ".MAP");
    return parseInt(match[1], 16);
}

/**
 * main()
 *
 * Displays the results, and returns the exit code.
 */
function main()
{
    let basdev = fs.readFileSync(path.join(obj, "BASDEV.COM"));
    let boot = fs.statSync(path.join(src, "os/boot/OBJ/BOOT2.COM")).size;
    //
    // Each driver's header begins with its size, and devinit's fake header, which begins with -1, ends the list.
    //
    let sizes = [], pos = boot;
    while (basdev.readUInt16LE(pos) != 0xFFFF) {
        let size = basdev.readUInt16LE(pos);
        if (!size || size % PARA || pos + size > basdev.length - 2) throw new Error("invalid driver header in BASDEV.COM");
        sizes.push(size);
        pos += size;
    }
    let drivers = pos - boot;                                           // the total size of the drivers
    //
    // The first driver, CPU, keeps everything but its initialization code on an 80386, and less on an 80286 (see cpu_len).
    //
    let cpu = roundUp(symbol("386DEV", devinitCPU == "286" ? "v86_begin" : "ddcpu_init"), PARA);
    let devinit = BIOS_END + drivers - (sizes[0] - cpu) + CD_SECBYTES + PARA;
    if (devinitCPU) {
        console.log(devinit);
        return 0;
    }
    let limits = [];
    //
    // The boot code reads whole sectors, and the first one also has the boot code itself (BOOT2.COM), which it leaves out.
    //
    let maxSize = Math.floor((LIMIT - BIOS_END + boot) / SECTOR) * SECTOR;
    limits.push([maxSize - basdev.length, "BASDEV.COM has to load below 64K"]);
    limits.push([LIMIT - PARA - devinit, "devinit has to stay below 64K on an 80386"]);
    if (mode == "FINAL") {
        let maxSectors = 0;
        for (let file of ["disks/release/CONFIG.BD", "disks/release/1440K/CONFIG.BD"]) {
            let text = fs.readFileSync(path.join(root, file), "latin1").replace(/\r?\n/g, "\r\n");
            maxSectors = Math.max(maxSectors, Math.ceil(text.length / SECTOR));
        }
        let config = BIOS_END + drivers + symbol("DEVINIT", "mc_end");  // devinit reads it at the next sector boundary
        limits.push([LIMIT - maxSectors * SECTOR - config, "the release diskettes' CONFIG.BD has to fit in 64K"]);
    }
    limits.sort((a, b) => a[0] - b[0]);
    let [room, reason] = limits[0];
    if (room < 0) {
        for (let [n, why] of limits) {
            if (n < 0) console.error("error: BASDEV.COM (" + mode + ") is " + -n + " bytes too large: " + why);
        }
        return 1;
    }
    console.log("BASDEV.COM (" + mode + "): the drivers can grow by " + Math.floor(room / PARA) * PARA + " bytes (" + reason + ")");
    //
    // With every driver loaded, each one keeps what precedes its initialization code (and MOUSE and CDD, a buffer, too).
    //
    let end = BIOS_END + cpu;
    end += fs.statSync(path.join(obj, "NULDEV.COM")).size;
    for (let [module, name, extra] of [
        ["VKDDEV", "ddvkd_init", 0], ["COMDEV", "ddcom_init", 0], ["LPTDEV", "ddlpt_init", 0], ["CLKDEV", "ddclk_init", 0],
        ["FDDDEV", "ddfdd_init", 0], ["HDDDEV", "ddhdd_init", 0], ["CDCDEV", "ddcdc_init", 0], ["CDDDEV", "ddcdd_init", CD_SECBYTES],
        ["PIPEDEV", "ddpipe_init", 0], ["FPUDEV", "ddfpu_init", 0], ["MOUDEV", "ddmou_init", SBUF8_LEN], ["SNDDEV", "ddsnd_init", 0]
    ]) {
        end += roundUp(symbol(module, name) + extra, PARA);
    }
    let sectors = Math.floor((LIMIT - PARA - end) / SECTOR);
    if (sectors < FDD_BUFSECS) {
        console.log("warning: with every driver loaded, FDD's buffer has room for only " + sectors + " sectors, not " + FDD_BUFSECS);
    }
    return 0;
}

try {
    process.exitCode = main();
} catch (err) {
    console.error("error: unable to check BASDEV.COM: " + err.message);
    process.exitCode = 1;
}
