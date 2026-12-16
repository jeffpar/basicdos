/**
 * @fileoverview SMB file server for BASIC-DOS's network gateway (see net-gateway.js)
 * @copyright © 2026 Jeff Parsons
 * @license MIT <https://www.pcjs.org/LICENSE.txt>
 *
 * The gateway's SMB server (TCP port 445 on SERVER_IP, with SMB's 4-byte message lengths instead of NetBIOS sessions,
 * or port 139, where a NetBIOS session request must come first, for SMB.SYS /N) speaks the original "core" dialect of SMB ("PC NETWORK PROGRAM 1.0"), whose requests are a close match for DOS's
 * own functions (eg, a WRITE of zero bytes sets a file's size), with 8.3 names, DOS attributes, and DOS times and dates
 * in directory searches.  BASIC-DOS's SMB.SYS is its client (see src/os/dd/smb), and every share is open to anyone.
 *
 * Each share is a backend object with these functions (each of which may return a Promise instead, eg, to fetch a
 * file first; the session answers one message at a time, in order), whose paths are arrays of names as the backend
 * stores them (eg, ["SRC", "README.TXT"], or [] for the share's root):
 *
 *      list(path): returns an Array of {name, dir, size, mtime, attr} for a directory, or null if it isn't one
 *      stat(path): returns {name, dir, size, mtime, attr} for a file or directory, or null if there's none
 *      read(path, offset, count): returns a Uint8Array of up to count bytes
 *      write(path, offset, bytes): writes bytes (a Uint8Array) at offset, extending the file as needed
 *      truncate(path, size): sets the file's size
 *      create(path): creates an empty file (or empties an existing one)
 *      mkdir(path), rmdir(path), unlink(path), rename(path, newPath)
 *      setTime(path, mtime): sets the time of the last write (a Date)
 *      setAttr(path, attr): sets the attributes (read-only, hidden, system, and archive)
 *      space(): returns {total, free} (in bytes)
 *
 * An entry's attr holds only those four attributes (bits 0, 1, 2, and 5), and a backend function that fails throws
 * (or rejects with) an Error.  Only names that are valid DOS names (an upper-case version, at most 8 characters and
 * an extension of at most 3) are visible, and a DOS name finds an entry without regard to case.  Times are local times: a time sent
 * as seconds since 1970 (UTIME) holds the local time's fields as if it were UTC, in both directions.
 */

export const SMB_PORT = 445;
export const NETBIOS_PORT = 139;        // the port of SMB in NetBIOS sessions (RFC 1001 and 1002)
export const SMB_DIALECT = "PC NETWORK PROGRAM 1.0";

const MAX_BUFFER = 16384;               // the largest message we accept (and READ data we send, less overhead)
const NB_MESSAGE = 0x00, NB_REQUEST = 0x81, NB_ACCEPT = 0x82, NB_REJECT = 0x83, NB_KEEPALIVE = 0x85;
const NB_NOTPRESENT = 0x82;             // the error code of a session request for a name that isn't ours
const NB_FILESERVER = 0x20;             // the last byte of a file server's NetBIOS name
const ANY_SERVER = "*SMBSERVER";        // the name that stands for any server's
const MAX_FIDS = 64;                    // open files per session

const CMD = {
    MKDIR: 0x00, RMDIR: 0x01, OPEN: 0x02, CREATE: 0x03, CLOSE: 0x04, FLUSH: 0x05, DELETE: 0x06, RENAME: 0x07,
    QUERYINFO: 0x08, SETINFO: 0x09, READ: 0x0A, WRITE: 0x0B, CREATENEW: 0x0F, CHECKDIR: 0x10, EXIT: 0x11,
    TREECONNECT: 0x70, TREEDISCONNECT: 0x71, NEGOTIATE: 0x72, DISKINFO: 0x80, SEARCH: 0x81
};
const ERRDOS = 1, ERRSRV = 2, ERRHRD = 3;
const ERR = {
    badfunc: 1, badfile: 2, badpath: 3, nofids: 4, noaccess: 5, badfid: 6, nofiles: 18,
    invnetname: 6, invtid: 5, diskfull: 39
};
const ATTR_RDONLY = 0x01, ATTR_HIDDEN = 0x02, ATTR_SYSTEM = 0x04, ATTR_VOLUME = 0x08, ATTR_DIR = 0x10;
const ATTR_ARCHIVE = 0x20, ATTR_SET = ATTR_RDONLY | ATTR_HIDDEN | ATTR_SYSTEM | ATTR_ARCHIVE;
const DOS_NAME = /^[A-Z0-9!#$%&'()\-@^_`{}~]{1,8}(\.[A-Z0-9!#$%&'()\-@^_`{}~]{1,3})?$/;

class SMBError extends Error {
    constructor(code, errClass = ERRDOS)
    {
        super("SMB error " + errClass + "/" + code);
        this.code = code;
        this.errClass = errClass;
    }
}

/**
 * dosName(name)
 *
 * @param {string} name (a backend's name)
 * @returns {string|null} (its DOS name, or null if it has none)
 */
export function dosName(name)
{
    let upper = name.toUpperCase();
    return DOS_NAME.test(upper)? upper : null;
}

/**
 * name11(name)
 *
 * @param {string} name (a DOS name, or a pattern with "?" and "*" wildcards)
 * @returns {string} (its 11-character form, eg, "README  TXT")
 */
function name11(name)
{
    if (name == "." || name == "..") return name.padEnd(11);
    let dot = name.indexOf("."), base = dot < 0? name : name.slice(0, dot), ext = dot < 0? "" : name.slice(dot + 1);
    let part = (s, n) => {
        let star = s.indexOf("*");
        if (star >= 0) s = s.slice(0, star).padEnd(n, "?");
        return s.slice(0, n).padEnd(n);
    };
    return part(base, 8) + part(ext, 3);
}

/**
 * match11(pattern, name)
 *
 * @param {string} pattern (11 characters, where "?" matches anything)
 * @param {string} name (11 characters)
 * @returns {boolean}
 */
function match11(pattern, name)
{
    for (let i = 0; i < 11; i++) {
        if (pattern[i] != "?" && pattern[i] != name[i]) return false;
    }
    return true;
}

/**
 * dosTime(date) and dosDate(date)
 *
 * @param {Date} date
 * @returns {number} (the DOS time or date of the date's local time)
 */
const dosTime = (date) => (date.getHours() << 11) | (date.getMinutes() << 5) | (date.getSeconds() >> 1);
const dosDate = (date) => (Math.max(date.getFullYear() - 1980, 0) << 9) | ((date.getMonth() + 1) << 5) | date.getDate();

/**
 * toUTime(date) and fromUTime(utime)
 *
 * @param {Date} date
 * @param {number} utime
 */
const toUTime = (date) => Math.max(0, Math.floor(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate(),
    date.getHours(), date.getMinutes(), date.getSeconds()) / 1000));
