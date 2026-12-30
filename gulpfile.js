/**
 * @fileoverview Gulp file for basicdos.com
 * @author Jeff Parsons <Jeff@pcjs.org>
 * @copyright © 2020-2026 Jeff Parsons
 * @license MIT <https://basicdos.com/LICENSE.txt>
 *
 * This file is part of PCjs, a computer emulation software project at <https://www.pcjs.org>.
 */

import fs from "fs";
import path from "path";
import gulp from "gulp";
import { globSync } from "glob";
import { spawn, execSync } from "child_process";
import readline from "readline";

/**
 * run(cmd)
 *
 * Returns a gulp task function that runs the given shell command, with output sent to the console.
 *
 * @param {string} cmd
 * @returns {function(function(Error=))}
 */
function run(cmd)
{
    return function(done) {
        spawn(cmd, { shell: true, stdio: "inherit" }).on("close", (code) => {
            done(code? new Error("command failed with exit code " + code + ": " + cmd) : undefined);
        });
    };
}

/**
 * checkOutput(task, outputFile)
 *
 * Returns a gulp task function that runs the given task and then fails if the output file wasn't updated,
 * since diskimage.js reports some errors (eg, "file(s) too large") without returning a non-zero exit code.
 * A failure also names the output file on the console, since the errors of diskimage.js don't name the disk,
 * and "gulp watch" runs gulp with --silent, which hides the name of the task that failed.  That also hides any
 * exception that the task throws (eg, when stageDisk() can't find a file), so its message is displayed, too.
 *
 * @param {function(function(Error=))} task
 * @param {string} outputFile
 * @returns {function(function(Error=))}
 */
function checkOutput(task, outputFile)
{
    return function(done) {
        let msStart = Date.now() - 1000;
        let finish = function(err) {
            if (!err && !(fs.existsSync(outputFile) && fs.statSync(outputFile).mtimeMs >= msStart)) {
                err = new Error("unable to update " + outputFile);
            }
            if (err) console.error("error: unable to update " + outputFile);
            done(err);
        };
        try {
            task(finish);
        } catch (err) {
            console.error("error: " + err.message);
            finish(err);
        }
    };
}

/*
 * The disks are defined in disks/disks.json (see its comments for their properties and file specs), and their files
 * come from manifest.txt, which lists the files of each section (eg, ROOT, the BD folders, and
 * TESTS); see loadDisks().  A disk that isn't a data disk gets ROOT (the system files, and its own BDSYS and
 * AUTOEXEC.BAT, if any) before its folders, and a disk with a title is listed under that title in the diskette list of
 * every machine's FDC (see writeDiskettes()).
 *
 * A hard disk image (marked "hd") is built by pc.js (with --sys=bd:2, so it's bootable, and pc.js adds the system
 * files itself, and with --order, so its root entries are in the same order as a diskette's, rather than sorted by
 * name, and SRC's subdirectories come before its files), and every other disk by diskimage.js, which also writes a raw image of a disk marked "img" (eg,
 * BASICDOS-360K-DISK1.img, which the release page offers for download).  A file spec of the form IMAGE.json/PATH names
 * a file (or files) inside a disk image, which diskimage.js extracts first (eg, the WOLF3D files come from the
 * COMPAQ331-WOLF3D hard disk in the pcjs-harddisks repository, via the same /harddisks/ path that pcjs.org uses).
 *
 * The PC DOS 1.00 BASIC samples in BD/SAMPLES each get the date of the matching file on the PC DOS 1.00 diskette
 * (PCDOS100), at 12:00 AM (see stageDisk()).
 *
 * An archive in EXTRACT_FILES (PUBLIC.zip and the self-extracting PKZ102.EXE) is extracted into the folder itself,
 * preserving the original timestamps of its files; any other (eg, the ARCHIVE test's ARCS.ZIP) is copied like any file.
 *
 * Every disk has two sets of images (see SETS): disks/current, with FINAL binaries, which the web site uses, and
 * disks/debug, with DEBUG binaries, except for the disks marked "final" (the release diskettes and the 64K demos, which
 * need FINAL binaries), which are only in disks/current.  A disk marked "debug" (BASICDOS-1440K-DEBUG, the release
 * 1.44M diskette's files as DEBUG binaries) is the reverse: it's built only with DEBUG binaries, but since it's a
 * download too, its one image is in disks/current, with the other distribution diskettes (so it's updated only when
 * DEBUG binaries exist, either current or saved).  A disk marked "syms" also has the symbol
 * file (for DEBUG.COM) that the build makes beside each binary (eg, FIND.SYM, in src/os/util/misc/obj with FIND.COM),
 * in the binary's folder on the disk (see stageDisk()), as a hidden file, after the folder's other entries.  "gulp
 * demos" (which mk.sh and mkdos.sh run after a build)
 * updates the set of the current build mode (the mode of the last mkdos.sh or mk.sh build, which tools/pc/disks/mkmode
 * records), and "gulp build" updates both.  A diskette whose mode isn't the current one gets that mode's saved binaries
 * (see SAVED), so any change to a diskette's files (eg, its BDSYS) updates it in both sets ("gulp watch" updates
 * the disks of both sets that a changed file is on); the hard disk, whose system files pc.js adds from src itself (and
 * whose SRC has the current mode's OBJ folders), is updated only by a build of its mode.
 */
const SRC = "./src";
/*
 * The BASIC-DOS version comes from package.json's version (see tools/release.sh): its major number, its minor
 * number as two digits, and a letter for a nonzero patch number, its revision (eg, "2.1.0" is BASIC-DOS 2.01, and
 * "2.10.1" is 2.10A).
 */
