/**
 * @fileoverview Lists and serves this computer's CD-ROM images for gateway.js, to its own web pages
 * @copyright © 2026 Jeff Parsons
 * @license MIT <https://www.pcjs.org/LICENSE.txt>
 *
 * The images are in the folders named by machines/pcx86/private-discs.json, which isn't part of the repository.  It's a
 * disc list (see DiskMenu in machines/pcx86/modules/v2/diskmenu.js) with an "@folder" for each of its menus:
 *
 *      {
 *        "@menus": {
 *          "Software": {
 *            "@menu": "http://localhost:5151/private/?Software/discs.json",
 *            "@prefix": "http://localhost:5151/private/?Software/",
 *            "@folder": "/Users/me/Software/Discs"
 *          }
 *        }
 *      }
 *
 * Every CD-ROM drive on the developer server's pages lists those menus inside a "Private" menu, from another list that
 * isn't part of the repository, machines/pcx86/private-menu.json, if it exists (see hdc_discs in _includes/machine.html):
 *
 *      {
 *        "@menus": {
 *          "Private": {
 *            "@menu": "/machines/pcx86/private-discs.json",
 *            "@prefix": "http://localhost:5151/private/?"
 *          }
 *        }
 *      }
 *
 * The menus in each folder's own list are its folders, or at least the ones with an image in them somewhere.  We serve:
 *
 *      /private/?Software/discs.json                   the menus and discs in a folder
 *      /private/?Software/Games/GAMES-CD001.iso        a disc (which must be read with Range requests)
 *
 * The "?" is there because WebLib encodes any URL without one, and the names in these URLs are already encoded.
 *
 * Each of those folders is scanned again whenever a page opens its menu, so changes to it appear when a page is
 * reloaded.  A scan can take minutes if OneDrive (for example) has yet to list the folder's contents, so scans don't
 * block anything else that the gateway does, including requests for the other folders.
 */

import fs from "fs";
import path from "path";
import { pipeline } from "stream";
import { fileURLToPath } from "url";

const CONFIG = path.join(path.dirname(fileURLToPath(import.meta.url)), "../../machines/pcx86/private-discs.json");
const LIST = "discs.json";
const MAX_SIZE = 2 ** 32;       // the HDC's byte offsets are 32 bits, so it can't read all of a larger image

export const DISCS_PATH = "/private/?";

/**
 * @typedef {Object} Folder
 * @property {Map.<string,Folder>} menus (by name)
 * @property {Map.<string,Object>} discs (by file name, each with 'file' and 'size' properties)
 */

const folders = new Map();      // the last scan (a Folder or null) of each folder in private-discs.json, by menu name
const scans = new Map();        // the scans in progress, by menu name (see scanFolder())
const reads = new Map();        // the last read of each image, by file (see sendDisc())

/**
 * readFolder(dir)
 *
 * A BIN file next to an ISO file with the same name is the same disc (with any audio tracks, which the HDC doesn't
 * play), so only the ISO file is listed.
 *
 * Folders are read one at a time, so that a scan never occupies more than one of Node's file-reading threads.
 *
 * @param {string} dir
 * @returns {Promise.<Folder|null>} (null if there are no images in the folder, or it can't be read)
 */
async function readFolder(dir)
{
    let entries, menus = new Map(), discs = new Map();
    try {
        entries = await fs.promises.readdir(dir, {withFileTypes: true});
    } catch (err) {
        return null;
    }
    entries.sort((a, b) => a.name.localeCompare(b.name, undefined, {numeric: true}));
    let isos = new Set(entries.map((entry) => entry.name.toLowerCase()).filter((name) => name.endsWith(".iso")));
    for (let entry of entries) {
        let name = entry.name, file = path.join(dir, name);
        if (name[0] == ".") continue;
        if (entry.isDirectory()) {
            let folder = await readFolder(file);
            if (folder) menus.set(name, folder);
        } else if (entry.isFile() && /\.(iso|bin)$/i.test(name)) {
            if (/\.bin$/i.test(name) && isos.has(name.slice(0, -4).toLowerCase() + ".iso")) continue;
            let st = await fs.promises.stat(file).catch(() => null), size = st? st.size : 0;
            if (size && size <= MAX_SIZE) discs.set(name, {file, size});
        }
    }
    return menus.size || discs.size? {menus, discs} : null;
}

/**
 * scanFolder(name)
 *
 * Scans one of the folders in private-discs.json, or waits for the scan that's already in progress.
 *
 * @param {string} name (of its menu)
 * @returns {Promise.<Folder|null>} (null if there's no such folder, or no images in it)
 */