const fromUTime = (utime) => {
    let d = new Date(utime * 1000);
    return new Date(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate(), d.getUTCHours(), d.getUTCMinutes(), d.getUTCSeconds());
};

const get16 = (b, i) => b[i] | (b[i + 1] << 8);
const get32 = (b, i) => (get16(b, i) | (get16(b, i + 2) << 16)) >>> 0;
const put16 = (b, i, v) => { b[i] = v & 0xff; b[i + 1] = (v >> 8) & 0xff; };
const put32 = (b, i, v) => { put16(b, i, v & 0xffff); put16(b, i + 2, (v >>> 16) & 0xffff); };

/**
 * getNetBIOSName(label)
 *
 * Decodes a NetBIOS name, whose 16 bytes (15 characters, blank-padded, and a type) are encoded as 32 letters.
 *
 * @param {string} label
 * @returns {Object|null} ({name, type}, or null if the label isn't an encoded name)
 */
export function getNetBIOSName(label)
{
    if (!/^[A-P]{32}$/i.test(label)) return null;
    let codes = [];
    for (let i = 0; i < 32; i += 2) {
        codes.push(parseInt(label[i], 36) - 10 << 4 | parseInt(label[i + 1], 36) - 10);
    }
    return {name: String.fromCharCode(...codes.slice(0, 15)).trimEnd(), type: codes[15]};
}

/**
 * isServerName(label, hosts)
 *
 * @param {string} label (an encoded NetBIOS name)
 * @param {Array.<string>} hosts (the server's host names; the first part of each is also a NetBIOS name)
 * @returns {boolean} true if the name is the file server's
 */
export function isServerName(label, hosts)
{
    let nb = getNetBIOSName(label);
    return !!nb && nb.type == NB_FILESERVER && hosts.some((host) => host.split(".")[0].slice(0, 15).toUpperCase() == nb.name);
}

export class SMBSession {
    /**
     * constructor(gateway, conn, shares)
     *
     * @this {SMBSession}
     * @param {NetGateway} gateway (whose pump and trace the session uses)
     * @param {Object} conn
     * @param {Object} shares (backends, by share name)
     */
    constructor(gateway, conn, shares)
    {
        this.gateway = gateway;
        this.conn = conn;
        this.waiting = conn.dport == NETBIOS_PORT;  // true until a NetBIOS session begins
        this.shares = new Map(Object.entries(shares).map(([name, share]) => [name.toUpperCase(), share]));
        this.trees = new Map();         // shares by TID
        this.nextTID = 1;
        this.fids = new Map();          // open files ({tree, path, write}) by FID
        this.nextFID = 1;
        this.input = [];
        this.queue = Promise.resolve();  // answers, in order (since a backend may be asynchronous)
    }

    /**
     * receive(data)
     *
     * Collects the connection's bytes into messages (each with a 4-byte header whose last 3 bytes are its length),
     * and answers each one.  On NETBIOS_PORT, the first must be a session request, for one of the server's names.
     *
     * @this {SMBSession}
     * @param {Uint8Array} data
     */
    receive(data)
    {
        for (let b of data) this.input.push(b);
        while (this.input.length >= 4) {
            let type = this.input[0];
            let len = (this.input[1] << 16) | (this.input[2] << 8) | this.input[3];
            if (len > MAX_BUFFER + 1024) {
                this.gateway.trace("SMB message too long (" + len + ")");
                this.input = [];
                return;
            }
            if (this.input.length < 4 + len) break;
            let msg = Uint8Array.from(this.input.slice(4, 4 + len));
            this.input.splice(0, 4 + len);
            if (type == NB_KEEPALIVE) continue;
            if (this.waiting) {
                this.begin(type, msg);
                continue;
            }
            if (type != NB_MESSAGE) {
                this.input = [];
                return;
            }
            if (len >= 33 && msg[0] == 0xFF && msg[1] == 0x53 && msg[2] == 0x4D && msg[3] == 0x42) {
                this.queue = this.queue.then(() => this.answer(msg));
            }
        }
    }

    /**
     * begin(type, msg)
     *
     * Answers a NetBIOS session request, whose data is the server's name and the client's, each encoded as a DNS
     * name (see getNetBIOSName).  Like an older server's, our name must match (or be ANY_SERVER).
     *
     * @this {SMBSession}
     * @param {number} type
     * @param {Uint8Array} msg
     */
    begin(type, msg)
    {
        let label = msg[0] == 32? String.fromCharCode(...msg.subarray(1, 33)) : "";
        let nb = getNetBIOSName(label);
        this.waiting = type != NB_REQUEST || !nb || nb.name != ANY_SERVER && !isServerName(label, this.gateway.hosts);
        this.gateway.trace("NetBIOS session with " + (nb? nb.name : "?") + (this.waiting? " refused" : ""));
        this.conn.out.push(...(this.waiting? [NB_REJECT, 0, 0, 1, NB_NOTPRESENT] : [NB_ACCEPT, 0, 0, 0]));
        this.gateway.pump(this.conn);
    }

