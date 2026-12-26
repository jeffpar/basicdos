#!/usr/bin/env node
/**
 * @fileoverview Connects BASIC-DOS's TCP driver (TCP.SYS) on a serial port to a "fake" network
 * @copyright © 2026 Jeff Parsons
 * @license MIT <https://www.pcjs.org/LICENSE.txt>
 *
 * The gateway reads the serial port's SLIP frames on stdin and writes its own on stdout, so it can be
 * connected to a pc.js machine's COM2:
 *
 *      pc.js ... --com2="node tools/net/gateway.js"
 *
 * or to a modem's phone book (see pc.js --modem), or with --ethernet, to an NE2000, whose Ethernet frames are
 * SLIP-encoded on the pipe:
 *
 *      pc.js ... --ne2000="node tools/net/gateway.js --ethernet"
 *
 * With --ws, it connects to the machines on web pages instead, through WebSockets (see websocket.js), for any page
 * whose machine has a network (see _includes/modem.html) and whose address names the gateway:
 *
 *      node tools/net/gateway.js --ws=5151 --share=WORK=tools/pc/disks/tmp-share
 *      http://localhost:4040/machines/demos/bd/net/at/#gateway=ws://localhost:5151
 *
 * Each machine has a gateway of its own, but they all have the same shares and pipes.
 *
 * Its web server's pages are files in a directory (by default, the site that Jekyll builds in _site);
 * a path that names a directory gets its index.html.  Every other host's pages are the Wayback Machine's
 * captures (from the era that a request's Accept-Datetime header asks for, or else --era), unless --noweb
 * is given.  Its FTP server's files are a web site's (see assets/js/net-ftp.js), unless --noftp is given.
 * Its SMB server (see assets/js/net-smb.js) shares the directories that --share names, for reading and writing,
 * and the disk images (whose changes last only while the gateway runs), with anyone (eg, NET USE E:
 * \\BASICDOS.COM\WORK).  Its pipe server (port 5150; see PipeHub) passes messages between the connections that
 * open the same pipe (eg, BROGUE /M:BASICDOS.COM in several sessions).  The network itself is in
 * assets/js/net-gateway.js.
 *
 * With --ws, it also serves this computer's CD-ROM images, if there's a private-discs.json, to the CD-ROM drives on
 * the local web site's pages (see discs.js).
 *
 * Options:
 *
 *      --root=dir      directory of the web server's pages (default _site)
 *      --hosts=a,b     host names whose pages are in the directory (default basicdos.com,www.basicdos.com)
 *      --era=time      the default time of other hosts' captures, as a Wayback timestamp (default 1998)
 *      --noweb         no other hosts (their names aren't found)
 *      --ftpsite=url   the URL of the FTP server's root directory (default https://bitsavers.org/)
 *      --ftphost=name  the FTP server's name (default ftp.bitsavers.org)
 *      --noftp         no FTP server
 *      --share=n=dir   share directory dir as n (eg, WORK=tools/pc/disks/tmp-share; separate several with commas,
 *                      and a share without "n=" is named after its directory), or if dir is a PCjs disk image
 *                      (a .json file), share its files (changes are kept in memory, not in the image)
 *      --listen=h:p    connect whoever connects to the host's port h (on its loopback address, or if the option is
 *                      "address:h:p", that address, eg, 0.0.0.0 for any) to the PC's port p (eg, 4450:445 for a
 *                      server on BASIC-DOS, SERVER.COM; separate several with commas)
 *      --log=file      append a log of connections, requests, and errors to file
 *      --ethernet      the frames are Ethernet frames (from an NE2000) instead of IP packets
 *      --ws=port       listen at the host's port (on its loopback address only) for web pages' WebSockets, instead
 *                      of using stdin and stdout (each page says whether its frames are Ethernet frames)
 *      --origin=a,b    with --ws, the origins of web sites whose pages can connect (eg, https://basicdos.com),
 *                      besides this computer's own (eg, http://localhost:4040); they can use every share
 */

import fs from "fs";
import net from "net";
import path from "path";
import { fileURLToPath } from "url";
import { NetGateway, PC_IP, PipeHub, SERVER_IP, contentType, getWayback } from "../../assets/js/net-gateway.js";
import { getRemote } from "../../assets/js/net-ftp.js";
import { DiskShare, dosName } from "../../assets/js/net-smb.js";
import { DISCS_PATH, serveDiscs } from "./discs.js";
import { listen } from "./websocket.js";

const here = path.dirname(fileURLToPath(import.meta.url));
const args = {};
for (let arg of process.argv.slice(2)) {
    let match = arg.match(/^--([a-z]+)(?:=(.*))?$/);
    if (!match) {
        process.stderr.write("gateway.js: unrecognized argument: " + arg + "\n");
        process.exit(1);
    }
    args[match[1]] = match[2] ?? true;
}

if (args.ws && (!/^\d+$/.test(args.ws) || args.listen || args.ethernet)) {
    process.stderr.write("gateway.js: --ws needs a port, and can't be used with --listen or --ethernet\n");
    process.exit(1);
}

