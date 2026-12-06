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
 * Its web server's pages are files in a directory (by default, the site that Jekyll builds in _site);
 * a path that names a directory gets its index.html.  Every other host's pages are the Wayback Machine's
 * captures (from the era that a request's Accept-Datetime header asks for, or else --era), unless --noweb
 * is given.  Its FTP server's files are a web site's (see assets/js/net-ftp.js), unless --noftp is given.
 * The network itself is in assets/js/net-gateway.js.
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
 *      --log=file      append a log of connections, requests, and errors to file
 *      --ethernet      the frames are Ethernet frames (from an NE2000) instead of IP packets
 */

import fs from "fs";
import path from "path";
import { fileURLToPath } from "url";
import { NetGateway, contentType, getWayback } from "../../assets/js/net-gateway.js";
import { getRemote } from "../../assets/js/net-ftp.js";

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

let gateway = new NetGateway({
    send: (bytes) => process.stdout.write(Buffer.from(bytes)),
    getPage,
    hosts: typeof args.hosts == "string"? args.hosts.split(",") : undefined,
    getWeb: args.noweb? null : (url, time) => getWayback(url, time),
    era: typeof args.era == "string"? args.era : undefined,
    getFile: args.noftp? null : (url, start, end) => getRemote(url, start, end),
    ftpSite: typeof args.ftpsite == "string"? args.ftpsite : undefined,
    ftpHost: typeof args.ftphost == "string"? args.ftphost : undefined,
    ethernet: !!args.ethernet,
    log: typeof args.log == "string"? (s) => fs.appendFileSync(args.log, new Date().toISOString() + " " + s + "\n") : null
});

process.stdin.on("data", (data) => gateway.receive(data));
process.stdin.on("end", () => process.exit(0));
process.stdout.on("error", () => process.exit(0));