    /**
     * answer(msg)
     *
     * @this {SMBSession}
     * @param {Uint8Array} msg (an SMB message)
     */
    async answer(msg)
    {
        let cmd = msg[4], wc = msg[32];
        let words = msg.subarray(33, 33 + wc * 2);
        let bc = get16(msg, 33 + wc * 2), bytes = msg.subarray(35 + wc * 2, 35 + wc * 2 + bc);
        let reply = {words: [], bytes: []};
        let header = msg.slice(0, 32);
        try {
            await this.command(cmd, get16(msg, 24), words, bytes, reply, header);
        } catch (err) {
            let code = err.code, errClass = err.errClass;
            if (!(err instanceof SMBError)) {
                this.gateway.trace("SMB " + cmd.toString(16) + ": " + err.message);
                code = err.code == "ENOSPC"? ERR.diskfull : ERR.noaccess;
                errClass = err.code == "ENOSPC"? ERRHRD : ERRDOS;
            }
            header[5] = errClass;
            put16(header, 7, code);
            reply = {words: [], bytes: []};
        }
        if (!this.conn) return;         // (the connection closed while a backend was busy)
        header[9] |= 0x80;              // a reply
        let n = 32 + 1 + reply.words.length * 2 + 2 + reply.bytes.length;
        let out = this.conn.out;
        out.push(0, (n >> 16) & 0xff, (n >> 8) & 0xff, n & 0xff);
        for (let i = 0; i < 32; i++) out.push(header[i]);
        out.push(reply.words.length);
        for (let w of reply.words) out.push(w & 0xff, (w >> 8) & 0xff);
        out.push(reply.bytes.length & 0xff, (reply.bytes.length >> 8) & 0xff);
        for (let i = 0; i < reply.bytes.length; i++) out.push(reply.bytes[i]);
        this.gateway.pump(this.conn);
    }

    /**
     * command(cmd, tid, words, bytes, reply, header)
     *
     * @this {SMBSession}
     * @param {number} cmd
     * @param {number} tid
     * @param {Uint8Array} words
     * @param {Uint8Array} bytes
     * @param {Object} reply ({words, bytes}, which the command fills in)
     * @param {Uint8Array} header (the reply's header, whose TID a TREECONNECT sets)
     */
    async command(cmd, tid, words, bytes, reply, header)
    {
        let w = (i) => get16(words, i * 2), share, path, fid, entry;
        if (cmd == CMD.NEGOTIATE) {
            let dialects = String.fromCharCode(...bytes).split("\x02").slice(1).map((s) => s.replace(/\0.*$/, ""));
            reply.words = [dialects.indexOf(SMB_DIALECT) >>> 0 & 0xffff];
            return;
        }
        if (cmd == CMD.TREECONNECT) {
            let strings = this.strings(bytes);
            let name = (strings[0] || "").split("\\").pop().toUpperCase();
            if (!this.shares.has(name)) throw new SMBError(ERR.invnetname, ERRSRV);
            tid = this.nextTID++;
            this.trees.set(tid, this.shares.get(name));
            this.gateway.trace("SMB connect " + name + " (TID " + tid + ")");
            reply.words = [MAX_BUFFER, tid];
            put16(header, 24, tid);
            return;
        }
        if (cmd == CMD.EXIT) return;
        share = this.trees.get(tid);
        if (!share) throw new SMBError(ERR.invtid, ERRSRV);
        switch (cmd) {
        case CMD.TREEDISCONNECT:
            this.trees.delete(tid);
            for (let [id, file] of this.fids) if (file.share === share) this.fids.delete(id);
            return;
        case CMD.DISKINFO: {
            let space = await share.space(), unit = 64 * 512;
            reply.words = [Math.min(Math.floor(space.total / unit), 0xffff), 64, 512,
                Math.min(Math.floor(space.free / unit), 0xfffe), 0];
            return;
        }
        case CMD.CHECKDIR:
            path = await this.resolve(share, this.strings(bytes)[0], true);
            return;
        case CMD.MKDIR: {
            let [dir, name] = await this.parent(share, this.strings(bytes)[0]);
            if (await this.find(share, dir, name)) throw new SMBError(ERR.noaccess);
            await share.mkdir([...dir, name]);
            return;
        }
        case CMD.RMDIR:
            path = await this.resolve(share, this.strings(bytes)[0], true);
            if (!path.length) throw new SMBError(ERR.noaccess);
            if ((await share.list(path)).some((e) => dosName(e.name))) throw new SMBError(ERR.noaccess);
            await share.rmdir(path);
            return;
        case CMD.OPEN: {
            path = await this.resolve(share, this.strings(bytes)[0]);
            entry = await share.stat(path);
            let mode = w(0), write = (mode & 3) != 0;
            if (entry.dir || write && (entry.attr & ATTR_RDONLY)) throw new SMBError(ERR.noaccess);
            fid = this.newFID(share, path, write);
            reply.words = [fid, entry.attr, ...this.u32(toUTime(entry.mtime)), ...this.u32(entry.size), mode & 0x7f];
            return;
        }
        case CMD.CREATE:
        case CMD.CREATENEW: {
            let [dir, name] = await this.parent(share, this.strings(bytes)[0]);
            let found = await this.find(share, dir, name);
            if (found && (cmd == CMD.CREATENEW || found.dir || (found.attr & ATTR_RDONLY))) throw new SMBError(ERR.noaccess);
            path = [...dir, found? found.name : name];
            await share.create(path);
            await share.setAttr(path, (w(0) & ATTR_SET) | ATTR_ARCHIVE);
            reply.words = [this.newFID(share, path, true)];
            return;
        }
        case CMD.CLOSE: {
            let file = this.file(w(0)), time = get32(words, 2);
            this.fids.delete(w(0));
            if (time && time != 0xffffffff) await share.setTime(file.path, fromUTime(time));
            return;
        }
        case CMD.FLUSH:
            return;
        case CMD.DELETE:
            path = await this.resolve(share, this.strings(bytes)[0]);
            entry = await share.stat(path);
            if (entry.dir || (entry.attr & ATTR_RDONLY) || this.isOpen(share, path)) throw new SMBError(ERR.noaccess);
            await share.unlink(path);
            return;
        case CMD.RENAME: {
            let [from, to] = this.strings(bytes);
            path = await this.resolve(share, from);
            let [dir, name] = await this.parent(share, to);
            if (await this.find(share, dir, name) || this.isOpen(share, path)) throw new SMBError(ERR.noaccess);
            if (path.length && path.every((p, i) => dir[i] === p)) throw new SMBError(ERR.noaccess);   // (into itself)
            await share.rename(path, [...dir, name]);
            return;
        }
        case CMD.QUERYINFO:
            path = await this.resolve(share, this.strings(bytes)[0]);
            entry = await share.stat(path);
            reply.words = [entry.attr | (entry.dir? ATTR_DIR : 0), ...this.u32(toUTime(entry.mtime)),
                ...this.u32(entry.dir? 0 : entry.size), 0, 0, 0, 0, 0];
            return;
        case CMD.SETINFO: {
            path = await this.resolve(share, this.strings(bytes)[0]);
            if (!path.length) throw new SMBError(ERR.noaccess);
            let time = get32(words, 2);
            await share.setAttr(path, w(0) & ATTR_SET);
            if (time && time != 0xffffffff) await share.setTime(path, fromUTime(time));
            return;
        }
        case CMD.READ: {
            let file = this.file(w(0)), count = Math.min(w(1), MAX_BUFFER - 64);
            let data = await share.read(file.path, get32(words, 4), count);
            reply.words = [data.length, 0, 0, 0, 0];
            reply.bytes = new Uint8Array(3 + data.length);
            reply.bytes[0] = 1;
            put16(reply.bytes, 1, data.length);
            reply.bytes.set(data, 3);
            return;
        }
        case CMD.WRITE: {
            let file = this.file(w(0)), count = w(1), offset = get32(words, 4);
            if (!file.write) throw new SMBError(ERR.noaccess);
            if (!count) {
                await share.truncate(file.path, offset);
            } else {
                if (bytes[0] != 1 || get16(bytes, 1) < count || bytes.length < 3 + count) throw new SMBError(ERR.badfunc);
                try {
                    await share.write(file.path, offset, bytes.subarray(3, 3 + count));
                } catch (err) {
                    if (err.code != "ENOSPC") throw err;
                    count = 0;          // a full disk is a short write, as in DOS
                }
            }
            reply.words = [count];
            return;
        }
        case CMD.SEARCH:
            await this.search(share, w(0), w(1), bytes, reply);
            return;
        }
        throw new SMBError(ERR.badfunc);
    }