function scanFolder(name)
{
    let scan = scans.get(name);
    if (!scan) {
        scan = (async function() {
            let folder = null;
            try {
                let menu = JSON.parse(await fs.promises.readFile(CONFIG, "utf8"))["@menus"][name];
                let dir = menu && menu["@folder"];
                if (dir) {
                    folder = await readFolder(dir);
                    if (!folder) process.stderr.write("gateway.js: no discs in " + dir + "\n");
                }
            } catch (err) {
                if (err.code != "ENOENT") process.stderr.write("gateway.js: " + CONFIG + ": " + err.message + "\n");
            }
            folders.set(name, folder);
            scans.delete(name);
            return folder;
        })();
        scans.set(name, scan);
    }
    return scan;
}

/**
 * sendList(res, folder, url)
 *
 * @param {http.ServerResponse} res
 * @param {Folder} folder
 * @param {string} url (of the folder, ending with "/")
 */
function sendList(res, folder, url)
{
    let list = {"@menus": {}};
    for (let name of folder.menus.keys()) {
        let prefix = url + encodeURIComponent(name) + "/";
        list["@menus"][name] = {"@menu": prefix + LIST, "@prefix": prefix};
    }
    for (let name of folder.discs.keys()) list[url + encodeURIComponent(name)] = name.slice(0, -4);
    res.writeHead(200, {"Content-Type": "application/json", "Cache-Control": "no-store"});
    res.end(JSON.stringify(list));
}

/**
 * sendDisc(res, disc, range)
 *
 * Reading an image that's only in the cloud (eg, in a OneDrive folder) waits for it to be downloaded, which can take
 * minutes, and the page repeats a request that takes too long; so an image's reads are done one at a time, to keep them
 * from occupying all of the threads that Node reads files with.
 *
 * @param {http.ServerResponse} res
 * @param {Object} disc
 * @param {string|undefined} range (the request's Range header)
 */
function sendDisc(res, disc, range)
{
    let {file, size} = disc;
    let match = (range || "").match(/^bytes=(\d+)-(\d*)$/);
    let start = match? +match[1] : size, end = Math.min(match && match[2]? +match[2] : size - 1, size - 1);
    if (start > end) {
        res.writeHead(416, {"Content-Range": "bytes */" + size});
        res.end();
        return;
    }
    let read = (reads.get(file) || Promise.resolve()).then(async function() {
        let st = await fs.promises.stat(file).catch(() => null), name = path.basename(file);
        if (res.destroyed) return;
        let cloud = st && !st.blocks;
        if (cloud) process.stdout.write("Downloading " + name + " (" + Math.ceil(size / 1048576) + "Mb)...\n");
        let stream = fs.createReadStream(file, {start, end});
        stream.once("data", function() {
            if (cloud) process.stdout.write("Reading " + name + "\n");
        });
        stream.once("ready", function() {
            res.writeHead(206, {
                "Content-Type": "application/octet-stream",
                "Content-Length": end - start + 1,
                "Content-Range": "bytes " + start + "-" + end + "/" + size
            });
        });
        await new Promise(function(resolve) {
            pipeline(stream, res, function(err) {
                if (err && err.code != "ERR_STREAM_PREMATURE_CLOSE") {
                    process.stderr.write("gateway.js: " + err.message + "\n");
                }
                resolve();
            });
        });
    });
    reads.set(file, read);
    read.then(function() {
        if (reads.get(file) == read) reads.delete(file);
    });
}

/**
 * serveDiscs(req, res)
 *
 * @param {http.IncomingMessage} req (whose URL starts with DISCS_PATH, from a page on this computer; see listen())
 * @param {http.ServerResponse} res
 */
export async function serveDiscs(req, res)
{
    let names, folder = null, name;
    try {
        names = req.url.slice(DISCS_PATH.length).split("/").map(decodeURIComponent);
        name = names.pop();
        let first = names.shift();
        if (first) {
            let rescan = !names.length && name == LIST || !folders.has(first);
            folder = rescan? await scanFolder(first) : folders.get(first);
            for (let menu of names) folder = folder && folder.menus.get(menu);
        }
    } catch (err) {
        folder = null;
    }
    let disc = folder && folder.discs.get(name);
    if (disc) {
        sendDisc(res, disc, req.headers["range"]);
    } else if (folder && name == LIST) {
        sendList(res, folder, "http://" + req.headers["host"] + req.url.slice(0, -LIST.length));
    } else {
        res.writeHead(404, {"Content-Type": "text/plain"});
        res.end("Not found\n");
    }
}