const [MAJOR, MINOR, REV] = JSON.parse(fs.readFileSync("./package.json", "utf8")).version.split(".").map(Number);
const VERSION = MAJOR + "." + String(MINOR).padStart(2, "0") + (REV ? String.fromCharCode(64 + REV) : "");
/*
 * The distribution files (the root files, the files that the manifest lists in the BD folders, and every file copied
 * into BD/DEMOS, but not the files extracted from an archive, like PUBLIC.zip's; see distSpecs) are dated October 2, 1982, at a time
 * that matches the version (eg, 2:10 AM for 2.10, whatever its revision), on every disk, and so is every disk's volume
 * label (diskimage.js's --labeldate, and pc.js's --sysdate); the PC DOS 1.00 samples keep their own dates (see
 * stageDisk()).
 */
const DIST_TIME = "1982-10-02T" + String(MAJOR).padStart(2, "0") + ":" + String(MINOR).padStart(2, "0");
const DIST_DATE = new Date(DIST_TIME);         // (a date-time string without a time zone is local time)
const MKMODE = "./tools/pc/disks/mkmode";
/*
 * Each build mode's outputs are saved here while the other mode is current, in the same folders that they have in
 * src (see setMode in tools/release.sh).
 */
const SAVED = "./tools/pc/disks/objs";
/*
 * readMode() returns the build mode that MKMODE records ("" if none).  tools/release.sh's setMode changes it to
 * SWITCHING before it swaps the build outputs, so buildDisk() rereads it after building each disk, and leaves the
 * disk unchanged if the mode isn't still MODE: the disk's binaries may be from either mode.
 */
const readMode = () => fs.existsSync(MKMODE)? fs.readFileSync(MKMODE, "utf8").trim() : "";
const MODE = readMode();
const SWITCHING = MODE == "SWITCHING";
/*
 * The folder of each build mode's set of disk images.
 */
const SETS = { FINAL: "./disks/current", DEBUG: "./disks/debug" };
/*
 * diskimage.js prints its banner, options, and output file for every diskette it builds, so it runs with --quiet
 * (which still reports errors) unless gulp is run with --verbose (eg, "npx gulp watch --verbose").
 */
const VERBOSE = process.argv.includes("--verbose");
const DIQUIET = VERBOSE? "" : " --quiet";
/*
 * Every JSON disk image records the repository it belongs to (both tools use "pcjs.org" by default).
 */
const REPOSITORY = " --repository=basicdos.com";
/*
 * On every bootable disk, BDIO.SYS and BDOS.SYS are read-only hidden system files in the root, and COMMAND.COM is
 * a read-only file (not a system file, so COPY *.* copies it, as in PC DOS) in BD\BIN (which leaves the root for
 * another DOS's COMMAND.COM; see SYS /D).  COMMAND.COM and COMMAND.OVL come first in BD\BIN, and BD\BIN comes first in
 * BD, so its files (which a floppy boot reads) are written before BD\BAS's, closer to the root directory; diskimage.js
 * sets them with --attr and --order, and pc.js (for hard disks) uses the "attrs" and "folders" in tools/pc/pc.json5.
 * On every disk, the rest of BD's folders follow in the order that SYS creates them (see SYS.BAS), instead of by name.
 */
const SYSATTRS = "BDIO.SYS:RHS,BDOS.SYS:RHS,BD/BIN/COMMAND.COM:R";
/*
 * On a disk marked "syms", the symbol files are hidden (DEBUG.COM opens them by name, and DIR /A lists them), and
 * they're the last entries of every directory that has any, so that they aren't in the way of the files that are
 * read at startup; diskimage.js and pc.js both do that with --last and --attr (quoted, since each has a "*").
 */
const SYMLAST = "\"*.SYM\"";
const SYMATTRS = "\"*.SYM:AH\"";
/*
 * A disk marked "dos32" (eg, BASICDOS-1440K) also has the manifest's [ROOT+] files (BDOS32.SYS, the kernel for an
 * 80386 or later, and BDBOOT32.SYS, the boot code that FORMAT and SYS need for FAT32 volumes) in its root, after
 * BDOS.SYS, as read-only hidden system files, too.  pc.js adds them to a hard disk itself only if the hard disk is
 * a FAT32 volume (see "files32" in tools/pc/pc.json5), so a FAT16 hard disk gets them from its staging directory,
 * like any other files (see DOS32ATTRS).
 */