const root = path.resolve(typeof args.root == "string"? args.root : path.join(here, "../../_site"));

/**
 * getPage(urlPath, head)
 *
 * @param {string} urlPath
 * @param {boolean} head
 * @returns {Promise.<Object>} ({status, type, body})
 */
async function getPage(urlPath, head)
{
    let name = urlPath.split(/[?#]/)[0];
    try {
        name = decodeURIComponent(name);
    } catch (err) {
        return {status: 400, type: "text/plain", body: new Uint8Array(0)};
    }
    let file = path.join(root, path.normalize("/" + name));
    try {
        if (fs.statSync(file).isDirectory()) file = path.join(file, "index.html");
        let body = head? new Uint8Array(fs.statSync(file).size) : new Uint8Array(fs.readFileSync(file));
        return {status: 200, type: contentType(file), body};
    } catch (err) {
        let body = new TextEncoder().encode("Not found: " + name + "\r\n");
        return {status: 404, type: "text/plain", body};
    }
}

const ATTR_RDONLY = 0x01, ATTR_ARCHIVE = 0x20, ATTR_SET = 0x27;

/**
 * DirShare
 *
 * An SMB share (see assets/js/net-smb.js) whose files are a directory's.  A file is read-only if its owner can't
 * write it, and the hidden, system, and archive attributes are kept only while the gateway runs (a file starts with
 * just the archive attribute).
 */
class DirShare {
    constructor(root)
    {
        this.root = root;
        this.attrs = new Map();
    }

    file(p)
    {
        return path.join(this.root, ...p);
    }

    entry(name, file)
    {
        let st = fs.statSync(file), dir = st.isDirectory();
        let attr = (this.attrs.get(file) ?? (dir? 0 : ATTR_ARCHIVE)) & ~ATTR_RDONLY;
        if (!dir && !(st.mode & 0o200)) attr |= ATTR_RDONLY;
        return {name, dir, size: dir? 0 : st.size, mtime: st.mtime, attr};
    }

    list(p)
    {
        let dir = this.file(p);
        try {
            if (!fs.statSync(dir).isDirectory()) return null;
        } catch (err) {
            return null;
        }
        return fs.readdirSync(dir).filter((name) => dosName(name)).flatMap((name) => {
            try {
                return [this.entry(name, path.join(dir, name))];
            } catch (err) {
                return [];
            }
        });
    }

    stat(p)
    {
        try {
            return this.entry(p[p.length - 1] || "", this.file(p));
        } catch (err) {
            return null;
        }
    }

    read(p, offset, count)
    {
        let fd = fs.openSync(this.file(p), "r");
        try {
            let buf = Buffer.alloc(count);
            let n = fs.readSync(fd, buf, 0, count, offset);
            return new Uint8Array(buf.buffer, buf.byteOffset, n);
        } finally {
            fs.closeSync(fd);
        }
    }

    write(p, offset, bytes)
    {
        let fd = fs.openSync(this.file(p), "r+");
        try {
            fs.writeSync(fd, bytes, 0, bytes.length, offset);
        } finally {
            fs.closeSync(fd);
        }
        this.archive(p);
    }

    truncate(p, size)
    {
        fs.truncateSync(this.file(p), size);
        this.archive(p);
    }

    archive(p)
    {
        let file = this.file(p);
        this.attrs.set(file, (this.attrs.get(file) ?? ATTR_ARCHIVE) | ATTR_ARCHIVE);
    }

    create(p)
    {
        fs.writeFileSync(this.file(p), "");
        this.archive(p);
    }

    mkdir(p)
    {
        fs.mkdirSync(this.file(p));
    }

    rmdir(p)
    {
        fs.rmdirSync(this.file(p));
    }

    unlink(p)
    {
        fs.unlinkSync(this.file(p));
        this.attrs.delete(this.file(p));
    }

    rename(p, newPath)
    {
        let attr = this.attrs.get(this.file(p));
        fs.renameSync(this.file(p), this.file(newPath));
        this.attrs.delete(this.file(p));
        if (attr != undefined) this.attrs.set(this.file(newPath), attr);
    }

    setTime(p, mtime)
    {
        fs.utimesSync(this.file(p), mtime, mtime);
    }

    setAttr(p, attr)
    {
        let file = this.file(p), st = fs.statSync(file);
        if (!st.isDirectory()) fs.chmodSync(file, (attr & ATTR_RDONLY)? st.mode & ~0o222 : st.mode | 0o200);
        this.attrs.set(file, attr & ATTR_SET & ~ATTR_RDONLY);
    }

    space()
    {
        let st = fs.statfsSync(this.root);
        return {total: st.blocks * st.bsize, free: st.bavail * st.bsize};
    }
}

let shares = null;
if (typeof args.share == "string") {
    shares = {};
    for (let spec of args.share.split(",")) {
        let match = spec.match(/^([^=]+)=(.*)$/);
        let dir = path.resolve(match? match[2] : spec), image = /\.json$/i.test(dir);
        if (!fs.existsSync(dir) || fs.statSync(dir).isDirectory() == image) {
            process.stderr.write("gateway.js: no such " + (image? "disk image: " : "directory: ") + dir + "\n");
            process.exit(1);
        }
        let name = (match? match[1] : path.basename(dir, ".json")).toUpperCase();
        shares[name] = image? new DiskShare(() => JSON.parse(fs.readFileSync(dir, "utf8"))) : new DirShare(dir);
    }
}

const log = typeof args.log == "string"? (s) => fs.appendFileSync(args.log, new Date().toISOString() + " " + s + "\n") : null;
const pipes = new PipeHub();

/**
 * newGateway(options)
 *
 * @param {Object} options (the NetGateway options for the link: send or sendFrame, and ethernet)
 * @returns {NetGateway}
 */
const newGateway = (options) => new NetGateway({
    ...options,
    getPage,
    hosts: typeof args.hosts == "string"? args.hosts.split(",") : undefined,
    getWeb: args.noweb? null : (url, time) => getWayback(url, time),
    era: typeof args.era == "string"? args.era : undefined,
    getFile: args.noftp? null : (url, start, end) => getRemote(url, start, end),
    ftpSite: typeof args.ftpsite == "string"? args.ftpsite : undefined,
    ftpHost: typeof args.ftphost == "string"? args.ftphost : undefined,
    shares,
    pipes,
    log
});

let gateway = args.ws? null : newGateway({
    send: (bytes) => process.stdout.write(Buffer.from(bytes)),
    ethernet: !!args.ethernet
});

const BACKLOG = 64 * 1024;      // bytes for the PC past which we stop reading a socket for a while
let nextPort = 1024;

/**
 * forward(socket, port)
 *
 * Connects a socket to one of the PC's ports (see --listen).
 *
 * @param {net.Socket} socket
 * @param {number} port
 */
function forward(socket, port)
{
    let conn = gateway.connect(PC_IP, port, SERVER_IP, nextPort);
    if (++nextPort > 4999) nextPort = 1024;
    conn.pipe = {
        receive: (data) => socket.write(Buffer.from(data)),
        close: () => socket.end()
    };
    conn.refill = function() {
        if (socket.isPaused() && conn.out.length - conn.una < BACKLOG) socket.resume();
    };
    socket.on("data", function(data) {
        for (let b of data) conn.out.push(b);
        if (conn.out.length - conn.una >= BACKLOG) socket.pause();
        gateway.pump(conn);
    });
    socket.on("end", function() {
        conn.finQueued = true;
        gateway.pump(conn);
    });
    socket.on("error", () => gateway.abort(conn));
}

if (typeof args.listen == "string") {
    for (let spec of args.listen.split(",")) {
        let match = spec.match(/^(?:(.*):)?(\d+):(\d+)$/);
        if (!match) {
            process.stderr.write("gateway.js: invalid --listen: " + spec + "\n");
            process.exit(1);
        }
        let server = net.createServer({allowHalfOpen: true}, (socket) => forward(socket, +match[3]));
        server.on("error", function(err) {
            process.stderr.write("gateway.js: " + err.message + "\n");
            process.exit(1);
        });
        server.listen(+match[2], match[1] || "127.0.0.1");
    }
}

/**
 * connectSocket(url, send)
 *
 * Connects a web page's WebSocket to a gateway of its own (see RemoteGateway in net-gateway.js, the other end).
 *
 * @param {string} url ("/?ethernet", whose messages are Ethernet frames, or "/?serial", whose messages are SLIP bytes)
 * @param {function(Uint8Array)} send
 * @returns {Object} (see listen)
 */
function connectSocket(url, send)
{
    let ethernet = url.endsWith("?ethernet");
    let gateway = newGateway(ethernet? {ethernet, sendFrame: send} : {send: (bytes) => send(Uint8Array.from(bytes))});
    if (log) log("page connected (" + (ethernet? "ethernet" : "serial") + ")");
    return {
        receive: (data) => ethernet? gateway.receiveFrame(data) : gateway.receive(data),
        close: function() {
            gateway.reset();
            if (log) log("page disconnected");
        }
    };
}

if (args.ws) {
    let refuse = function(origin) {
        process.stderr.write("gateway.js: refused a page from " + origin + " (see --origin)\n");
    };
    let ready = () => process.stdout.write("Add #gateway=ws://localhost:" + args.ws + " to a page's address to connect it\n");
    let origins = typeof args.origin == "string"? args.origin.split(",") : [];
    listen(+args.ws, origins, connectSocket, refuse, ready, DISCS_PATH, serveDiscs).on("error", function(err) {
        process.stderr.write("gateway.js: " + err.message + "\n");
        process.exit(1);
    });
} else {
    process.stdin.on("data", (data) => gateway.receive(data));
    process.stdin.on("end", () => process.exit(0));
    process.stdout.on("error", () => process.exit(0));
}
