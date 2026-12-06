/**
 * @fileoverview FTP server for BASIC-DOS's network gateway (see net-gateway.js), whose files are a web site's
 * @copyright © 2026 Jeff Parsons
 * @license MIT <https://www.pcjs.org/LICENSE.txt>
 *
 * The gateway's FTP server (TCP port 21 on an address of its own, FTP_IP in net-gateway.js, which only FTP_HOST, eg,
 * ftp.bitsavers.org, resolves to) is a read-only, anonymous FTP view of a web site whose directories are Apache index pages: FTP_SITE (eg,
 * https://bitsavers.org/) is its root directory, a directory's entries are its index page's links, and a file's
 * bytes are read with HTTP Range requests, CHUNK bytes at a time, as the PC reads them.  A web page reads them
 * through a proxy (eg, WAYBACK_PROXY in net-gateway.js; see tools/cdproxy/worker.js), since bitsavers.org doesn't
 * have CORS headers.
 *
 * A data connection is either passive (PASV or EPSV: the PC connects to a port that the server chooses) or active
 * (PORT or EPRT: the server connects from port 20 to a port that the PC chooses, as most DOS clients ask for).
 * Names are found without regard to case (eg, "CD /BITS/IBM") when they aren't found as given.  Sizes in a LIST
 * are what the index page shows (eg, "30M"), so they're approximate for files of 1K or more; SIZE and RETR get a
 * file's exact size.
 *
 * Every listing that the server reads is kept (up to LISTINGS of them), and nothing is read until the PC asks for
 * it, since bitsavers.org is a volunteer project whose bandwidth is precious.
 */

export const FTP_HOST = "ftp.bitsavers.org";
export const FTP_SITE = "https://bitsavers.org/";

const AGENT = "BASIC-DOS-gateway/1.0 (+https://basicdos.com)";
const CHUNK = 256 * 1024;               // bytes per Range request (the proxy allows up to 1Mb)
const LOW = 64 * 1024;                  // unsent bytes below which the next chunk is requested
const LISTINGS = 64;                    // listings kept (see FTPSession.listing)
const PASV_FIRST = 40000, PASV_PORTS = 1000;
const PORT_DATA = 20;                   // our port for active data connections
const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
const PUBLIC = ["USER", "PASS", "QUIT", "SYST", "FEAT", "HELP", "NOOP"];
const WRITES = ["STOR", "STOU", "APPE", "DELE", "MKD", "XMKD", "RMD", "XRMD", "RNFR", "RNTO"];

/**
 * getRemote(url, [start], [end], [proxy])
 *
 * Gets a URL, or with start and end, those bytes of it (a Range request).
 *
 * @param {string} url
 * @param {number} [start]
 * @param {number} [end]
 * @param {string} [proxy] (eg, WAYBACK_PROXY in net-gateway.js)
 * @returns {Promise.<Object>} ({status, body, size}, where size is the whole file's, from a 206's Content-Range)
 */
export async function getRemote(url, start = -1, end = -1, proxy = "")
{
    let headers = {};
    if (start >= 0) headers['Range'] = "bytes=" + start + "-" + end;
    if (!proxy) headers['User-Agent'] = AGENT;
    let response = await fetch(proxy? proxy + encodeURIComponent(url) : url, {headers});
    let body = new Uint8Array(await response.arrayBuffer());
    let range = (response.headers.get("Content-Range") || "").match(/\/(\d+)$/);
    return {status: response.status, body, size: range? +range[1] : body.length};
}

/**
 * parseListing(html)
 *
 * Returns the entries of a directory's index page: each relative link (not one to a parent, or with a query) is
 * an entry, which is a directory if it ends with "/", and the rest of its line has its date and size, if any
 * (as Apache's index pages have them, eg, "2023-07-03 16:35" and "30M").
 *
 * @param {string} html
 * @returns {Array.<Object>} ({name, dir, size, date}, where date is [year, month, day, hour, minute] or null)
 */