    /**
     * search(share, max, attr, bytes, reply)
     *
     * Finds up to max entries whose names match the pattern (the last name of the path in bytes), and whose
     * attributes are allowed: normal files always, and hidden and system files and directories only if attr has
     * them; if attr has the volume attribute, the only match is the volume label (the share's name).  Each entry is
     * 43 bytes: a 21-byte resume key (whose bytes 1-11 are the entry's 11-character name, 12-15 its index, and 17-20
     * the client's own), its attributes, time, date, size, and its 8.3 name (13 bytes, null-padded).  Entries are in
     * order of their 11-character names (after "." and ".."), and a search continues after the entry whose name is
     * in its resume key (or if that entry is gone, eg, deleted, at the next name), so that changes between searches
     * don't skip any; the end is ERRnofiles.
     *
     * @this {SMBSession}
     * @param {Object} share
     * @param {number} max
     * @param {number} attr
     * @param {Uint8Array} bytes
     * @param {Object} reply
     */
    async search(share, max, attr, bytes, reply)
    {
        let end = bytes.indexOf(0, 1);
        let spec = String.fromCharCode(...bytes.subarray(1, end));
        let key = bytes.subarray(end + 4, end + 4 + get16(bytes, end + 2));
        let slash = spec.lastIndexOf("\\");
        let pattern = name11((slash < 0? spec : spec.slice(slash + 1)).toUpperCase() || "*.*");
        let dir = await this.resolve(share, slash < 0? "" : spec.slice(0, slash), true);
        let entries = [];
        if (attr & ATTR_VOLUME) {
            let label = [...this.shares].find(([name, s]) => s === share)[0];
            entries.push({name11: (label.slice(0, 8) + (label.length > 8? label.slice(8, 11) : "")).padEnd(11),
                name: label.slice(0, 8) + (label.length > 8? "." + label.slice(8, 11) : ""), attr: ATTR_VOLUME,
                size: 0, mtime: new Date()});
        } else {
            if (dir.length) {
                let me = await share.stat(dir), up = dir.length > 1? await share.stat(dir.slice(0, -1)) : me;
                entries.push({name: ".", dir: true, attr: 0, size: 0, mtime: me.mtime});
                entries.push({name: "..", dir: true, attr: 0, size: 0, mtime: up.mtime});
            }
            let names = new Set(), files = [];
            for (let e of (await share.list(dir)).sort((a, b) => a.name < b.name? -1 : a.name > b.name? 1 : 0)) {
                let name = dosName(e.name);
                if (!name || names.has(name)) continue;
                names.add(name);
                files.push({...e, name, name11: name11(name)});
            }
            for (let e of entries) e.name11 = name11(e.name);
            entries.push(...files.sort((a, b) => a.name11 < b.name11? -1 : a.name11 > b.name11? 1 : 0));
            entries = entries.filter((e) => !(((e.dir? ATTR_DIR : 0) | (e.attr & (ATTR_HIDDEN | ATTR_SYSTEM))) & ~attr));
            entries = entries.filter((e) => match11(pattern, e.name11));
        }
        let first = 0;
        if (key.length >= 21) {
            let last = String.fromCharCode(...key.subarray(1, 12));
            first = entries.findIndex((e) => e.name11 == last) + 1;
            if (!first) first = entries.findIndex((e) => e.name != "." && e.name != ".." && e.name11 > last);
            if (first < 0) first = entries.length;
        }
        let found = entries.slice(first, first + Math.min(max, Math.floor((MAX_BUFFER - 64) / 43)));
        if (!found.length) throw new SMBError(ERR.nofiles);
        let data = new Uint8Array(3 + found.length * 43);
        data[0] = 5;
        put16(data, 1, found.length * 43);
        found.forEach((e, i) => {
            let p = 3 + i * 43;
            for (let j = 0; j < 11; j++) data[p + 1 + j] = e.name11.charCodeAt(j);
            put32(data, p + 12, first + i);
            if (key.length >= 21) data.set(key.subarray(17, 21), p + 17);
            data[p + 21] = (e.dir? ATTR_DIR : 0) | e.attr;
            put16(data, p + 22, dosTime(e.mtime));
            put16(data, p + 24, dosDate(e.mtime));
            put32(data, p + 26, e.dir? 0 : e.size);
            for (let j = 0; j < e.name.length && j < 12; j++) data[p + 30 + j] = e.name.charCodeAt(j);
        });
        reply.words = [found.length];
        reply.bytes = data;
    }

