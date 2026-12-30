#!/usr/bin/env node
/**
 * Checks that the demo diskettes for 64K machines still boot (mk.sh and mkdos.sh run this after every FINAL build; see
 * checkMemory in tools/release.sh), and displays how much memory each one has to spare.
 *
 * On a 64K machine, loading COMMAND.COM needs more memory than running it does: its startup code, the SHELL's
 * environment, and the last of the kernel's own startup code (with the BDSYS text) are all in memory, too (see
 * sysinit_tail in src/os/dos/systail.asm).  So as the drivers, the kernel, or COMMAND's core grow, the first sign of
 * trouble is "Unable to load COMMAND.COM" on a machine that would otherwise have had more than 2K free.
 *
 * Rather than repeat the kernel's arithmetic, we boot each diskette's BDSYS (the demos marked "final" in
 * disks/disks.json) with the binaries that were just built, on a 64K PC XT, with QUIT as COMMAND's first command, so that pc.js exits as
 * soon as COMMAND has loaded.  A line that BASIC-DOS ignores (PAD=...) uses up as much memory as the growth it stands
 * for, so the longest one that still boots is the memory to spare.
 *
 * It fails if a diskette doesn't boot without any padding, and warns if it doesn't with the smallest padding.
 *
 * Usage: node tools/misc/chk64k.js [padding...]
 *
 * The paddings are multiples of 16 bytes (up to 496); the default is 64 128 256.
 */

import fs from "fs";
import path from "path";
import { spawn, spawnSync } from "child_process";

const FAIL_SECS = 5;                    // least time to wait for the other boots, once one of them has finished
const BOOT_SECS = 60;                   // and the most time to wait for the first one (normally, it takes about 1)

process.chdir(path.join(path.dirname(new URL(import.meta.url).pathname), "../.."));

let pads = process.argv.slice(2).map(Number);
if (pads.some((n) => !(n >= 16 && n <= 496) || n % 16)) {
    console.error("Usage: chk64k.js [padding...] (multiples of 16 bytes, up to 496)");
    process.exit(1);
}
if (!pads.length) pads = [64, 128, 256];
pads = [0, ...pads.sort((a, b) => a - b)];

const temp = "tools/pc/disks/tmp-chk64k-" + process.pid;
const pcjs = ["tools/pc/pc.js", "ibm5160"];
const options = ["--floppy", "--normalize", "--nosync"];

/**
 * boot(name, config, pad)
 *
 * Builds a diskette with the given BDSYS and padding, and starts booting it.
 */
function boot(name, config, pad)
{
    let dir = path.join(temp, name + "-" + pad), image = dir + ".json";
    config = config.replace(/^(SHELL=\S+).*$/m, "$1 QUIT");
    if (pad) config = "PAD=" + "X".repeat(pad - 6) + "\n" + config;     // (6 for "PAD=", CR, and LF)
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, "BDSYS"), config);
    let result = spawnSync(process.execPath, [...pcjs, dir, "VER", "--sys=bd:2", ...options, "--save=" + image]);
    if (!fs.existsSync(image)) throw new Error("unable to build " + image + "\n" + result.stdout);
    let args = ["--diskette=" + image, "--boot=A", "--dir=none", "--ram=64K", "--speed=16"];
    if (/^CON=COM1/m.test(config)) args.push("--serial");
    //
    // pc.js needs an open stdin.  It exits with zero only if QUIT runs; a machine that can't load COMMAND just halts.
    //
    let child = spawn(process.execPath, [...pcjs, ...args, ...options], { stdio: ["pipe", "ignore", "ignore"] });
    let done = new Promise((resolve) => child.on("close", (code) => resolve(code === 0)));
    return { pad, child, done };
}

/**
 * check(name, config)
 *
 * Boots a diskette with every padding at once, and returns the largest one that works (-1 if none do).
 */
async function check(name, config)
{
    let start = Date.now(), timer, spare = -1;
    let boots = pads.map((pad) => boot(name, config, pad));
    let stop = () => boots.forEach((b) => b.child.kill());
    timer = setTimeout(stop, BOOT_SECS * 1000);
    let first = Promise.any(boots.map((b) => b.done.then((ok) => ok || Promise.reject())));
    first.then(() => {
        clearTimeout(timer);
        timer = setTimeout(stop, Math.max(FAIL_SECS * 1000, (Date.now() - start) * 3));
    }, () => {});
    for (let b of boots) {
        if (await b.done) spare = Math.max(spare, b.pad);
    }
    clearTimeout(timer);
    return spare;
}

/**
 * main()
 *
 * Displays the results, and returns the exit code.
 */
async function main()
{
    let code = 0;
    let disks = JSON.parse(fs.readFileSync("disks/disks.json", "utf8")).disks;
    let names = Object.keys(disks).filter((name) => disks[name].final && /machines\/demos\//.test(disks[name].config));
    if (!names.length) throw new Error("none found in disks/disks.json");
    let results = await Promise.all(names.map((name) => check(name, fs.readFileSync(disks[name].config, "utf8"))));
    for (let name of names) {
        let spare = results.shift();
        if (spare < 0) {
            console.error("error: " + name + " can't load COMMAND.COM on a 64K machine");
            code = 1;
        } else if (!spare) {
            console.log("warning: " + name + " has less than " + pads[1] + " bytes to spare on a 64K machine");
        } else {
            console.log(name + ": at least " + spare + " bytes to spare on a 64K machine");
        }
    }
    return code;
}

try {
    process.exitCode = await main();
} catch (err) {
    console.error("error: unable to check the 64K diskettes: " + err.message);
    process.exitCode = 1;
}
fs.rmSync(temp, { recursive: true, force: true });