const DOS32ATTRS = "BDOS32.SYS:RHS,BDBOOT32.SYS:RHS";
const SYSORDER = "BD/BIN,BD/BAS,BD/DLL,BD/FNT,BD/SYS,BD/DEMOS,BD/SAMPLES,BD/BIN/COMMAND.COM,BD/BIN/COMMAND.OVL";
const manifest = {};
let section;
for (let line of fs.readFileSync("./manifest.txt", "utf8").split(/\r?\n/)) {
    line = line.replace(/#.*/, "").trim();
    let match = line.match(/^\[([\w\/]+\+?)\]$/);
    if (match) {
        manifest[section = match[1]] = [];
    } else if (line && section) {
        manifest[section].push(line);
    }
}
/*
 * Archives whose files go in the folder instead (see stageDisk): PUBLIC.zip's are demos, and PKZIP 1.02's PKZ102.EXE,
 * which is self-extracting, puts PKZIP and its documentation in TOOLS/BIN (except its README.DOC, which the MASM
 * package's, copied after it, replaces).
 */
const EXTRACT_FILES = [ SRC + "/demos/other/PUBLIC.zip", SRC + "/tools/dos/bin/PKZ102.EXE" ].map(file => path.resolve(file));

/**
 * The PC DOS 1.00 diskette, from pcjs.org's diskette library, which has the tokenized originals of the SAMPLES
 * BASIC programs (see diskFiles()).
 */
const PCDOS100 = "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json";
/**
 * diskFiles(diskFile, fileSpecs)
 *
 * Returns the paths of the specified files (eg, "*.BAS") from a disk image (eg, the PC DOS 1.00 diskette, PCDOS100),
 * whose files are extracted (with PCJS's diskimage.js) to tools/pc/disks/PCDOS100 (the image's name) the first time
 * they're needed.
 *
 * @param {string} diskFile (a pcjs.org disk path, like "/diskettes/...", which diskimage.js resolves)
 * @param {Array.<string>} fileSpecs
 * @returns {Array.<string>}
 */
function diskFiles(diskFile, fileSpecs)
{
    let diskDir = "./tools/pc/disks/" + path.basename(diskFile, ".json");
    if (!fs.existsSync(diskDir)) {
        execSync("node \"" + process.env["PCJS"] + "/tools/diskimage/diskimage.js\" " + diskFile + " --extract --dest=" + diskDir, { stdio: "ignore" });
    }
    return fileSpecs.map(fileSpec => diskDir + "/" + fileSpec);
}

/**
 * loadDisks(file)
 *
 * Returns the disks defined in the given file (disks/disks.json), with each disk's folders resolved (an object whose
 * folders, in order, are each a list of file specs or a directory), its title given the version, and its configEdit
 * list made a function.
 *
 * @param {string} file
 * @returns {Object}
 */
function loadDisks(file)
{
    let defs = JSON.parse(fs.readFileSync(file, "utf8"));
    let fail = (msg) => { throw new Error(file + ": " + msg); };
    let specFiles = function(specs) {
        let files = [];
        for (let spec of specs) {
            let match = spec.match(/^\[([\w\/]+\+?)\]$/);
            if (match) {
                files.push(...(manifest[match[1]] || fail("no manifest section " + spec)));
            } else if (spec[0] == '@') {
                files.push(...specFiles((defs.lists[spec.slice(1)] || fail("no list " + spec)).files));
            } else if (spec[0] == '-') {
                let name = spec.slice(1).replace(/[.+^${}()|[\]\\]/g, "\\$&");
                let re = new RegExp("^" + name.replace(/\*/g, ".*").replace(/\?/g, ".") + "$", "i");
                //
                // A wildcard with a file that's left out (eg, UNIQ.COM) is replaced by its other files.
                //
                files = files.flatMap(file => {
                    let list = file.indexOf('*') >= 0? globSync(file).sort() : [];
                    return list.some(name => re.test(path.basename(name)))? list : file;
                }).filter(file => !re.test(path.basename(file)));
            } else {
                files.push(spec);
            }
        }
        return files;
    };
    let resolveFolders = function(folders) {
        let result = {};
        for (let item of [].concat(folders)) {
            if (typeof item == "string") {
                item = resolveFolders((defs.folderSets[item] || fail("no folder set " + item)).folders);
            } else {
                item = Object.fromEntries(Object.entries(item).map(([folder, files]) =>
                    [folder, Array.isArray(files)? specFiles(files) : files]));
            }
            for (let folder in item) {
                if (item[folder] === null) delete result[folder]; else result[folder] = item[folder];
            }
        }
        return result;
    };
    let disks = {};
    for (let diskName in defs.disks) {
        let { comment, configEdit, folders, ...disk } = defs.disks[diskName];
        if (disk.title) disk.title = disk.title.replace("{VERSION}", VERSION);
        if (configEdit) {
            disk.configEdit = (text) => configEdit.reduce((text, edit) =>
                text.replace(new RegExp(edit.pattern, edit.flags), edit.replacement), text);
        }
        disk.folders = resolveFolders(folders || defs.defaultFolders);
        disks[diskName] = disk;
    }
    return disks;
}

const DISKS = "./disks/disks.json";
const LISTINGS = "./machines/pcx86/diskettes/listings";
const disks = loadDisks(DISKS);

/**
 * diskConfig(disk)
 *
 * Returns the text of a disk's BDSYS: its "config" file, changed by its "configEdit" function, if any.
 *
 * @param {Object} disk
 * @returns {string}
 */
function diskConfig(disk)
{
    let text = fs.readFileSync(disk.config, "utf8");
    return disk.configEdit? disk.configEdit(text) : text;
}

/**
 * binPath(mode, fileSpec)
 *
 * Returns the path of a build output (a file spec for an OBJ or BIN folder in the folders of src that setMode, in
 * tools/release.sh, saves) for the given build mode, which is the saved copy (see SAVED) if that mode isn't the current
 * one; any other spec (eg, the tools in src/tools/dos/bin) is unchanged.
 *
 * @param {string} mode
 * @param {string} fileSpec
 * @returns {string}
 */
function binPath(mode, fileSpec)
{
    let match = path.normalize(fileSpec).match(/^src\/((os|tests|msbasic)\/(.*\/)?(obj|bin)\/[^\/]+)$/i);
    return match && mode != MODE? path.join(SAVED, mode, match[1]) : fileSpec;
}

/**
 * stageDir(diskName, mode)
 *
 * Returns the staging directory for a disk of the given build mode's set (tools/pc/disks/diskName for FINAL, and
 * tools/pc/disks/diskName-DEBUG for DEBUG).
 *
 * @param {string} diskName
 * @param {string} mode
 * @returns {string}
 */
const stageDir = (diskName, mode) => "./tools/pc/disks/" + diskName + (mode == "FINAL"? "" : "-" + mode);

/**
 * stageDisk(diskName, mode)
 *
 * Copies the files for a BASIC-DOS disk (see "disks" above), with the given build mode's binaries, to a staging
 * directory (see stageDir()), and returns the root entries in the order they should appear on the disk.
 *
 * @param {string} diskName
 * @param {string} mode
 * @returns {Array.<string>}
 */
function stageDisk(diskName, mode)
{
    let disk = disks[diskName];
    let dirStage = stageDir(diskName, mode);
    fs.rmSync(dirStage, { recursive: true, force: true });
    fs.mkdirSync(dirStage, { recursive: true });
    let entries = [], syms = [];
    let distSpecs = new Set(Object.keys(manifest).filter(name => /^(ROOT|BD\/(BIN|BAS|SYS|FNT|DLL|DEMOS))\+?$/.test(name)).flatMap(name => manifest[name]).flatMap(spec =>
        spec.indexOf('*') >= 0? [spec, ...globSync(spec)] : spec));     // (a disk may list a wildcard's files; see loadDisks())
    /*
     * On a disk marked "syms", a binary's symbol file (the file with its name and the extension SYM, in the same
     * build folder, if there is one) goes in the same folder as the binary, with the same date; the root's symbol
     * files are listed after its other entries, and buildDisk() makes every folder's symbol files its last entries,
     * and hidden (see SYMLAST and SYMATTRS).
     */
    let copySym = function(file, dirTarget, dated) {
        if (!disk.syms || !/[\\\/](obj|bin)[\\\/][^\\\/]+\.(COM|EXE|SYS|DLL)$/i.test(file)) return;
        let sym = file.replace(/\.[^.]+$/, ".SYM");
        let target = path.join(dirTarget, path.basename(sym));
        if (!fs.existsSync(sym) || fs.existsSync(target)) return;
        fs.cpSync(sym, target, { preserveTimestamps: true });
        if (dated) fs.utimesSync(target, DIST_DATE, DIST_DATE);
        if (dirTarget == dirStage) syms.push(target);
    };
    let copyFiles = function(fileSpecs, dirTarget, name, dist = false) {
        for (let fileSpec of fileSpecs) {
            let newName;
            [fileSpec, newName = name] = fileSpec.split('>');
            let image = fileSpec.match(/^(.*\.json)\/(.*)$/);
            if (image) fileSpec = diskFiles(image[1], [image[2]])[0];
            let source = binPath(mode, fileSpec);
            let files = source.indexOf('*') >= 0? globSync(source).sort() : [source];
            for (let file of files) {
                /*
                 * A wildcard doesn't include folders (eg, the C compiler's lib and include folders in
                 * src/tools/dos), which a disk lists as folders of their own.
                 */
                if (fileSpec.indexOf('*') >= 0 && fs.statSync(file).isDirectory()) continue;
                let target = path.join(dirTarget, newName || path.basename(file));
                if (!name && EXTRACT_FILES.includes(path.resolve(file))) {
                    execSync("unzip -q -o \"" + file + "\" -d \"" + dirTarget + "\"");
                } else {
                    fs.cpSync(file, target, { preserveTimestamps: true });
                    if (dist || distSpecs.has(fileSpec)) fs.utimesSync(target, DIST_DATE, DIST_DATE);
                    if (!newName) copySym(file, dirTarget, dist || distSpecs.has(fileSpec));
                }
                if (dirTarget == dirStage) entries.push(target);
            }
        }
    };
    for (let file of disk.data? [] : manifest.ROOT) {
        if (file != "BDSYS") {
            //
            // pc.js adds a hard disk's system files, but not their symbol files.
            //
            if (!disk.hd) copyFiles([file], dirStage); else copySym(binPath(mode, file), dirStage, true);
            continue;
        }
        copyFiles([disk.config], dirStage, "BDSYS", true);
        if (disk.configEdit) {
            let config = path.join(dirStage, "BDSYS");
            fs.writeFileSync(config, diskConfig(disk));
            fs.utimesSync(config, DIST_DATE, DIST_DATE);
        }
        let launchesAutoexec = fs.readFileSync(disk.config, "utf8").split(/\r?\n/).some(line =>
            /^SHELL=/i.test(line) && /\bAUTOEXEC(?:\.BAT)?\b/i.test(line));
        if (disk.autoexec && launchesAutoexec) copyFiles([disk.autoexec], dirStage, "AUTOEXEC.BAT", true);
    }
    if (disk.dos32 && !disk.data) copyFiles(manifest["ROOT+"], dirStage, undefined, true);
    for (let folder in disk.folders) {
        let files = disk.folders[folder];
        if (!files.length) continue;
        let dirTarget = path.join(dirStage, folder);
        if (typeof files == "string") {
            /*
             * Copy the directory (including its OBJ directories, so that MK rebuilds only what changes), except
             * for hidden files, README.md files (which describe each folder in the repository), and the MS-DOS
             * build's mkdos.bat files (which chain from one subdirectory to the next); the mk.bat at the top builds
             * everything.
             */
            fs.cpSync(files, dirTarget, { recursive: true, filter: (src) => {
                let name = path.basename(src).toUpperCase();
                return name[0] != '.' && name != "README.MD" && name != "MKDOS.BAT";
            }, preserveTimestamps: true });
            /*
             * On a diskette (eg, the Long Filenames Demo's My Documents), everything copied gets the distribution
             * date, like the distribution files, since a checkout's timestamps vary.
             */
            if (!disk.hd) {
                let setDates = function(dir) {
                    for (let entry of fs.readdirSync(dir, { withFileTypes: true })) {
                        let target = path.join(dir, entry.name);
                        if (entry.isDirectory()) setDates(target);
                        fs.utimesSync(target, DIST_DATE, DIST_DATE);
                    }
                };
                setDates(dirTarget);
                fs.utimesSync(dirTarget, DIST_DATE, DIST_DATE);
            }
        } else {
            fs.mkdirSync(dirTarget, { recursive: true });   // a folder may have no entry for its parent (eg, TOOLS/DEMOS)
            copyFiles(files, dirTarget, undefined, folder == "BD/DEMOS");
            if (folder == "BD/SAMPLES") {
                /*
                 * The samples are text copies of the tokenized originals on the PC DOS 1.00 diskette, so give each
                 * one its original's date.  PC DOS 1.00 files have no time (it's zero, which DIR leaves blank), so
                 * use 12:00:02 AM, the first nonzero time (a directory entry's seconds are in units of 2), which
                 * DIR displays as 12:00a.
                 */
                for (let file of fs.readdirSync(dirTarget)) {
                    if (path.extname(file).toUpperCase() != ".BAS") continue;
                    let original = diskFiles(PCDOS100, [ file ])[0];
                    if (!fs.existsSync(original)) continue;
                    let date = fs.statSync(original).mtime;
                    date = new Date(date.getFullYear(), date.getMonth(), date.getDate(), 0, 0, 2);
                    fs.utimesSync(path.join(dirTarget, file), date, date);
                }
            }
        }
        /*
         * A folder that the disk lists in "dates" (eg, the COMPAQ Demo diskette's BD/DEMOS/COMPAQ, whose files are
         * from the COMPAQ MS-DOS 1.10 diskette) gets that date, as do its files, since a checkout's timestamps vary.
         */
        if (disk.dates && disk.dates[folder]) {
            let date = new Date(disk.dates[folder]);
            for (let entry of fs.readdirSync(dirTarget, { withFileTypes: true })) {
                if (entry.isFile()) fs.utimesSync(path.join(dirTarget, entry.name), date, date);
            }
            fs.utimesSync(dirTarget, date, date);
        }
        //
        // A subfolder is part of its folder's entry, which a disk may not list on its own (eg, a demo diskette's TESTS).
        //
        let dirTop = path.join(dirStage, folder.split('/')[0]);
        if (!entries.includes(dirTop)) entries.push(dirTop);
    }
    /*
     * The distribution folders get the distribution date, too, once nothing else will be copied into them.
     */
    for (let folder of ["BD/BIN", "BD/BAS", "BD/SYS", "BD/FNT", "BD/DLL", "BD/DEMOS", "BD/SAMPLES", "BD"]) {
        let dirTarget = path.join(dirStage, folder);
        if (fs.existsSync(dirTarget)) fs.utimesSync(dirTarget, DIST_DATE, DIST_DATE);
    }
    return entries.concat(syms);
}

/**
 * buildDisk(diskName, mode, diskImage)
 *
 * Returns a gulp task function that stages the files for a BASIC-DOS disk with the given build mode's binaries and
 * then builds the disk image: a hard disk with pc.js, or a diskette (360K, unless it sets "kb") with diskimage.js
 * (which requires PCJS).  The image is JSON or raw, depending on its extension (.json or .img).
 *
 * @param {string} diskName
 * @param {string} mode
 * @param {string} diskImage
 * @returns {function(function(Error=))}
 */
function buildDisk(diskName, mode, diskImage)
{
    return function(done) {
        let entries = stageDisk(diskName, mode);
        let dirStage = stageDir(diskName, mode);
        let label = disks[diskName].label || diskName.replace(/^BASICDOS-(360K-)?/, "BD-");
        /*
         * The disk is built as diskNew, which replaces diskImage only if the build mode didn't change while its
         * binaries were read (see readMode()); it's in a folder of its own (dirNew), so that it has the same name as
         * diskImage (which the image records).
         */
        let dirNew = dirStage + "-new";
        let diskNew = path.join(dirNew, path.basename(diskImage));
        fs.rmSync(dirNew, { recursive: true, force: true });
        fs.mkdirSync(dirNew, { recursive: true });
        fs.mkdirSync(path.dirname(diskImage), { recursive: true });
        let cmd;
        if (disks[diskName].hd) {
            //
            // pc.js adds the system files (and BDSYS) itself, so it dates them (see DIST_TIME).
            //
            // The drive type is AT:2 (615:4:17), because a custom geometry (even that one) would make the MBR install a
            // drive table that hides the PC XT's own, including its entry for the demos' second hard disk.
            //
            // A copied directory (eg, SRC) lists its subdirectories first, so that its files (HELP.TXT and MK.BAT)
            // are the last entries.
            //
            let order = entries.map(entry => path.basename(entry));
            let attrs = [];
            if (disks[diskName].dos32) attrs.push(DOS32ATTRS);
            if (disks[diskName].syms) attrs.push(SYMATTRS);
            for (let folder in disks[diskName].folders) {
                if (typeof disks[diskName].folders[folder] != "string") continue;
                for (let entry of fs.readdirSync(path.join(dirStage, folder), { withFileTypes: true })) {
                    if (entry.isDirectory()) order.push(folder + "/" + entry.name);
                }
            }
            cmd = "node ./tools/pc/pc.js ibm5160 " + dirStage + " --sys=bd:2 --sysdate=" + DIST_TIME + " --drivetype=AT:2 --fat=16:2048 --normalize --bare --label=" + label +
                  " --order=" + order.join(",") + "," + SYSORDER + (disks[diskName].syms? " --last=" + SYMLAST : "") + (attrs.length? " --attr=" + attrs.join(",") : "") + REPOSITORY + " --save=" + diskNew;
        } else {
            let attrs = [];
            if (!disks[diskName].data) attrs.push(SYSATTRS + (disks[diskName].dos32? "," + DOS32ATTRS : ""));
            if (disks[diskName].syms) attrs.push(SYMATTRS);
            cmd = "node \"" + process.env["PCJS"] + "/tools/diskimage/diskimage.js\" --files \"" + entries.join(",") + "\"" +
                  (disks[diskName].data? "" : " --boot " + binPath(mode, SRC + "/os/boot/obj/BOOT1.COM")) +
                  (attrs.length? " --attr=" + attrs.join(",") : "") + (disks[diskName].syms? " --last=" + SYMLAST : "") +
                  " --order=" + SYSORDER + " --output " + diskNew +
                  " --label=" + label + " --labeldate=" + DIST_TIME + " --normalize --writable --target=" + (disks[diskName].kb || 360) + " --overwrite" +
                  (disks[diskName].lfn? " --lfn" : "") + REPOSITORY + DIQUIET;
        }
        /*
         * The staging directory is needed only to build the disk, so it's removed once the build succeeds (if the
         * build fails, it's left for inspection).
         */
        run(cmd)(function(err) {
            if (!err && readMode() != MODE) {
                fs.rmSync(dirNew, { recursive: true, force: true });
                err = new Error("build mode changed while building " + diskName + ", so it wasn't updated");
            }
            if (err) {
                done(err);
                return;
            }
            fs.renameSync(diskNew, diskImage);
            fs.rmSync(dirNew, { recursive: true, force: true });
            fs.rmSync(dirStage, { recursive: true, force: true });
            let raw = /\.img$/.test(diskImage);
            if ((mode == "FINAL" || disks[diskName].debug) && !raw) writeListing(diskName, diskImage);
            if (!disks[diskName].img || raw) {
                done();
                return;
            }
            run("node \"" + process.env["PCJS"] + "/tools/diskimage/diskimage.js\" --disk=" + diskImage +
                " --output=" + diskImage.replace(/\.json$/, ".img") + " --writable --overwrite" + DIQUIET)(done);
        });
    };
}

/**

/**
 * writeListing(diskName, diskImage)
 *
 * Writes a disk's directory listing to LISTINGS/diskName.json, as { "listing": text }, if it changed; since Jekyll's
 * data_dir is "machines", a page can display it (eg, the release page, with
 * {{ site.data.pcx86.diskettes.listings["BASICDOS-360K-DISK1"].listing }}, and the demo pages, with
 * _includes/listings.html).  Only the disks in disks/current (the ones the web site uses) are listed.
 *
 * @param {string} diskName
 * @param {string} diskImage
 */
function writeListing(diskName, diskImage)
{
    let listing = execSync("node \"" + process.env["PCJS"] + "/tools/diskimage/diskimage.js\" --disk=" + diskImage +
                           " --list --quiet", { encoding: "utf8" }).replace(/^\n+/, "").trimEnd() + "\n";
    let file = path.join(LISTINGS, diskName + ".json");
    let text = JSON.stringify({ listing }, null, 2) + "\n";
    if (fs.existsSync(file) && fs.readFileSync(file, "utf8") == text) return;
    fs.mkdirSync(LISTINGS, { recursive: true });
    fs.writeFileSync(file, text);
}

/**
 * writeDiskettes(done)
 *
 * Writes the BASIC-DOS diskette list, machines/pcx86/diskettes/basic-dos.json, which maps the path of each titled
 * diskette (see "disks" above) to its title; it's the first menu that machines/pcx86/diskettes.json lists, and since
 * Jekyll's data_dir is "machines", _includes/machine.html also lists its diskettes in every FDC's list (so auto-mounting
 * one by title needs no lists to load; pages that auto-mount a diskette from pcjs.org's library give its path too).  The list's properties
 * that start with "@", which disk lists ignore, are:
 *
 *      "@debug": maps the path of every disk in disks/debug (ie, every disk not marked "final" or "debug") to its title
 *      (or its name, if it has none), which a page on a developer server uses when its URL has "?debug=true" (see
 *      _includes/scripts.html), as does tools/tests/demos.js
 *
 *      "@configs": maps each disk's name to its BDSYS, for the pages whose machines boot a disk whose BDSYS
 *      is in another folder (eg, {{ site.data.pcx86.diskettes.basic-dos["@configs"].BASICDOS-20MB }}), since
 *      include_relative can't reach another folder
 *
 * @param {function(Error=)} done
 */
function writeDiskettes(done)
{
    let diskettes = {}, debugDisks = {}, configs = {};
    for (let diskName in disks) {
        let disk = disks[diskName];
        if (disk.title) diskettes["/disks/current/" + diskName + ".json"] = disk.title;
        if (!disk.final && !disk.debug) debugDisks[SETS.DEBUG.replace(/^\./, "") + "/" + diskName + ".json"] = disk.title || diskName;
        if (disk.config) configs[diskName] = diskConfig(disk);
    }
    let writeData = function(file, data) {
        let text = JSON.stringify(data, null, 2) + "\n";
        if (!fs.existsSync(file) || fs.readFileSync(file, "utf8") != text) fs.writeFileSync(file, text);
    };
    Object.assign(diskettes, {"@debug": debugDisks, "@configs": configs});
    writeData("./machines/pcx86/diskettes/basic-dos.json", diskettes);
    done();
}
gulp.task("diskettes", writeDiskettes);

/**
 * diskSources(diskName, mode)
 *
 * Returns the files that a BASIC-DOS disk of the given build mode's set is built from, as stageDisk() and buildDisk()
 * use them: paths that may contain wildcards, where a folder that's copied whole (eg, the hard disk's SRC) ends with
 * "/**", and build outputs are the mode's (see binPath()).  Files that come from inside another disk image aren't
 * included.
 *
 * @param {string} diskName
 * @param {string} mode
 * @returns {Array.<string>}
 */
function diskSources(diskName, mode)
{
    let disk = disks[diskName];
    let sources = [disk.config, disk.autoexec];
    if (!disk.data && !disk.hd) {
        sources.push(...manifest.ROOT.filter(file => file != "BDSYS"), SRC + "/os/boot/obj/BOOT1.COM");
    }
    if (disk.dos32 && !disk.data) sources.push(...manifest["ROOT+"]);
    for (let folder in disk.folders) {
        let files = disk.folders[folder];
        if (typeof files == "string") sources.push(files + "/**"); else sources.push(...files);
    }
    sources = sources.filter(file => file && !/\.json\//.test(file)).map(file => file.split('>')[0]);
    //
    // A disk with symbol files (see copySym() in stageDisk()) is also built from those of its binaries.
    //
    if (disk.syms) {
        sources.push(...sources.filter(file => /\/(obj|bin)\/[^\/]+\.(COM|EXE|SYS|DLL)$/i.test(file)).map(file => file.replace(/\.[^.]+$/, ".SYM")));
    }
    return sources.map(file => binPath(mode, file));
}

/**
 * isAffected(diskName, mode, files)
 *
 * Returns true if any of the given files (resolved paths) is one that the disk of the given build mode's set is built
 * from; a wildcard matches by name, so a file that's been deleted, or added since the last build, still counts.
 *
 * @param {string} diskName
 * @param {string} mode
 * @param {Array.<string>} files
 * @returns {boolean}
 */
function isAffected(diskName, mode, files)
{
    return diskSources(diskName, mode).some(source => {
        let re = new RegExp("^" + path.resolve(source).replace(/[.+^${}()|[\]\\]/g, "\\$&").replace(/\*\*/g, "\0").replace(/\*/g, "[^/]*").replace(/\?/g, "[^/]").replace(/\0/g, ".*") + "$", "i");
        return files.some(file => re.test(file));
    });
}

/*
 * The "watch" task (below) runs "demos" with the files that changed in BD_CHANGED (one path per line, or "*" if there
 * were too many to list), so that only the disks (of either set) built from those files are rebuilt; a change to one
 * of WATCHALL (the files that define what's on every disk) rebuilds them all.
 */
const WATCHALL = [ "./manifest.txt", DISKS, "./gulpfile.js", "./package.json" ];
let changed = process.env["BD_CHANGED"]? process.env["BD_CHANGED"].split("\n").map(file => path.resolve(file)) : null;
let changedAll = changed && (process.env["BD_CHANGED"] == "*" || WATCHALL.some(file => changed.includes(path.resolve(file))));

/*
 * demoTasks updates the current mode's set (or with BD_CHANGED, the disks of both sets that the changes affect), and
 * buildTasks updates both sets.  A set whose mode isn't the current one is built only if that mode's binaries were
 * saved, and it doesn't get the hard disk (see above).
 */
let demoTasks = ["diskettes"], buildTasks = ["diskettes"];
for (let mode in SETS) {
    if (SWITCHING) break;               // the binaries may be from either mode (see readMode())
    if (mode != MODE && !fs.existsSync(path.join(SAVED, mode))) continue;
    for (let diskName in disks) {
        let disk = disks[diskName];
        if (mode != "FINAL" && disk.final || mode != "DEBUG" && disk.debug) continue;
        if (mode != MODE && disk.hd) continue;
        //
        // A "debug" disk has DEBUG binaries, but its image is in the FINAL set (disks/current).
        //
        let set = SETS[disk.debug? "FINAL" : mode];
        let buildTask = set.replace(/^.*\//, "") + "/" + diskName;
        let diskImage = set + "/" + diskName + ".json";
        gulp.task(buildTask, checkOutput(buildDisk(diskName, mode, diskImage), diskImage));
        buildTasks.push(buildTask);
        if (changed? changedAll || isAffected(diskName, mode, changed) : mode == MODE || disk.debug) demoTasks.push(buildTask);
    }
}

/*
 * "gulp 86box" builds raw images of the 1.44M diskette and the hard disk, with the current mode's binaries, for
 * "boot.sh 86box" (which runs it every time, so the machine always has the latest files).
 */
if (!SWITCHING) {
    gulp.task("86box", gulp.series(["BASICDOS-1440K", "BASICDOS-20MB"].map(diskName => {
        let diskImage = "./tools/pc/disks/86box/" + diskName + ".img";
        return checkOutput(buildDisk(diskName, MODE, diskImage), diskImage);
    })));
}

if (process.env["BD_CHANGED"]) {
    console.log(demoTasks.length > 1? "updating " + demoTasks.slice(1).join(", ") : "no disks to update");
}

/*
 * "gulp build" (or simply "gulp") rebuilds every disk on demand, and "gulp watch" rebuilds the disks that a file is
 * on whenever the file changes (eg, a BAS file in BD/DEMOS, a BDSYS, or the binaries of a new build), 2 seconds
 * after the last change.  Each update is a separate "gulp demos", so that it uses the current manifest, build mode,
 * and version, and if files change during an update, another one follows it.  An update waits while the build mode is
 * SWITCHING, and if the mode changes during an update (whose disks then may not have been updated), every disk of both
 * sets is updated next.  While updates are pending or running, WATCHBUSY exists, so that setMode (in tools/release.sh)
 * can wait for them to finish before it swaps the build outputs (eg, between the builds of "mk.sh all").
 *
 * WATCHED covers more than the disks use, since the manifest can list any file in those folders; the test
 * configurations (src/configs, which tools/tests/prep.sh fills) aren't on any disk, so they're ignored,
 * as are hidden files.  A pc.js build writes its outputs back to src only when it exits, so an update never
 * sees a build that's still running.
 *
 * Each update's output passes through the watcher a line at a time, so that on a terminal, lines that begin with
 * "error" (eg, diskimage.js's "error: too much data for disk image") are red, to stand out.
 *
 * While it runs, the watcher's process ID is in WATCHPID, which tells mk.sh and mkdos.sh that they don't need to run
 * "gulp demos" themselves (see watching() in tools/release.sh).
 */
const WATCHED = WATCHALL.concat([ SRC + "/**", "./machines/demos/**", "./disks/release/**" ]);
const WATCHPID = "./tools/pc/disks/watch.pid";
const WATCHBUSY = "./tools/pc/disks/watch.busy";

gulp.task("watch", function() {
    if (!process.env["PCJS"] && fs.existsSync("../pcjs/tools/diskimage/diskimage.js")) {
        process.env["PCJS"] = path.resolve("../pcjs");
    }
    if (!process.env["PCJS"]) throw new Error("PCJS must be set to the pcjs repository");
    /*
     * Two watchers would update the same disks at the same time, so there can be only one.
     */
    try {
        process.kill(+fs.readFileSync(WATCHPID, "utf8"), 0);
        throw new Error("gulp watch is already running");
    } catch (err) {
        if (err.message.startsWith("gulp watch")) throw err;
    }
    fs.mkdirSync(path.dirname(WATCHPID), { recursive: true });
    fs.writeFileSync(WATCHPID, process.pid + "\n");
    let setBusy = (busy) => busy? fs.writeFileSync(WATCHBUSY, "") : fs.rmSync(WATCHBUSY, { force: true });
    process.on("exit", () => { fs.rmSync(WATCHPID, { force: true }); setBusy(false); });
    for (let signal of ["SIGINT", "SIGTERM", "SIGHUP"]) process.on(signal, () => process.exit());
    let files = new Set(), timer = null, running = false;
    let print = (line, out = process.stdout) => out.write((out.isTTY && /^error\b/i.test(line)? "\x1b[31m" + line + "\x1b[0m" : line) + "\n");
    let relay = (input, out) => readline.createInterface({ input }).on("line", (line) => print(line, out));
    let schedule = () => { clearTimeout(timer); timer = setTimeout(update, 2000); };
    let update = function() {
        if (running) return;            // (the update in progress schedules the next one)
        if (!files.size) return setBusy(false);
        let mode = readMode();
        if (mode == "SWITCHING") return schedule();
        let list = [...files];
        files.clear();
        running = true;
        let env = Object.assign({}, process.env, { BD_CHANGED: list.length > 2000 || list.includes("*")? "*" : list.join("\n") });
        let child = spawn("npx gulp demos --silent" + (VERBOSE? " --verbose" : ""), { shell: true, stdio: ["inherit", "pipe", "pipe"], env });
        relay(child.stdout, process.stdout);
        relay(child.stderr, process.stderr);
        child.on("close", (code) => {
            running = false;
            if (readMode() != mode) {
                files.add("*");
            } else if (code) {
                //
                // The disks may be from either set, and "gulp demos" updates only the current mode's.
                //
                print("error: unable to update the disks (run \"npx gulp build\" for details)");
            }
            if (files.size) schedule(); else setBusy(false);
        });
    };
    let watcher = gulp.watch(WATCHED, {
        ignored: (file) => /(^|\/)\.[^\/.]/.test(file) || /(^|\/)src\/configs\//.test(file)
    });
    watcher.on("all", (event, file) => { files.add(file); setBusy(true); schedule(); });
    return watcher;
});

/**
 * runAll(tasks)
 *
 * Returns a gulp task function that runs every one of the named tasks in turn, and then fails if any of them did, so
 * that a disk that can't be updated (eg, one whose files no longer fit, which checkOutput() reports) doesn't leave the
 * disks after it out of date as well.
 *
 * @param {Array.<string>} tasks
 * @returns {function(function(Error=))}
 */
function runAll(tasks)
{
    let failed = [];
    let steps = tasks.map(name => {
        let step = function(done) {
            gulp.task(name)(function(err) {
                if (err) failed.push(name);
                done();
            });
        };
        step.displayName = name;
        return step;
    });
    steps.push(function checkDisks(done) {
        done(failed.length? new Error("unable to update " + failed.join(", ")) : undefined);
    });
    return gulp.series(steps);
}
gulp.task("demos", runAll(demoTasks));
gulp.task("build", runAll(buildTasks));
gulp.task("default", gulp.series("build"));