    /**
     * strings(bytes)
     *
     * @this {SMBSession}
     * @param {Uint8Array} bytes (each string preceded by a format byte, eg, 4 for a path, and ending with a null)
     * @returns {Array.<string>}
     */
    strings(bytes)
    {
        let strings = [];
        for (let i = 0; i < bytes.length;) {
            let end = bytes.indexOf(0, i + 1);
            if (end < 0) end = bytes.length;
            strings.push(String.fromCharCode(...bytes.subarray(i + 1, end)));
            i = end + 1;
        }
        return strings;
    }

    /**
     * find(share, dir, name)
     *
     * @this {SMBSession}
     * @param {Object} share
     * @param {Array.<string>} dir
     * @param {string} name (a DOS name)
     * @returns {Promise.<Object|null>} (the directory's entry with that DOS name, if any)
     */
    async find(share, dir, name)
    {
        let list = await share.list(dir);
        if (!list) throw new SMBError(ERR.badpath);
        name = name.toUpperCase();
        return list.find((e) => dosName(e.name) == name) || null;
    }

    /**
     * resolve(share, spec, isDir)
     *
     * @this {SMBSession}
     * @param {Object} share
     * @param {string} spec (a DOS path, eg, "\SRC\README.TXT")
     * @param {boolean} [isDir] (true if it must be a directory)
     * @returns {Promise.<Array.<string>>} (the backend's path; ERRbadfile or ERRbadpath if there's none)
     */
    async resolve(share, spec, isDir = false)
    {
        let names = spec.split("\\").filter((s) => s && s != "."), path = [];
        for (let i = 0; i < names.length; i++) {
            if (names[i] == "..") {
                path.pop();
                continue;
            }
            let e = await this.find(share, path, names[i]);
            let last = i == names.length - 1;
            if (!e || (!last || isDir) && !e.dir) throw new SMBError(last && !isDir? ERR.badfile : ERR.badpath);
            path.push(e.name);
        }
        return path;
    }

    /**
     * parent(share, spec)
     *
     * @this {SMBSession}
     * @param {Object} share
     * @param {string} spec (a DOS path for a new name)
     * @returns {Promise.<Array>} ([the backend's path of its directory, its DOS name])
     */
    async parent(share, spec)
    {
        let slash = spec.lastIndexOf("\\");
        let name = spec.slice(slash + 1).toUpperCase();
        if (!DOS_NAME.test(name)) throw new SMBError(ERR.noaccess);
        return [await this.resolve(share, slash < 0? "" : spec.slice(0, slash), true), name];
    }

    /**
     * newFID(share, path, write)
     *
     * @this {SMBSession}
     * @param {Object} share
     * @param {Array.<string>} path
     * @param {boolean} write
     * @returns {number}
     */
    newFID(share, path, write)
    {
        if (this.fids.size >= MAX_FIDS) throw new SMBError(ERR.nofids);
        while (this.fids.has(this.nextFID) || !this.nextFID) this.nextFID = (this.nextFID + 1) & 0xffff;
        let fid = this.nextFID++;
        this.fids.set(fid, {share, path, write});
        return fid;
    }

    /**
     * file(fid)
     *
     * @this {SMBSession}
     * @param {number} fid
     * @returns {Object}
     */
    file(fid)
    {
        let file = this.fids.get(fid);
        if (!file) throw new SMBError(ERR.badfid);
        return file;
    }

    /**
     * isOpen(share, path)
     *
     * @this {SMBSession}
     * @param {Object} share
     * @param {Array.<string>} path
     * @returns {boolean}
     */
    isOpen(share, path)
    {
        let key = path.join("\\");
        for (let file of this.fids.values()) if (file.share === share && file.path.join("\\") == key) return true;
        return false;
    }

    /**
     * u32(n)
     *
     * @this {SMBSession}
     * @param {number} n
     * @returns {Array.<number>} (its two words, low first)
     */
    u32(n)
    {
        return [n & 0xffff, (n >>> 16) & 0xffff];
    }

    /**
     * close()
     *
     * @this {SMBSession}
     */
    close()
    {
        this.fids.clear();
        this.trees.clear();
        this.conn = null;
    }
}