export function parseListing(html)
{
    let entries = [], names = new Set();
    let re = /<a\s+href="([^"]*)"/gi, match;
    while ((match = re.exec(html))) {
        let href = match[1].replace(/&amp;/g, "&").replace(/^\.\//, "");
        if (!href || /^([a-z]+:|[\/?#]|\.\.)/i.test(href) || href.slice(0, -1).includes("/")) continue;
        let dir = href.endsWith("/"), name;
        try {
            name = decodeURIComponent(dir? href.slice(0, -1) : href);
        } catch (err) {
            continue;
        }
        if (!name || names.has(name)) continue;
        names.add(name);
        let end = html.indexOf("\n", re.lastIndex);
        let rest = html.slice(re.lastIndex, end < 0? html.length : end);
        let date = rest.match(/(\d{4})-(\d\d)-(\d\d) (\d\d):(\d\d)/);
        let size = rest.match(/([\d.]+)([KMGT]?)\s*<\/td>\s*<\/tr>/i);
        entries.push({
            name, dir,
            size: size && !dir? Math.round(+size[1] * Math.pow(1024, " KMGT".indexOf(size[2].toUpperCase() || " "))) : 0,
            date: date? date.slice(1).map((n) => +n) : null
        });
    }
    return entries;
}

/**
 * FTPSession
 *
 * One control connection's session.  The gateway gives it the connection's data (see receive()), and tells it
 * when the connection ends (see close()); the session sends its replies on the connection, and its data on a
 * passive data connection, which the gateway accepts for it (see accept()).
 */
export class FTPSession {
    /**
     * constructor(gateway, conn)
     *
     * @this {FTPSession}
     * @param {NetGateway} gateway (whose getFile, ftpSite, ftpHost, listings, and passive the session uses)
     * @param {Object} conn
     */
    constructor(gateway, conn)
    {
        this.gateway = gateway;
        this.conn = conn;
        this.cwd = "/";
        this.loggedIn = false;
        this.type = "A";
        this.rest = 0;
        this.pasvPort = 0;
        this.active = null;             // the PC's address and port for an active data connection (see PORT)
        this.data = null;               // the passive data connection, once the PC connects
        this.xfer = null;               // the transfer in progress, if any (see startXfer)
        this.line = [];
        this.iac = 0;
        this.queue = [];
        this.busy = false;
        this.reply(220, this.gateway.ftpHost + ": " + this.gateway.ftpSite + ", through the BASIC-DOS gateway\n" +
            "It's a volunteer project: please download only what you need.\nReady.");
    }

    /**
     * receive(data)
     *
     * Collects the control connection's bytes into command lines (dropping Telnet commands, eg, IAC IP before ABOR),
     * and processes them one at a time.
     *
     * @this {FTPSession}
     * @param {Uint8Array} data
     */
    receive(data)
    {
        for (let b of data) {
            if (this.iac) {
                this.iac = (this.iac == 1 && b >= 251 && b <= 254)? 2 : 0;
                continue;
            }
            if (b == 255) {
                this.iac = 1;
            } else if (b == 10) {
                this.queue.push(String.fromCharCode(...this.line).replace(/\r$/, ""));
                this.line = [];
            } else if (this.line.length < 512) {
                this.line.push(b);
            }
        }
        this.next();
    }

    /**
     * next()
     *
     * @this {FTPSession}
     */
    next()
    {
        if (this.busy || !this.queue.length || !this.conn) return;
        let line = this.queue.shift(), session = this;
        this.busy = true;
        this.command(line).catch(function(err) {
            session.gateway.trace("FTP error: " + err.message);
            session.reply(451, "Unable to read from " + session.gateway.ftpSite);
        }).finally(function() {
            session.busy = false;
            session.next();
        });
    }

    /**
     * reply(code, text)
     *
     * @this {FTPSession}
     * @param {number} code
     * @param {string} text (more than one line is a multiline reply)
     */
    reply(code, text)
    {
        if (!this.conn) return;
        let lines = text.split("\n");
        let s = lines.map((line, i) => code + (i < lines.length - 1? "-" : " ") + line + "\r\n").join("");
        this.send(this.conn, s);
        this.gateway.pump(this.conn);
    }

    /**
     * send(conn, s)
     *
     * @this {FTPSession}
     * @param {Object} conn
     * @param {string} s (any character that isn't Latin-1 is sent as "?")
     */
    send(conn, s)
    {
        for (let i = 0; i < s.length; i++) {
            let c = s.charCodeAt(i);
            conn.out.push(c < 256? c : 0x3f);
        }
    }

    /**
     * command(line)
     *
     * @this {FTPSession}
     * @param {string} line
     */
    async command(line)
    {
        let match = line.match(/^\s*(\S+)\s?(.*)$/);
        if (!match) return;
        let verb = match[1].toUpperCase(), arg = match[2].trim();
        this.gateway.trace("FTP " + (verb == "PASS"? "PASS ..." : line));
        let rest = this.rest;
        if (verb == "RETR" || verb == "LIST" || verb == "NLST") this.rest = 0;
        if (!this.loggedIn && !PUBLIC.includes(verb)) {
            this.reply(530, "Please login with USER and PASS.");
            return;
        }
        if (WRITES.includes(verb)) {
            this.reply(550, "Permission denied.");
            return;
        }
        let path, entry;
        switch (verb) {
        case "USER":
            this.loggedIn = false;
            this.reply(331, "Guest login ok, send your e-mail address as password.");
            break;
        case "PASS":
            this.loggedIn = true;
            this.reply(230, "Guest login ok, access restrictions apply.");
            break;
        case "ACCT":
            this.reply(202, "ACCT command not needed.");
            break;
        case "QUIT":
            this.reply(221, "Goodbye.");
            this.closeData();
            this.conn.finQueued = true;
            this.gateway.pump(this.conn);
            this.close();
            break;
        case "NOOP":
            this.reply(200, "NOOP command successful.");
            break;
        case "SYST":
            this.reply(215, "UNIX Type: L8");
            break;
        case "FEAT":
            this.reply(211, "Features:\n EPRT\n EPSV\n MDTM\n PASV\n REST STREAM\n SIZE\nEnd");
            break;
        case "HELP":
            this.reply(214, "The following commands are recognized:\n" +
                " ABOR ACCT CDUP CWD  EPRT EPSV FEAT HELP LIST MDTM MODE NLST NOOP PASS\n" +
                " PASV PORT PWD  QUIT REST RETR SIZE STRU SYST TYPE USER XCUP XCWD XPWD\n" +
                "Help OK.");
            break;
        case "TYPE":
            match = arg.toUpperCase().match(/^(A|A N|I|L 8)$/);
            if (!match) {
                this.reply(504, "Type " + arg + " not implemented.");
                break;
            }
            this.type = match[1][0] == "A"? "A" : "I";
            this.reply(200, "Type set to " + this.type + ".");
            break;
        case "MODE":
        case "STRU":
            if (arg.toUpperCase() != (verb == "MODE"? "S" : "F")) {
                this.reply(504, verb + " " + arg + " not implemented.");
                break;
            }
            this.reply(200, verb + " set to " + arg.toUpperCase() + ".");
            break;
        case "PWD":
        case "XPWD":
            this.reply(257, '"' + this.cwd.replace(/"/g, '""') + '" is the current directory.');
            break;
        case "CDUP":
        case "XCUP":
            arg = "..";
            /* falls through */
        case "CWD":
        case "XCWD":
            entry = await this.locate(this.resolve(arg || "/"));
            if (!entry || !entry.dir) {
                this.reply(550, arg + ": No such directory.");
                break;
            }
            this.cwd = entry.path;
            this.reply(250, "CWD command successful.");
            break;
        case "PASV":
        case "EPSV":
            if (verb == "EPSV" && arg.toUpperCase() == "ALL") {
                this.reply(200, "EPSV ALL command successful.");
                break;
            }
            this.openPassive();
            if (verb == "EPSV") {
                this.reply(229, "Entering Extended Passive Mode (|||" + this.pasvPort + "|)");
            } else {
                let a = this.conn.dst.concat([this.pasvPort >> 8, this.pasvPort & 0xff]);
                this.reply(227, "Entering Passive Mode (" + a.join(",") + ").");
            }
            break;
        case "PORT":
        case "EPRT":
            match = verb == "PORT"? arg.match(/^(\d+),(\d+),(\d+),(\d+),(\d+),(\d+)$/) :
                arg.match(/^(.)1\1(\d+)\.(\d+)\.(\d+)\.(\d+)\1(\d+)\1$/);
            if (match && verb == "EPRT") match = match.slice(1);
            let n = match? match.slice(1).map(Number) : [];
            let port = verb == "PORT"? n[4] * 256 + n[5] : n[4];
            /**
             * The address must be the PC's own (the only one on the network), and the port a valid one.
             */
            if (!match || n.slice(0, 4).join(".") != this.conn.src.join(".") || !(port > 0 && port < 65536)) {
                this.reply(501, "Illegal " + verb + " command.");
                break;
            }
            this.closeData();
            this.active = {ip: n.slice(0, 4), port};
            this.reply(200, verb + " command successful.");
            break;
        case "LIST":
        case "NLST":
            await this.list(arg, verb == "NLST");
            break;
        case "RETR":
            await this.retrieve(arg, rest);
            break;
        case "SIZE":
        case "MDTM":
            path = this.resolve(arg);
            entry = await this.locate(path);
            if (!entry || entry.dir) {
                this.reply(550, arg + ": " + (entry? "Not a plain file." : "No such file or directory."));
                break;
            }
            if (verb == "MDTM") {
                let d = entry.date || [1970, 1, 1, 0, 0];
                this.reply(213, d[0] + d.slice(1).map((n) => String(n).padStart(2, "0")).join("") + "00");
                break;
            }
            let file = await this.gateway.getFile(this.url(entry.path), 0, 0);
            if (file.status != 206) throw new Error("status " + file.status);
            this.reply(213, String(file.size));
            break;
        case "REST":
            if (!/^\d+$/.test(arg)) {
                this.reply(501, "REST requires a byte count.");
                break;
            }
            this.rest = +arg;
            this.reply(350, "Restarting at " + arg + ". Send RETR to initiate transfer.");
            break;
        case "ABOR":
            this.closeData();
            this.reply(226, "ABOR command successful.");
            break;
        default:
            this.reply(500, "'" + verb + "': command not understood.");
            break;
        }
    }

    /**
     * resolve(arg)
     *
     * @this {FTPSession}
     * @param {string} arg (a path, absolute or relative to the current directory)
     * @returns {string} (an absolute path, eg, "/bits/IBM")
     */
    resolve(arg)
    {
        let parts = arg.startsWith("/")? [] : this.cwd.split("/").filter(Boolean);
        for (let part of arg.split("/")) {
            if (!part || part == ".") continue;
            if (part == "..") parts.pop(); else parts.push(part);
        }
        return "/" + parts.join("/");
    }

    /**
     * url(path, [dir])
     *
     * @this {FTPSession}
     * @param {string} path
     * @param {boolean} [dir] (true for a directory, whose URL ends with "/")
     * @returns {string}
     */
    url(path, dir = false)
    {
        let parts = path.split("/").filter(Boolean);
        return this.gateway.ftpSite + parts.map(encodeURIComponent).join("/") + (dir && parts.length? "/" : "");
    }

    /**
     * listing(path)
     *
     * Gets a directory's entries (from the gateway's listings, if it has already read them).
     *
     * @this {FTPSession}
     * @param {string} path
     * @returns {Promise.<Array|null>} (null if there's no such directory)
     */
    listing(path)
    {
        let url = this.url(path, true), listings = this.gateway.listings;
        let promise = listings.get(url);
        if (promise) {
            listings.delete(url);
        } else {
            promise = this.gateway.getFile(url).then(function(page) {
                if (page.status == 404) return null;
                if (page.status != 200) throw new Error("status " + page.status);
                return parseListing(new TextDecoder("latin1").decode(page.body));
            });
            promise.catch(() => listings.delete(url));
            if (listings.size >= LISTINGS) listings.delete(listings.keys().next().value);
        }
        listings.set(url, promise);
        return promise;
    }

    /**
     * locate(path)
     *
     * Finds a path's entry, and if a name isn't found as given, one that differs only in case.
     *
     * @this {FTPSession}
     * @param {string} path (absolute)
     * @returns {Promise.<Object|null>} ({path, name, dir, size, date}, with the path's actual names)
     */
    async locate(path)
    {
        if (path == "/") return {path, name: "", dir: true, size: 0, date: null};
        let i = path.lastIndexOf("/"), parent = path.slice(0, i) || "/", name = path.slice(i + 1);
        let entries = await this.listing(parent);
        if (!entries) {
            let p = await this.locate(parent);
            if (!p || !p.dir || p.path == parent) return null;
            parent = p.path;
            entries = await this.listing(parent);
            if (!entries) return null;
        }
        let entry = entries.find((e) => e.name == name) ||
            entries.find((e) => e.name.toLowerCase() == name.toLowerCase());
        return entry? Object.assign({path: (parent == "/"? "" : parent) + "/" + entry.name}, entry) : null;
    }

    /**
     * list(arg, names)
     *
     * LIST (in "ls -l" form) or NLST (names only) a directory, a file, or the names in a directory that match
     * a pattern (with * and ?); options (eg, "-l") are ignored.
     *
     * @this {FTPSession}
     * @param {string} arg
     * @param {boolean} names
     */
    async list(arg, names)
    {
        if (!this.ready()) return;
        let spec = arg.split(/\s+/).filter((s) => s && s[0] != "-").join(" ");
        let path = this.resolve(spec), pattern = null, prefix = "";
        if (/[*?]/.test(spec)) {
            let i = path.lastIndexOf("/");
            pattern = new RegExp("^" + path.slice(i + 1).replace(/[.+^${}()|[\]\\]/g, "\\$&")
                .replace(/\*/g, ".*").replace(/\?/g, ".") + "$", "i");
            path = path.slice(0, i) || "/";
            i = spec.lastIndexOf("/");
            if (i >= 0) prefix = spec.slice(0, i + 1);
        }
        let entry = await this.locate(path), entries;
        if (entry && entry.dir) {
            entries = await this.listing(entry.path);
            if (entries && pattern) entries = entries.filter((e) => pattern.test(e.name));
        } else if (entry && !pattern) {
            entries = [entry];
        }
        if (!entries) {
            this.reply(550, spec + ": No such file or directory.");
            return;
        }
        let text = entries.map((e) => (names? prefix + e.name : FTPSession.lsLine(e)) + "\r\n").join("");
        let bytes = Array.from(text, (c) => c.charCodeAt(0) < 256? c.charCodeAt(0) : 0x3f), sent = false;
        this.startXfer("Opening ASCII mode data connection for file list.", async function() {
            if (sent) return null;
            sent = true;
            return bytes;
        });
    }

    /**
     * lsLine(e)
     *
     * @param {Object} e
     * @returns {string} (eg, "-rw-r--r--   1 ftp      ftp        31457280 Jul  3  2023 Graphics.zip")
     */
    static lsLine(e)
    {
        let d = e.date || [1970, 1, 1, 0, 0];
        return (e.dir? "drwxr-xr-x" : "-rw-r--r--") + "   1 ftp      ftp      " + String(e.size).padStart(10) + " " +
            MONTHS[d[1] - 1] + " " + String(d[2]).padStart(2) + "  " + d[0] + " " + e.name;
    }

    /**
     * retrieve(arg, rest)
     *
     * RETR a file, starting at rest (from REST), CHUNK bytes at a time; in ASCII mode (TYPE A), each LF that
     * doesn't follow a CR becomes CR LF.
     *
     * @this {FTPSession}
     * @param {string} arg
     * @param {number} rest
     */
    async retrieve(arg, rest)
    {
        if (!this.ready()) return;
        let entry = await this.locate(this.resolve(arg));
        if (!entry || entry.dir) {
            this.reply(550, arg + ": " + (entry? "Not a plain file." : "No such file or directory."));
            return;
        }
        let url = this.url(entry.path), gateway = this.gateway;
        let file = await gateway.getFile(url, rest, rest + CHUNK - 1);
        if (file.status != 206) throw new Error("status " + file.status);
        let size = file.size, offset = rest, ascii = this.type == "A", cr = false;
        this.startXfer("Opening " + (ascii? "ASCII" : "BINARY") + " mode data connection for " + entry.name +
            " (" + size + " bytes).", async function() {
            if (!file) {
                if (offset >= size) return null;
                file = await gateway.getFile(url, offset, Math.min(offset + CHUNK, size) - 1);
                if (file.status != 206) throw new Error("status " + file.status);
            }
            let body = file.body;
            file = null;
            if (!body.length) return null;
            offset += body.length;
            if (!ascii) return body;
            let bytes = [];
            for (let b of body) {
                if (b == 10 && !cr) bytes.push(13);
                bytes.push(b);
                cr = (b == 13);
            }
            return bytes;
        });
    }

    /**
     * ready()
     *
     * @this {FTPSession}
     * @returns {boolean} (true if a transfer can start: there's a data port or connection, and no transfer)
     */
    ready()
    {
        if (this.data && this.data.finQueued) this.data = null;
        if (!this.pasvPort && !this.data && !this.active) {
            this.reply(425, "Use PORT or PASV first.");
            return false;
        }
        if (this.xfer) {
            this.reply(450, "A transfer is in progress.");
            return false;
        }
        return true;
    }

    /**
     * openPassive()
     *
     * Ends any data connection, and chooses a port for the next one.
     *
     * @this {FTPSession}
     */
    openPassive()
    {
        this.closeData();
        this.active = null;
        let passive = this.gateway.passive;
        let port = this.gateway.nextPort || PASV_FIRST;
        while (passive.has(port)) port = PASV_FIRST + (port + 1 - PASV_FIRST) % PASV_PORTS;
        this.gateway.nextPort = PASV_FIRST + (port + 1 - PASV_FIRST) % PASV_PORTS;
        passive.set(port, this);
        this.pasvPort = port;
    }

    /**
     * accept(conn)
     *
     * The gateway calls this when the PC connects to our passive port, and we call it when we connect to the PC's
     * active port.
     *
     * @this {FTPSession}
     * @param {Object} conn
     */
    accept(conn)
    {
        this.gateway.passive.delete(this.pasvPort);
        this.pasvPort = 0;
        this.data = conn;
        let session = this;
        conn.refill = () => session.refill();
        conn.onClose = (why) => session.dataClosed(conn, why);
        if (this.xfer) this.refill();
    }

    /**
     * startXfer(text, next)
     *
     * Sends a 150 reply, and then the data that next() returns (a Promise for an Array or Uint8Array of bytes, or
     * null at the end) on the data connection, as it has room for them; the transfer ends when the PC acknowledges
     * our FIN (see dataClosed).
     *
     * @this {FTPSession}
     * @param {string} text
     * @param {function()} next
     */
    startXfer(text, next)
    {
        this.xfer = {next, fetching: false, done: false, failed: false};
        this.reply(150, text);
        if (!this.data && this.active) {
            this.accept(this.gateway.connect(this.active.ip, this.active.port, this.conn.dst, PORT_DATA));
            this.active = null;
        }
        this.refill();
    }

    /**
     * refill()
     *
     * The gateway calls this after it sends data, and if fewer than LOW bytes are waiting to be sent, we get more.
     *
     * @this {FTPSession}
     */
    refill()
    {
        let x = this.xfer, conn = this.data, session = this;
        if (!x || !conn || x.fetching || x.done || conn.out.length - conn.nxt >= LOW) return;
        x.fetching = true;
        x.next().then(function(bytes) {
            x.fetching = false;
            if (session.xfer !== x) return;
            if (bytes) {
                for (let i = 0; i < bytes.length; i++) conn.out.push(bytes[i]);
            } else {
                x.done = true;
                conn.finQueued = true;
            }
            session.gateway.pump(conn);
        }, function(err) {
            session.gateway.trace("FTP error: " + err.message);
            x.fetching = false;
            x.done = x.failed = true;
            conn.finQueued = true;
            session.gateway.pump(conn);
        });
    }

    /**
     * dataClosed(conn, why)
     *
     * The gateway calls this when the PC acknowledges our FIN on the data connection ("acked"), and when the
     * connection ends (eg, "closed", "reset", or "timed out"); the first time, it ends the transfer, if any.
     *
     * @this {FTPSession}
     * @param {Object} conn
     * @param {string} why
     */
    dataClosed(conn, why)
    {
        if (why != "acked" && this.data === conn) this.data = null;
        let x = this.xfer;
        if (!x || x.fetching && why == "acked") return;
        this.xfer = null;
        if (!conn.synAcked) {
            this.reply(425, "Unable to open data connection.");
        } else if (x.failed) {
            this.reply(451, "Transfer aborted: unable to read from " + this.gateway.ftpSite);
        } else if (x.done && conn.finSent && (why == "acked" || why == "closed")) {
            this.reply(226, "Transfer complete.");
        } else {
            this.reply(426, "Connection closed; transfer aborted.");
        }
    }

    /**
     * closeData()
     *
     * Ends the passive port and data connection, if any (and so, any transfer).
     *
     * @this {FTPSession}
     */
    closeData()
    {
        if (this.pasvPort) {
            this.gateway.passive.delete(this.pasvPort);
            this.pasvPort = 0;
        }
        if (this.data) this.gateway.abort(this.data);
    }

    /**
     * close()
     *
     * The gateway calls this when the control connection ends.
     *
     * @this {FTPSession}
     */
    close()
    {
        this.closeData();
        this.xfer = null;
        this.queue = [];
        this.conn = null;
    }
}