/**
 * MemoryShare
 *
 * A share whose files are in memory (eg, for a web page), and are lost when the page is.
 */
export class MemoryShare {
    constructor(total = 16 * 1024 * 1024)
    {
        this.root = {dir: true, files: new Map(), mtime: new Date(), attr: 0};
        this.total = total;
    }

    node(path)
    {
        let node = this.root;
        for (let name of path) {
            node = node.dir? node.files.get(name) : null;
            if (!node) return null;
        }
        return node;
    }

    owner(path)
    {
        let dir = this.node(path.slice(0, -1));
        if (!dir || !dir.dir) throw new Error("no such directory");
        return dir;
    }

    entry(name, node)
    {
        return {name, dir: node.dir, size: node.dir? 0 : node.data.length, mtime: node.mtime, attr: node.attr};
    }

    list(path)
    {
        let node = this.node(path);
        return node && node.dir? Array.from(node.files, ([name, n]) => this.entry(name, n)) : null;
    }

    stat(path)
    {
        let node = this.node(path);
        return node? this.entry(path[path.length - 1] || "", node) : null;
    }

    read(path, offset, count)
    {
        return this.node(path).data.slice(offset, offset + count);
    }

    write(path, offset, bytes)
    {
        let node = this.node(path);
        if (offset + bytes.length > node.data.length) this.resize(node, offset + bytes.length);
        node.data.set(bytes, offset);
        node.mtime = new Date();
        node.attr |= ATTR_ARCHIVE;
    }

    truncate(path, size)
    {
        let node = this.node(path);
        this.resize(node, size);
        node.mtime = new Date();
        node.attr |= ATTR_ARCHIVE;
    }

    /**
     * resize(node, size)
     *
     * Sets a file's size (for write and truncate, which a subclass may replace with functions that return Promises).
     *
     * @this {MemoryShare}
     * @param {Object} node
     * @param {number} size
     */
    resize(node, size)
    {
        let data = new Uint8Array(size);
        data.set(node.data.subarray(0, Math.min(size, node.data.length)));
        node.data = data;
    }

    create(path)
    {
        let dir = this.owner(path), node = dir.files.get(path[path.length - 1]);
        if (node) {
            node.data = new Uint8Array(0);
            node.mtime = new Date();
        } else {
            dir.files.set(path[path.length - 1], {dir: false, data: new Uint8Array(0), mtime: new Date(), attr: ATTR_ARCHIVE});
        }
    }

    mkdir(path)
    {
        this.owner(path).files.set(path[path.length - 1], {dir: true, files: new Map(), mtime: new Date(), attr: 0});
    }

    rmdir(path)
    {
        this.owner(path).files.delete(path[path.length - 1]);
    }

    unlink(path)
    {
        this.owner(path).files.delete(path[path.length - 1]);
    }

    rename(path, newPath)
    {
        let node = this.node(path);
        this.owner(newPath).files.set(newPath[newPath.length - 1], node);
        this.owner(path).files.delete(path[path.length - 1]);
    }

    setTime(path, mtime)
    {
        this.node(path).mtime = mtime;
    }

    setAttr(path, attr)
    {
        this.node(path).attr = attr & ATTR_SET;
    }

    space()
    {
        let used = 0, walk = (node) => {
            for (let n of node.files.values()) used += n.dir? (walk(n), 0) : n.data.length;
        };
        walk(this.root);
        return {total: this.total, free: Math.max(this.total - used, 0)};
    }
}

/**
 * BrowserShare
 *
 * A MemoryShare kept in the browser's storage (IndexedDB), so that its files outlast the page, and every page of the
 * site that has a share with the same name has the same files.  They're loaded when the share is first used, and all
 * of them are saved shortly after each change; a share that can't be stored (eg, without IndexedDB) is only in memory.
 * A change that would make its files larger than the share's total fails with ENOSPC.
 */
export class BrowserShare extends MemoryShare {
    constructor(name, total = 8 * 1024 * 1024)
    {
        super(total);
        this.name = name;
        this.loaded = null;
        this.timer = null;
    }

    static openDB()
    {
        return new Promise((resolve, reject) => {
            let request = indexedDB.open("basicdos-smb", 1);
            request.onupgradeneeded = () => request.result.createObjectStore("shares");
            request.onsuccess = () => resolve(request.result);
            request.onerror = () => reject(request.error);
        });
    }

    load()
    {
        if (!this.loaded) {
            this.loaded = BrowserShare.openDB().then((db) => new Promise((resolve) => {
                let request = db.transaction("shares").objectStore("shares").get(this.name);
                request.onsuccess = () => {
                    if (request.result) this.root = BrowserShare.thaw(request.result);
                    resolve();
                };
                request.onerror = () => resolve();
            })).catch((err) => console.log("net-smb: share " + this.name + " isn't stored (" + err + ")"));
        }
        return this.loaded;
    }

    save()
    {
        clearTimeout(this.timer);
        this.timer = setTimeout(() => {
            BrowserShare.openDB().then((db) => {
                db.transaction("shares", "readwrite").objectStore("shares").put(BrowserShare.freeze(this.root), this.name);
            }).catch(() => {});
        }, 500);
    }

    static freeze(node)
    {
        let frozen = {dir: node.dir, mtime: node.mtime.getTime(), attr: node.attr};
        if (node.dir) {
            frozen.files = Array.from(node.files, ([name, n]) => [name, BrowserShare.freeze(n)]);
        } else {
            frozen.data = node.data;
        }
        return frozen;
    }

    static thaw(frozen)
    {
        let node = {dir: frozen.dir, mtime: new Date(frozen.mtime), attr: frozen.attr};
        if (node.dir) {
            node.files = new Map(frozen.files.map(([name, n]) => [name, BrowserShare.thaw(n)]));
        } else {
            node.data = frozen.data;
        }
        return node;
    }

    grow(bytes)
    {
        if (bytes > 0 && bytes > super.space().free) throw Object.assign(new Error("share is full"), {code: "ENOSPC"});
    }

    async write(path, offset, bytes)
    {
        await this.load();
        let node = this.node(path);
        this.grow(offset + bytes.length - (node? node.data.length : 0));
        super.write(path, offset, bytes);
        this.save();
    }

    async truncate(path, size)
    {
        await this.load();
        let node = this.node(path);
        this.grow(size - (node? node.data.length : 0));
        super.truncate(path, size);
        this.save();
    }
}

//
// BrowserShare's other functions load its files first, and those that change them save them afterward.
//
for (let name of ["list", "stat", "read", "space", "create", "mkdir", "rmdir", "unlink", "rename", "setTime", "setAttr"]) {
    let change = !["list", "stat", "read", "space"].includes(name);
    BrowserShare.prototype[name] = async function(...args) {
        await this.load();
        let result = MemoryShare.prototype[name].apply(this, args);
        if (change) this.save();
        return result;
    };
}

/**
 * readOnly()
 *
 * The functions of a read-only share that would change it.
 */
function readOnly()
{
    throw new Error("read-only share");
}

/**
 * DiskShare
 *
 * A MemoryShare whose files start as a PCjs disk image's (the JSON form of a disk with a FAT12 or FAT16 volume, eg,
 * from the site's diskette library), which load() returns (eg, by fetching it) the first time the share is used; a
 * subdirectory is read the first time it's used, and a file the first time it's read or changed.  Changes stay in
 * memory, so the image itself never changes, and they last only as long as the share does (eg, the page).
 */
export class DiskShare extends MemoryShare {
    constructor(load)
    {
        super(0);
        this.load = load;
        this.ready = null;
    }

    disk()
    {
        if (!this.ready) {
            this.ready = Promise.resolve(this.load()).then((image) => this.parse(image));
            this.ready.catch(() => this.ready = null);  // (so that the next use tries again)
        }
        return this.ready;
    }

    /**
     * parse(image)
     *
     * Converts the image's sectors (each an array of 32-bit values, whose last value fills the rest of the sector)
     * into bytes, and reads the volume's layout (from the image's volume table, or else its boot sector's BPB), its
     * free space, and its root directory.
     *
     * @this {DiskShare}
     * @param {Object} image
     */
    parse(image)
    {
        let info = image.imageInfo || {}, tracks = image.diskData;
        let size = info.sectorDefault || 512, heads = tracks[0].length, spt = info.trackDefault || tracks[0][0].length;
        let bytes = this.bytes = new Uint8Array(tracks.length * heads * spt * size);
        tracks.forEach((cylinder, c) => cylinder.forEach((track, h) => track.forEach((sector) => {
            let s = sector.s ?? sector.sector, d = sector.d ?? sector.data, len = sector.l ?? sector.length ?? size;
            if (s < 1 || s > spt || !d || !d.length) return;
            let off = ((c * heads + h) * spt + s - 1) * size;
            for (let i = 0; i < len && i < size; i += 4) {
                let v = d[Math.min(i >> 2, d.length - 1)];
                bytes[off + i] = v & 0xff;
                bytes[off + i + 1] = (v >> 8) & 0xff;
                bytes[off + i + 2] = (v >> 16) & 0xff;
                bytes[off + i + 3] = (v >>> 24) & 0xff;
            }
        })));
        let vol = image.volTable && image.volTable[0];
        if (!vol) {
            let bpb = (i) => get16(bytes, i), fats = bytes[16], reserved = bpb(14);
            if (bpb(11) != size || !bytes[13] || !fats) throw new Error("no FAT volume");
            let total = bpb(19) || get32(bytes, 32), vbaRoot = reserved + fats * bpb(22);
            let vbaData = vbaRoot + Math.ceil(bpb(17) * 32 / size);
            vol = {lbaStart: 0, vbaFAT: reserved, vbaRoot, rootTotal: bpb(17), vbaData, clusSecs: bytes[13],
                idFAT: (total - vbaData) / bytes[13] < 4085? 12 : 16, clusTotal: Math.floor((total - vbaData) / bytes[13])};
        }
        this.vol = vol;
        this.offset = (vba) => ((vol.lbaStart || 0) + vba) * size;
        this.clusterBytes = vol.clusSecs * size;
        this.total = (vol.clusTotal || 0) * this.clusterBytes;
        this.free = 0;
        for (let cluster = 2; cluster < (vol.clusTotal || 0) + 2; cluster++) {
            if (!this.next(cluster)) this.free += this.clusterBytes;
        }
        this.mtime = new Date(1980, 0, 1);
        this.root = {dir: true, files: this.parseDir([[this.offset(vol.vbaRoot), vol.rootTotal * 32]]), attr: 0};
        this.root.mtime = this.mtime;
    }

    /**
     * next(cluster)
     *
     * @this {DiskShare}
     * @param {number} cluster
     * @returns {number} (the cluster's FAT entry)
     */
    next(cluster)
    {
        let fat = this.offset(this.vol.vbaFAT);
        if (this.vol.idFAT != 12) return get16(this.bytes, fat + cluster * 2);
        let v = get16(this.bytes, fat + (cluster * 3 >> 1));
        return cluster & 1? v >> 4 : v & 0xfff;
    }

    /**
     * chain(cluster)
     *
     * @this {DiskShare}
     * @param {number} cluster
     * @returns {Array.<Array.<number>>} (the offset and length of each of the cluster chain's clusters)
     */
    chain(cluster)
    {
        let blocks = [], last = this.vol.idFAT == 12? 0xff8 : 0xfff8;
        while (cluster >= 2 && cluster < last && blocks.length < 65536) {
            blocks.push([this.offset(this.vol.vbaData + (cluster - 2) * this.vol.clusSecs), this.clusterBytes]);
            cluster = this.next(cluster);
        }
        return blocks;
    }

    /**
     * parseDir(blocks)
     *
     * @this {DiskShare}
     * @param {Array.<Array.<number>>} blocks (the directory's offsets and lengths)
     * @returns {Map} (its files, by name)
     */
    parseDir(blocks)
    {
        let files = new Map(), b = this.bytes;
        for (let [start, len] of blocks) {
            for (let o = start; o < start + len; o += 32) {
                if (!b[o]) return files;
                let attr = b[o + 11];
                if (b[o] == 0xE5 || b[o] == 0x2E || (attr & ATTR_VOLUME)) {
                    if (attr == ATTR_VOLUME) this.mtime = this.dosDate(get16(b, o + 24), get16(b, o + 22));
                    continue;
                }
                let name = String.fromCharCode(b[o] == 0x05? 0xE5 : b[o], ...b.subarray(o + 1, o + 8)).trimEnd();
                let ext = String.fromCharCode(...b.subarray(o + 8, o + 11)).trimEnd();
                let dir = !!(attr & ATTR_DIR);
                files.set(ext? name + "." + ext : name, {dir, attr: attr & ATTR_SET,
                    mtime: this.dosDate(get16(b, o + 24), get16(b, o + 22)), cluster: get16(b, o + 26),
                    size: dir? 0 : get32(b, o + 28), files: null, data: null});
            }
        }
        return files;
    }

    dosDate(date, time)
    {
        return new Date(1980 + (date >> 9), ((date >> 5) & 15) - 1, date & 31, time >> 11, (time >> 5) & 63, (time & 31) * 2);
    }

    /**
     * open(path, data)
     *
     * Reads the disk image (the first time), and each directory along the path that hasn't been read, so that
     * MemoryShare's functions can use them, and if data is true, the data of the file that the path names.
     *
     * @this {DiskShare}
     * @param {Array.<string>} path
     * @param {boolean} [data]
     */
    async open(path, data)
    {
        await this.disk();
        let node = this.root;
        for (let i = 0; node; i++) {
            if (node.dir) {
                if (!node.files) node.files = this.parseDir(this.chain(node.cluster));
            } else if (data && !node.data) {
                node.data = new Uint8Array(node.size);
                let pos = 0;
                for (let [start, len] of this.chain(node.cluster)) {
                    if (pos >= node.size) break;
                    let n = Math.min(len, node.size - pos);
                    node.data.set(this.bytes.subarray(start, start + n), pos);
                    pos += n;
                }
            }
            if (i == path.length || !node.dir) break;
            node = node.files.get(path[i]);
        }
    }

    entry(name, node)
    {
        return {name, dir: node.dir, size: node.data? node.data.length : node.size || 0, mtime: node.mtime, attr: node.attr};
    }

    /**
     * space()
     *
     * @this {DiskShare}
     * @returns {Object} (the volume's size and the free space it started with, which changes don't affect)
     */
    async space()
    {
        await this.disk();
        return {total: this.total, free: this.free};
    }

    async rename(path, newPath)
    {
        await this.open(path);
        await this.open(newPath);
        MemoryShare.prototype.rename.call(this, path, newPath);
    }
}

//
// DiskShare's other functions read the directories (and if they need it, the file data) that the path names first.
//
for (let name of ["list", "stat", "read", "write", "truncate", "create", "mkdir", "rmdir", "unlink", "setTime", "setAttr"]) {
    let data = ["read", "write", "truncate"].includes(name);
    DiskShare.prototype[name] = async function(path, ...args) {
        await this.open(path, data);
        return MemoryShare.prototype[name].call(this, path, ...args);
    };
}

/**
 * MountShare
 *
 * A share whose root has a directory for each of several other shares (eg, DiskShares, so a share can have several
 * disk images, each of which is loaded only when its directory is used), which get the rest of each path.  The root
 * itself can't be changed, nor can a file be renamed from one of the shares to another.
 */
export class MountShare {
    constructor(shares, total = 16 * 1024 * 1024)
    {
        this.shares = new Map(Object.entries(shares).map(([name, share]) => [name.toUpperCase(), share]));
        this.mtime = new Date();
        this.total = total;
    }

    /**
     * mount(path)
     *
     * @this {MountShare}
     * @param {Array.<string>} path (of something in one of the shares, not the root or one of its directories)
     * @returns {Object} (that share)
     */
    mount(path)
    {
        let share = path.length > 1 && this.shares.get(path[0]);
        if (!share) readOnly();
        return share;
    }

    list(path)
    {
        if (!path.length) return Array.from(this.shares.keys(), (name) => this.entry(name));
        let share = this.shares.get(path[0]);
        return share? share.list(path.slice(1)) : null;
    }

    async stat(path)
    {
        if (!path.length) return this.entry("");
        let share = this.shares.get(path[0]);
        if (!share) return null;
        if (path.length == 1) return this.entry(path[0]);
        return share.stat(path.slice(1));
    }

    entry(name)
    {
        return {name, dir: true, size: 0, mtime: this.mtime, attr: 0};
    }

    rename(path, newPath)
    {
        let share = this.mount(path);
        if (share !== this.mount(newPath)) readOnly();
        return share.rename(path.slice(1), newPath.slice(1));
    }

    /**
     * space()
     *
     * @this {MountShare}
     * @returns {Object} (the size given for the share, which is all free, since the shares' own sizes aren't known
     * until their files are loaded)
     */
    space()
    {
        return {total: this.total, free: this.total};
    }
}

//
// MountShare's other functions are those of the share that the path names.
//
for (let name of ["read", "write", "truncate", "create", "mkdir", "rmdir", "unlink", "setTime", "setAttr"]) {
    MountShare.prototype[name] = function(path, ...args) {
        return this.mount(path)[name](path.slice(1), ...args);
    };
}
