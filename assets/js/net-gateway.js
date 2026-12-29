/**
 * @fileoverview TCP/IP gateway for BASIC-DOS's TCP driver, shared by tools/net/gateway.js (Node) and web pages
 * @copyright © 2026 Jeff Parsons
 * @license MIT <https://www.pcjs.org/LICENSE.txt>
 *
 * A NetGateway is the other end of the serial line that BASIC-DOS's TCP driver (TCP.SYS) uses: it reads
 * the driver's SLIP frames (RFC 1055) and answers them as a tiny network would, with:
 *
 *      SERVER_IP (10.0.2.2)    a web server (TCP port 80) whose pages come from getPage(), an echo server
 *                              (TCP port 7, which tests use), ping (ICMP echo), and with the shares option, an SMB
 *                              file server (TCP port 445, and in NetBIOS sessions, port 139; see net-smb.js),
 *                              whose NetBIOS name (eg, BASICDOS) it answers broadcast queries for (UDP port 137),
 *                              and with the pipes option, a pipe server (TCP port 5150; see PipeHub)
 *      DNS_IP (10.0.2.3)       a name server (UDP port 53) that resolves each of the gateway's host names
 *                              (eg, basicdos.com) to SERVER_IP, and with web mapping, every other name, too
 *                              (otherwise, any other name gets "no such name"), except ftpHost (see FTP_IP)
 *      FTP_IP (10.0.2.4)       with the getFile option, an FTP server (TCP port 21) whose files are a web
 *                              site's (see net-ftp.js), and ping; only ftpHost resolves to it, so that no
 *                              other name reaches the FTP server
 *
 * It's a "fake" network whose only web server serves the pages of one site, which in Node are files in a directory
 * (see tools/net/gateway.js) and on a web page are the site's own pages (see connectPage).  With web mapping (the
 * getWeb option), a request whose Host header names any other host gets that host's page as the Internet Archive's
 * Wayback Machine captured it (see getWayback): the capture nearest the request's Accept-Datetime header (RFC 7089),
 * or the gateway's era if there's no such header, so the PC can browse the web as it was (except for archive.org's
 * own files; see getDownload).  Without web mapping, the host name in an HTTP request is ignored.
 *
 * The serial port's bytes go to receive(), and the gateway's frames go to the send() function given to the
 * constructor.  The serial line itself never loses bytes in PCjs (its UART holds each byte until the driver
 * reads it), so retransmission exists only to keep a stalled connection (eg, a zero window) moving.
 *
 * With the ethernet option, the frames are Ethernet frames instead (from an NE2000; see connectNIC), whose IP
 * packets go to and from GATEWAY_MAC; the gateway answers ARP requests for its addresses, and DHCP requests (giving
 * the PC PC_IP, with SERVER_IP as its gateway and DNS_IP as its name server), and sends to the address that the
 * PC's frames come from.  Ethernet frames go to receiveFrame() and to the sendFrame() function given to
 * the constructor, if any; otherwise, they're SLIP-encoded, too (as tools/net/gateway.js --ethernet does, since a
 * pipe has no frames of its own).
 *
 * A page's machines can use a gateway outside the page instead (tools/net/gateway.js --ws, whose shares can be
 * directories of the computer it's running on), through a WebSocket (see RemoteGateway).
 */

import { connectLine } from "./serial-line.js";
import { FTPSession, FTP_HOST, FTP_SITE, getRemote } from "./net-ftp.js";
import { BrowserShare, DiskShare, MountShare, SMBSession, NETBIOS_PORT, SMB_PORT, isServerName } from "./net-smb.js";

export const SERVER_IP = [10, 0, 2, 2];
export const DNS_IP = [10, 0, 2, 3];
export const PC_IP = [10, 0, 2, 15];    // the address that DHCP gives the PC (TCP.SYS's default, too)
export const FTP_IP = [10, 0, 2, 4];
const BROADCAST_IP = [10, 0, 2, 255];
export const HOSTS = ["basicdos.com", "www.basicdos.com"];
export const NET_NUMBER = "555-0100";   // the gateway's number on a modem (see connectPage and TCP.SYS)
export const GATEWAY_MAC = [0x02, 0x50, 0x43, 0x4A, 0x00, 0x02];    // a locally administered Ethernet address
export const ERA = "1998";              // the default time of web mapping's captures (a Wayback timestamp)
export const WAYBACK_PROXY = "https://cdproxy.basicdos.workers.dev/?url=";   // a CORS proxy for web and FTP pages

const SLIP_END = 0xC0, SLIP_ESC = 0xDB, SLIP_ESC_END = 0xDC, SLIP_ESC_ESC = 0xDD;
const MTU = 576;                        // maximum IP packet that either end sends
const MSS = MTU - 40;                   // maximum TCP segment data (536, the default MSS)
const PROTO_ICMP = 1, PROTO_TCP = 6, PROTO_UDP = 17;
const ETH_IP = 0x0800, ETH_ARP = 0x0806, ETH_MAX = 1514;
const BROADCAST_MAC = [0xff, 0xff, 0xff, 0xff, 0xff, 0xff];
const FIN = 0x01, SYN = 0x02, RST = 0x04, PSH = 0x08, ACK = 0x10;
const RTO = 1000;                       // initial retransmission timeout (ms)
const RTO_MAX = 8000;
const TRIES = 8;                        // retransmissions before a connection is dropped
const PORT_ECHO = 7, PORT_FTP = 21, PORT_HTTP = 80, PORT_DNS = 53, PORT_NBNS = 137;
const TYPE_A = 1, TYPE_NB = 32;         // DNS query types: a host name's address, and a NetBIOS name's
export const PIPE_PORT = 5150;          // the pipe server's port (see PipeHub)
const PIPE_NAME_MAX = 80;               // longest pipe name (its first line)
const PIPE_MSG_MAX = 127;               // longest message (as for BASIC-DOS's named pipes; see pipedev.asm)
const PIPE_BACKLOG = 64 * 1024;         // unsent bytes past which a connection misses a pipe's messages
const TRIM = 64 * 1024;                 // acknowledged bytes that a connection's out array drops at a time

const DOWNLOAD = /^https?:\/\/(www\.)?archive\.org\/download\/[^\/?#]+\/[^?#]*[^\/?#]$/i;    // see getDownload
const DOWNLOAD_CHUNK = 1024 * 1024;     // bytes per Range request (the most that the proxy allows)
const DOWNLOAD_MAX = 16 * 1024 * 1024;  // the largest file, since the gateway holds all of it in memory

const STATUS = {
    200: "OK", 400: "Bad Request", 403: "Forbidden", 404: "Not Found", 429: "Too Many Requests",
    500: "Internal Server Error", 501: "Not Implemented", 502: "Bad Gateway"
};

/**
 * seqAdd(a, n) and seqDiff(a, b) do TCP sequence number arithmetic (mod 2^32).
 */
const seqAdd = (a, n) => (a + n) >>> 0;
const seqDiff = (a, b) => (a - b) | 0;

/**
 * checksum(bytes, start, end, sum)
 *
 * @param {Uint8Array|Array.<number>} bytes
 * @param {number} start
 * @param {number} end
 * @param {number} [sum] (a partial sum, eg, of a TCP pseudo-header)
 * @returns {number} (the 16-bit ones' complement of the ones' complement sum)
 */
function checksum(bytes, start, end, sum = 0)
{
    for (let i = start; i < end; i += 2) {
        sum += (bytes[i] << 8) | (i + 1 < end? bytes[i + 1] : 0);
    }
    while (sum > 0xffff) sum = (sum & 0xffff) + (sum >>> 16);
    return ~sum & 0xffff;
}

/**
 * pseudoSum(src, dst, proto, length)
 *
 * @param {Array.<number>} src
 * @param {Array.<number>} dst
 * @param {number} proto
 * @param {number} length
 * @returns {number} (the sum of a TCP or UDP pseudo-header)
 */
function pseudoSum(src, dst, proto, length)
{
    return ((src[0] << 8) | src[1]) + ((src[2] << 8) | src[3]) + ((dst[0] << 8) | dst[1]) + ((dst[2] << 8) | dst[3]) + proto + length;
}

const get16 = (b, i) => (b[i] << 8) | b[i + 1];

/**
 * getMSS(seg, off)
 *
 * @param {Uint8Array} seg (a TCP segment)
 * @param {number} off (the offset of its data, after its options)
 * @returns {number} (the smaller of MSS and the segment's MSS option, if any)
 */
function getMSS(seg, off)
{
    let mss = MSS;
    for (let i = 20; i < off;) {
        let kind = seg[i];
        if (kind == 0) break;
        if (kind == 1) { i++; continue; }
        if (i + 1 >= off || seg[i + 1] < 2) break;
        if (kind == 2 && seg[i + 1] == 4) mss = Math.min(mss, (seg[i + 2] << 8) | seg[i + 3]);
        i += seg[i + 1];
    }
    return mss;
}
const get32 = (b, i) => ((b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]) >>> 0;
const put16 = (b, i, v) => { b[i] = (v >> 8) & 0xff; b[i + 1] = v & 0xff; };
const put32 = (b, i, v) => { put16(b, i, v >>> 16); put16(b, i + 2, v & 0xffff); };
const sameIP = (b, i, ip) => b[i] == ip[0] && b[i + 1] == ip[1] && b[i + 2] == ip[2] && b[i + 3] == ip[3];

export class NetGateway {
    /**
     * constructor(options)
     *
     * @this {NetGateway}
     * @param {Object} options
     *      send(bytes): sends bytes (an Array) to the serial port
     *      getPage(path, head): returns a Promise for {status, type, body} (body is a Uint8Array)
     *      hosts: the names whose pages come from getPage (default HOSTS)
     *      getWeb(url, time): returns a Promise for {status, type, body, date, url}, the capture of the URL nearest
     *          the time (a Wayback timestamp; see getWayback), with its date and URL (optional; enables web mapping)
     *      era: the time of the captures that requests without an Accept-Datetime header get (default ERA)
     *      getFile(url, [start], [end]): returns a Promise for {status, body, size}, the URL's bytes (or with start
     *          and end, those bytes, and the size of the whole file; see getRemote) (optional; enables FTP)
     *      ftpSite: the URL of the FTP server's root directory (default FTP_SITE)
     *      ftpHost: the FTP server's name (default FTP_HOST)
     *      shares: the SMB server's shares (backends, by share name; see net-smb.js) (optional; enables SMB)
     *      pipes: the pipe server's pipes (a PipeHub, which gateways can share) (optional; enables pipes)
     *      log(s): logs a line (optional)
     *      ethernet: true if the frames are Ethernet frames (optional)
     *      sendFrame(frame): sends an Ethernet frame (a Uint8Array), instead of SLIP-encoding it (optional)
     */
    constructor(options)
    {
        this.send = options.send;
        this.ethernet = !!options.ethernet;
        this.sendFrame = options.sendFrame || null;
        this.pcMAC = BROADCAST_MAC;
        this.getPage = options.getPage;
        this.hosts = (options.hosts || HOSTS).map((host) => host.toLowerCase());
        this.getWeb = options.getWeb || null;
        this.era = options.era || ERA;
        this.getFile = options.getFile || null;
        this.ftpSite = options.ftpSite || FTP_SITE;
        this.ftpHost = (options.ftpHost || FTP_HOST).toLowerCase();
        this.shares = options.shares || null;
        this.pipes = options.pipes || null;
        this.listings = new Map();      // directory listings that FTP sessions have read (see FTPSession.listing)
        this.passive = new Map();       // FTP sessions waiting for passive data connections, by port
        this.nextPort = 0;
        this.log = options.log || null;
        this.frame = [];
        this.escaped = false;
        this.overflow = false;
        this.conns = new Map();
        this.ipID = 0;
    }

    /**
     * reset()
     *
     * Forgets every connection and any partial frame (eg, when a modem call begins or ends).
     *
     * @this {NetGateway}
     */
    reset()
    {
        let conns = Array.from(this.conns.values());
        this.conns.clear();
        this.passive.clear();
        for (let conn of conns) {
            this.disarm(conn);
            if (conn.ftp) conn.ftp.close();
            if (conn.smb) conn.smb.close();
            if (conn.pipe) conn.pipe.close();
        }
        this.frame = [];
        this.escaped = this.overflow = false;
    }

    /**
     * receive(bytes)
     *
     * SLIP-decodes the serial port's bytes, and processes each complete frame.
     *
     * @this {NetGateway}
     * @param {Array.<number>|Uint8Array} bytes
     */
    receive(bytes)
    {
        for (let b of bytes) {
            if (b == SLIP_END) {
                if (this.frame.length && !this.overflow) this.receiveFrame(Uint8Array.from(this.frame));
                this.frame = [];
                this.escaped = this.overflow = false;
                continue;
            }
            if (this.escaped) {
                b = (b == SLIP_ESC_END? SLIP_END : (b == SLIP_ESC_ESC? SLIP_ESC : b));
                this.escaped = false;
            } else if (b == SLIP_ESC) {
                this.escaped = true;
                continue;
            }
            if (this.frame.length < (this.ethernet? ETH_MAX : MTU)) {
                this.frame.push(b);
            } else {
                this.overflow = true;
            }
        }
    }

    /**
     * receiveFrame(f)
     *
     * Processes a frame: an IP packet, or with the ethernet option, an Ethernet frame (with an IP packet or an
     * ARP request).
     *
     * @this {NetGateway}
     * @param {Uint8Array} f
     */
    receiveFrame(f)
    {
        if (!this.ethernet) {
            this.receiveIP(f);
            return;
        }
        if (f.length < 14) return;
        let type = get16(f, 12);
        if (type == ETH_IP) {
            this.pcMAC = Array.from(f.subarray(6, 12));
            this.receiveIP(f.subarray(14));
        } else if (type == ETH_ARP) {
            this.receiveARP(f.subarray(14));
        }
    }

    /**
     * receiveARP(a)
     *
     * Answers an ARP request for any of the network's addresses (10.0.2.x) but the PC's own, with GATEWAY_MAC.
     *
     * @this {NetGateway}
     * @param {Uint8Array} a
     */
    receiveARP(a)
    {
        if (a.length < 28 || get16(a, 0) != 1 || get16(a, 2) != ETH_IP || get16(a, 6) != 1) return;
        let target = Array.from(a.subarray(24, 28));
        if (target[0] != SERVER_IP[0] || target[1] != SERVER_IP[1] || target[2] != SERVER_IP[2] || sameIP(a, 14, target)) return;
        let reply = new Uint8Array(28);
        reply.set(a.subarray(0, 6));
        put16(reply, 6, 2);
        reply.set(GATEWAY_MAC, 8);
        reply.set(target, 14);
        reply.set(a.subarray(8, 18), 18);
        this.pcMAC = Array.from(a.subarray(8, 14));
        this.outputFrame(reply, ETH_ARP);
    }

    /**
     * outputFrame(p, type)
     *
     * Sends a packet: as is (SLIP-encoded), or with the ethernet option, in an Ethernet frame (to sendFrame(), or
     * SLIP-encoded if there isn't one).
     *
     * @this {NetGateway}
     * @param {Uint8Array} p
     * @param {number} [type] (default ETH_IP)
     */
    outputFrame(p, type = ETH_IP)
    {
        if (this.ethernet) {
            let f = new Uint8Array(Math.max(p.length + 14, 60));
            f.set(this.pcMAC, 0);
            f.set(GATEWAY_MAC, 6);
            put16(f, 12, type);
            f.set(p, 14);
            if (this.sendFrame) {
                this.sendFrame(f);
                return;
            }
            p = f;
        }
        let out = [SLIP_END];
        for (let b of p) {
            if (b == SLIP_END) {
                out.push(SLIP_ESC, SLIP_ESC_END);
            } else if (b == SLIP_ESC) {
                out.push(SLIP_ESC, SLIP_ESC_ESC);
            } else {
                out.push(b);
            }
        }
        out.push(SLIP_END);
        this.send(out);
    }

    /**
     * receiveIP(p)
     *
     * @this {NetGateway}
     * @param {Uint8Array} p (an IPv4 packet)
     */
    receiveIP(p)
    {
        if (p.length < 20 || (p[0] >> 4) != 4) return;
        let hlen = (p[0] & 0x0f) * 4;
        let total = get16(p, 2);
        if (hlen < 20 || total < hlen || total > p.length || checksum(p, 0, hlen)) {
            this.trace("bad IP header");
            return;
        }
        if (get16(p, 6) & 0x3fff) {
            this.trace("IP fragment dropped");
            return;
        }
        let src = Array.from(p.subarray(12, 16)), dst = Array.from(p.subarray(16, 20));
        let data = p.subarray(hlen, total);
        let proto = p[9];
        if (proto == PROTO_ICMP) {
            this.receiveICMP(src, dst, data);
        } else if (proto == PROTO_UDP) {
            this.receiveUDP(src, dst, data);
        } else if (proto == PROTO_TCP) {
            this.receiveTCP(src, dst, data);
        }
    }

    /**
     * sendIP(src, dst, proto, data)
     *
     * @this {NetGateway}
     * @param {Array.<number>} src
     * @param {Array.<number>} dst
     * @param {number} proto
     * @param {Uint8Array} data
     */
    sendIP(src, dst, proto, data)
    {
        let p = new Uint8Array(20 + data.length);
        p[0] = 0x45;
        put16(p, 2, p.length);
        put16(p, 4, this.ipID = (this.ipID + 1) & 0xffff);
        put16(p, 6, 0x4000);            // DF (don't fragment)
        p[8] = 64;                      // TTL
        p[9] = proto;
        p.set(src, 12);
        p.set(dst, 16);
        put16(p, 10, checksum(p, 0, 20));
        p.set(data, 20);
        this.outputFrame(p);
    }

    /**
     * receiveICMP(src, dst, data)
     *
     * Answers an echo request (ping) to either of the gateway's addresses.
     *
     * @this {NetGateway}
     * @param {Array.<number>} src
     * @param {Array.<number>} dst
     * @param {Uint8Array} data
     */
    receiveICMP(src, dst, data)
    {
        if (data.length < 8 || data[0] != 8 || checksum(data, 0, data.length)) return;
        if (!sameIP(dst, 0, SERVER_IP) && !sameIP(dst, 0, DNS_IP) && !(this.getFile && sameIP(dst, 0, FTP_IP))) return;
        let reply = Uint8Array.from(data);
        reply[0] = 0;                   // echo reply
        put16(reply, 2, 0);
        put16(reply, 2, checksum(reply, 0, reply.length));
        this.sendIP(dst, src, PROTO_ICMP, reply);
    }

    /**
     * receiveUDP(src, dst, data)
     *
     * The UDP services are DNS and, with the ethernet option, DHCP (see receiveDHCP).  A standard DNS query
     * for a name's address (type A, class IN) gets FTP_IP if the name is the FTP server's (ftpHost), or
     * SERVER_IP if it's one of the gateway's hosts (or with web mapping, any other name), and "no such name"
     * otherwise.
     *
     * With shares, a query for the SMB server's NetBIOS name (eg, BASICDOS; see isServerName), which is a DNS query
     * of type NB, broadcast to port 137, gets SERVER_IP, in the format of RFC 1002 (without the question, and with 2
     * bytes of flags before the address); one for any other name gets no answer, since no one has that name.
     *
     * @this {NetGateway}
     * @param {Array.<number>} src
     * @param {Array.<number>} dst
     * @param {Uint8Array} data
     */
    receiveUDP(src, dst, data)
    {
        if (this.ethernet && data.length >= 8 && get16(data, 2) == 67) {
            this.receiveDHCP(data);
            return;
        }
        if (data.length < 8) return;
        let port = get16(data, 2);
        let netbios = !!this.shares && port == PORT_NBNS && sameIP(dst, 0, BROADCAST_IP);
        if (!netbios && (!sameIP(dst, 0, DNS_IP) || port != PORT_DNS)) return;
        let length = get16(data, 4);
        if (length < 8 + 12 || length > data.length) return;
        if (get16(data, 6) && checksum(data, 0, length, pseudoSum(src, dst, PROTO_UDP, length))) {
            this.trace("bad UDP checksum");
            return;
        }
        let q = data.subarray(8, length);
        if ((q[2] & 0x80) || get16(q, 4) != 1) return;
        let labels = [], i = 12;
        while (i < q.length && q[i]) {
            let n = q[i++];
            if (n > 63 || i + n > q.length) return;
            labels.push(String.fromCharCode(...q.subarray(i, i + n)));
            i += n;
        }
        if (i + 5 > q.length) return;
        let end = i + 5;                // end of the question (its null, type, and class)
        let name = labels.join(".").toLowerCase();
        let type = get16(q, i + 1), cls = get16(q, i + 3);
        if (netbios) {
            let found = type == TYPE_NB && cls == 1 && isServerName(name, this.hosts);
            this.trace("NetBIOS name " + name + (found? " found" : " not found"));
            if (!found) return;
            let n = end - 16;           // length of the question's name
            let a = new Uint8Array(12 + n + 16);
            a.set(q.subarray(0, 2));
            put16(a, 2, 0x8500);        // a response, authoritative, with the query's RD bit
            put16(a, 6, 1);             // ANCOUNT
            a.set(q.subarray(12, 12 + n), 12);
            put16(a, 12 + n, TYPE_NB);
            put16(a, 14 + n, 1);        // class IN
            put32(a, 16 + n, 60);       // TTL
            put16(a, 20 + n, 6);        // (and then 2 bytes of flags: a unique name)
            a.set(SERVER_IP, 24 + n);
            this.sendUDP(SERVER_IP, src, PORT_NBNS, get16(data, 0), a);
            return;
        }
        let ftp = !!this.getFile && name == this.ftpHost;
        let known = ftp || !!this.getWeb || this.hosts.includes(name);
        let found = known && type == TYPE_A && cls == 1;
        let a = new Uint8Array(end + (found? 16 : 0));
        a.set(q.subarray(0, end));
        a[2] = 0x84 | (q[2] & 0x01);    // a response, authoritative, with the query's RD bit
        a[3] = known? 0 : 3;
        put16(a, 6, found? 1 : 0);      // ANCOUNT
        put16(a, 8, 0);
        put16(a, 10, 0);
        if (found) {
            put16(a, end, 0xc00c);      // the name (a pointer to the question's)
            put16(a, end + 2, 1);       // type A
            put16(a, end + 4, 1);       // class IN
            put32(a, end + 6, 60);      // TTL
            put16(a, end + 10, 4);
            a.set(ftp? FTP_IP : SERVER_IP, end + 12);
        }
        this.trace("DNS " + name + (found? " found" : " not found"));
        this.sendUDP(dst, src, PORT_DNS, get16(data, 0), a);
    }

    /**
     * sendUDP(src, dst, sport, dport, data)
     *
     * @this {NetGateway}
     * @param {Array.<number>} src
     * @param {Array.<number>} dst
     * @param {number} sport
     * @param {number} dport
     * @param {Uint8Array} data
     */
    sendUDP(src, dst, sport, dport, data)
    {
        let u = new Uint8Array(8 + data.length);
        put16(u, 0, sport);
        put16(u, 2, dport);
        put16(u, 4, u.length);
        u.set(data, 8);
        put16(u, 6, checksum(u, 0, u.length, pseudoSum(src, dst, PROTO_UDP, u.length)) || 0xffff);
        this.sendIP(src, dst, PROTO_UDP, u);
    }

    /**
     * receiveDHCP(data)
     *
     * Answers a DHCP DISCOVER with an offer of PC_IP, and a REQUEST for PC_IP with an acknowledgment (or for
     * any other address, a refusal), from SERVER_IP, with a mask (255.255.255.0), a gateway (SERVER_IP), a name
     * server (DNS_IP), and a lease of a day, broadcast (to the PC's Ethernet address), since the PC has no
     * address yet.
     *
     * @this {NetGateway}
     * @param {Uint8Array} data (a UDP packet to port 67)
     */
    receiveDHCP(data)
    {
        let length = get16(data, 4);
        if (length < 8 + 240 || length > data.length) return;
        let b = data.subarray(8, length);
        if (b[0] != 1 || b[1] != 1 || b[2] != 6 || get32(b, 236) != 0x63825363) return;
        let type = 0, requested = null;
        for (let i = 240; i < b.length && b[i] != 255;) {
            let opt = b[i++];
            if (!opt) continue;
            let n = b[i++];
            if (opt == 53) type = b[i];
            if (opt == 50 && n == 4) requested = Array.from(b.subarray(i, i + 4));
            i += n;
        }
        let reply;
        if (type == 1) {
            reply = 2;                  // OFFER
        } else if (type == 3) {
            reply = requested && sameIP(requested, 0, PC_IP)? 5 : 6;    // ACK or NAK
        } else {
            return;
        }
        this.trace("DHCP " + (type == 1? "discover" : "request") + " -> " + (reply == 2? "offer" : (reply == 5? "ack" : "nak")));
        let r = new Uint8Array(300);
        r[0] = 2;                       // a reply
        r[1] = 1;
        r[2] = 6;
        r.set(b.subarray(4, 8), 4);     // xid
        r.set(b.subarray(10, 12), 10);  // flags
        if (reply != 6) {
            r.set(PC_IP, 16);           // yiaddr
            r.set(SERVER_IP, 20);       // siaddr
        }
        r.set(b.subarray(28, 44), 28);  // chaddr
        put32(r, 236, 0x63825363);
        let options = [53, 1, reply, 54, 4, ...SERVER_IP];
        if (reply != 6) {
            options.push(51, 4, 0, 1, 0x51, 0x80, 1, 4, 255, 255, 255, 0, 3, 4, ...SERVER_IP, 6, 4, ...DNS_IP);
        }
        options.push(255);
        r.set(options, 240);
        let dst = [255, 255, 255, 255];
        let u = new Uint8Array(8 + r.length);
        put16(u, 0, 67);
        put16(u, 2, 68);
        put16(u, 4, u.length);
        u.set(r, 8);
        put16(u, 6, checksum(u, 0, u.length, pseudoSum(SERVER_IP, dst, PROTO_UDP, u.length)) || 0xffff);
        this.sendIP(SERVER_IP, dst, PROTO_UDP, u);
    }

    /**
     * receiveTCP(src, dst, seg)
     *
     * @this {NetGateway}
     * @param {Array.<number>} src
     * @param {Array.<number>} dst
     * @param {Uint8Array} seg
     */
    receiveTCP(src, dst, seg)
    {
        if (seg.length < 20 || checksum(seg, 0, seg.length, pseudoSum(src, dst, PROTO_TCP, seg.length))) {
            this.trace("bad TCP checksum");
            return;
        }
        let sport = get16(seg, 0), dport = get16(seg, 2);
        let seq = get32(seg, 4), ack = get32(seg, 8);
        let off = (seg[12] >> 4) * 4, flags = seg[13], win = get16(seg, 14);
        if (off < 20 || off > seg.length) return;
        let data = seg.subarray(off);
        let key = src.join(".") + ":" + sport + ">" + dst.join(".") + ":" + dport;
        let conn = this.conns.get(key);
        if (flags & RST) {
            if (conn) this.drop(conn, "reset");
            return;
        }
        if (!conn) {
            if ((flags & (SYN | ACK)) != SYN) {
                this.sendReset(src, dst, sport, dport, seq, ack, flags, data.length);
                return;
            }
            let ftp = !!this.getFile && sameIP(dst, 0, FTP_IP) && (dport == PORT_FTP || this.passive.has(dport));
            let smb = !!this.shares && sameIP(dst, 0, SERVER_IP) && (dport == SMB_PORT || dport == NETBIOS_PORT);
            let pipe = !!this.pipes && sameIP(dst, 0, SERVER_IP) && dport == PIPE_PORT;
            if (!ftp && !smb && !pipe && (!sameIP(dst, 0, SERVER_IP) || dport != PORT_HTTP && dport != PORT_ECHO)) {
                this.trace("refused " + key);
                this.sendReset(src, dst, sport, dport, seq, ack, flags, data.length);
                return;
            }
            conn = this.newConn(src, dst, sport, dport, seqAdd(seq, 1));
            conn.mss = getMSS(seg, off);
            conn.peerWin = win;
            if (dport == PORT_FTP) {
                conn.ftp = new FTPSession(this, conn);
            } else if (smb) {
                conn.smb = new SMBSession(this, conn, this.shares);
            } else if (pipe) {
                conn.pipe = this.pipes.open(this, conn);
            } else if (ftp) {
                this.passive.get(dport).accept(conn);
            }
            this.sendSeg(conn, conn.iss, SYN | ACK, null, true);
            this.arm(conn);
            return;
        }
        if (!conn.synAcked) {
            if (conn.active) {                          // a connection we opened needs a SYN+ACK
                if ((flags & (SYN | ACK)) != (SYN | ACK) || ack != seqAdd(conn.iss, 1)) return;
                conn.rcvNxt = seqAdd(seq, 1);
                conn.mss = getMSS(seg, off);
                this.sendSeg(conn, seqAdd(conn.iss, 1), ACK);
            } else if ((flags & SYN) && !(flags & ACK)) {      // a retransmitted SYN
                this.sendSeg(conn, conn.iss, SYN | ACK, null, true);
                return;
            } else if (!(flags & ACK) || ack != seqAdd(conn.iss, 1)) {
                return;
            }
            conn.synAcked = true;
            conn.tries = 0;
            conn.rto = RTO;
            this.disarm(conn);
        }
        if (flags & ACK) {
            let acked = seqDiff(ack, seqAdd(conn.iss, 1 + conn.base));
            let sent = conn.nxt + (conn.finSent? 1 : 0);
            if (acked > conn.una && acked <= sent) {
                if (conn.finSent && acked == conn.out.length + 1) {
                    conn.finAcked = true;
                    acked--;
                }
                conn.una = acked;
                conn.tries = 0;
                conn.rto = RTO;
                this.disarm(conn);
                if (conn.una >= TRIM) {
                    conn.out.splice(0, conn.una);
                    conn.base += conn.una;
                    conn.nxt -= conn.una;
                    conn.una = 0;
                }
                if (conn.finAcked && conn.onClose) conn.onClose("acked");
            }
            conn.peerWin = win;
        }
        let ackNeeded = false;
        if (data.length || (flags & FIN)) {
            if (seq == conn.rcvNxt && !conn.gotFin) {
                if (data.length) {
                    conn.rcvNxt = seqAdd(conn.rcvNxt, data.length);
                    this.receiveData(conn, data);
                }
                if (flags & FIN) {
                    conn.rcvNxt = seqAdd(conn.rcvNxt, 1);
                    conn.gotFin = true;
                    if (conn.pipe) conn.pipe.close();
                    if (conn.dport != PORT_HTTP || !conn.answered) conn.finQueued = true;
                }
            }
            ackNeeded = true;
        }
        /**
         * If the PC closes an FTP data connection before it has everything (eg, its disk is full), end the
         * transfer now, so that the FTP session replies, instead of resending until we run out of TRIES.
         */
        if (conn.gotFin && conn.refill && !conn.finAcked) {
            this.abort(conn);
            return;
        }
        if (conn.gotFin && conn.finAcked) {
            if (ackNeeded) this.sendSeg(conn, this.seqNext(conn), ACK);
            this.drop(conn, "closed");
            return;
        }
        if (!this.pump(conn) && ackNeeded) this.sendSeg(conn, this.seqNext(conn), ACK);
    }

    /**
     * newConn(src, dst, sport, dport, rcvNxt)
     *
     * Creates a connection between a port of the PC's (src and sport) and one of ours (dst and dport).
     *
     * @this {NetGateway}
     * @param {Array.<number>} src
     * @param {Array.<number>} dst
     * @param {number} sport
     * @param {number} dport
     * @param {number} rcvNxt (the next sequence number to receive, or 0 until the PC's SYN arrives)
     * @returns {Object}
     */
    newConn(src, dst, sport, dport, rcvNxt)
    {
        let key = src.join(".") + ":" + sport + ">" + dst.join(".") + ":" + dport;
        let conn = {
            key, src, dst, sport, dport, mss: MSS, peerWin: 0, rcvNxt,
            iss: (Math.random() * 0x100000000) >>> 0,
            out: [],                        // the bytes to send (from iss + 1 + base)
            base: 0,                        // the bytes dropped from out (see TRIM)
            una: 0, nxt: 0,                 // offsets in out of the unacknowledged and next bytes
            synAcked: false, finQueued: false, finSent: false, finAcked: false, gotFin: false,
            request: [], answered: false,
            timer: null, rto: RTO, tries: 0,
            active: false,                  // true if we opened the connection (see connect)
            ftp: null,                      // the FTP session of a control connection
            smb: null,                      // the SMB session of an SMB connection
            pipe: null,                     // the pipe session of a pipe connection (see PipeHub)
            refill: null, onClose: null     // a data connection's FTP session's functions (see accept)
        };
        this.conns.set(key, conn);
        this.trace("connect " + key);
        return conn;
    }

    /**
     * connect(ip, port, from, local)
     *
     * Opens a connection from one of our addresses and ports to one of the PC's (eg, an FTP data connection in
     * active mode).
     *
     * @this {NetGateway}
     * @param {Array.<number>} ip (the PC's address)
     * @param {number} port (the PC's port)
     * @param {Array.<number>} from (our address)
     * @param {number} local (our port)
     * @returns {Object}
     */
    connect(ip, port, from, local)
    {
        let conn = this.newConn(ip, from, port, local, 0);
        conn.active = true;
        this.sendSeg(conn, conn.iss, SYN, null, true);
        this.arm(conn);
        return conn;
    }

    /**
     * receiveData(conn, data)
     *
     * The echo server sends the data back, the FTP server's session gets its control connection's data (and its
     * data connections' data is ignored), an SMB or pipe session gets its connection's data, and the web server
     * collects a request until its headers end, and then answers it with one of the site's pages, or with web
     * mapping, a capture of another host's page.
     *
     * @this {NetGateway}
     * @param {Object} conn
     * @param {Uint8Array} data
     */
    receiveData(conn, data)
    {
        if (conn.dport == PORT_ECHO) {
            conn.out.push(...data);
            return;
        }
        if (conn.dport != PORT_HTTP) {
            if (conn.ftp) conn.ftp.receive(data);
            if (conn.smb) conn.smb.receive(data);
            if (conn.pipe) conn.pipe.receive(data);
            return;
        }
        if (conn.answered) return;
        conn.request.push(...data);
        let text = String.fromCharCode(...conn.request);
        let end = text.indexOf("\r\n\r\n");
        if (end < 0) end = text.indexOf("\n\n");
        if (end < 0) {
            if (conn.request.length > 8192) this.answer(conn, 400, "text/plain", "Request too long\r\n");
            return;
        }
        conn.answered = true;
        let match = text.match(/^([A-Z]+) +(\S+)(?: +HTTP\/\d\.\d)? *\r?\n/);
        if (!match) {
            this.answer(conn, 400, "text/plain", "Bad request\r\n");
            return;
        }
        let method = match[1], path = match[2], host = "";
        let header = (name) => (text.slice(0, end).match(new RegExp("\\n" + name + ": *([^\\r\\n]*)", "i")) || ["", ""])[1].trim();
        let url = path.match(/^https?:\/\/([^/]*)(.*)$/i);
        if (url) {
            host = url[1];
            path = url[2];
        } else {
            host = header("Host");
        }
        if (!path) path = "/";
        if (method != "GET" && method != "HEAD") {
            this.answer(conn, 501, "text/plain", "Only GET and HEAD are supported\r\n");
            return;
        }
        let gateway = this, head = method == "HEAD";
        host = host.replace(/:80$/, "").toLowerCase();
        if (this.getWeb && host && !this.hosts.includes(host) && host != SERVER_IP.join(".")) {
            let time = waybackTime(header("Accept-Datetime")) || this.era;
            this.trace(method + " http://" + host + path + " @" + time);
            this.getWeb("http://" + host + path, time).then(function(page) {
                let extra = page.date? "Memento-Datetime: " + page.date + "\r\n" : "";
                if (page.url) extra += "Content-Location: " + page.url + "\r\n";
                gateway.answer(conn, page.status, page.type, page.body, head, extra);
            }, function(err) {
                gateway.trace("web error: " + err.message);
                gateway.answer(conn, 502, "text/plain", "Unable to reach the Wayback Machine\r\n");
            });
            return;
        }
        this.trace(method + " " + path);
        this.getPage(path, head).then(function(page) {
            gateway.answer(conn, page.status, page.type, page.body, head);
        }, function(err) {
            gateway.answer(conn, 500, "text/plain", "Server error\r\n");
        });
    }

    /**
     * answer(conn, status, type, body, head, extra)
     *
     * @this {NetGateway}
     * @param {Object} conn
     * @param {number} status
     * @param {string} type
     * @param {Uint8Array|string} body
     * @param {boolean} [head] (true to send only the headers)
     * @param {string} [extra] (more header lines, each ending with CR and LF)
     */
    answer(conn, status, type, body, head = false, extra = "")
    {
        if (this.conns.get(conn.key) !== conn) return;
        if (typeof body == "string") body = Uint8Array.from(body, (c) => c.charCodeAt(0) & 0xff);
        let headers = "HTTP/1.0 " + status + " " + (STATUS[status] || "Error") + "\r\n" +
            "Server: BASIC-DOS gateway\r\n" +
            "Content-Type: " + type + "\r\n" +
            "Content-Length: " + body.length + "\r\n" + extra +
            "Connection: close\r\n\r\n";
        for (let i = 0; i < headers.length; i++) conn.out.push(headers.charCodeAt(i));
        if (!head) {
            for (let i = 0; i < body.length; i++) conn.out.push(body[i]);
        }
        conn.answered = true;
        conn.finQueued = true;
        this.pump(conn);
    }

    /**
     * pump(conn)
     *
     * Sends as much of the connection's data as the peer's window allows (and then FIN, once everything
     * has been sent, if the connection is closing).
     *
     * @this {NetGateway}
     * @param {Object} conn
     * @returns {boolean} (true if anything was sent, since every segment carries an ACK)
     */
    pump(conn)
    {
        let sent = false;
        if (!conn.synAcked) return sent;
        while (conn.nxt < conn.out.length) {
            let room = conn.peerWin - (conn.nxt - conn.una);
            if (room <= 0) break;
            let n = Math.min(conn.out.length - conn.nxt, room, conn.mss);
            let data = Uint8Array.from(conn.out.slice(conn.nxt, conn.nxt + n));
            this.sendSeg(conn, seqAdd(conn.iss, 1 + conn.base + conn.nxt), ACK | PSH, data);
            conn.nxt += n;
            sent = true;
        }
        if (conn.finQueued && !conn.finSent && conn.nxt == conn.out.length) {
            this.sendSeg(conn, seqAdd(conn.iss, 1 + conn.base + conn.nxt), FIN | ACK);
            conn.finSent = sent = true;
            /**
             * If the other end has already closed, it may not stay around to acknowledge our FIN
             * (BASIC-DOS's driver doesn't), so we're done.
             */
            if (conn.gotFin) {
                this.drop(conn, "closed");
                return sent;
            }
        }
        if (conn.una < conn.out.length || (conn.finSent && !conn.finAcked)) this.arm(conn);
        if (conn.refill) conn.refill();
        return sent;
    }

    /**
     * seqNext(conn)
     *
     * @this {NetGateway}
     * @param {Object} conn
     * @returns {number} (the sequence number of the next new byte)
     */
    seqNext(conn)
    {
        return seqAdd(conn.iss, 1 + conn.base + conn.nxt + (conn.finSent? 1 : 0));
    }

    /**
     * arm(conn) and disarm(conn)
     *
     * The retransmission timer goes back to the first unacknowledged byte (or SYN), and with a zero window,
     * sends one byte anyway (a window probe), so the peer's ACK reports its window.
     *
     * @this {NetGateway}
     * @param {Object} conn
     */
    arm(conn)
    {
        if (conn.timer) return;
        let gateway = this;
        conn.timer = setTimeout(function() {
            conn.timer = null;
            if (gateway.conns.get(conn.key) !== conn) return;
            if (++conn.tries > TRIES) {
                gateway.drop(conn, "timed out");
                return;
            }
            conn.rto = Math.min(conn.rto * 2, RTO_MAX);
            if (!conn.synAcked) {
                gateway.sendSeg(conn, conn.iss, conn.active? SYN : SYN | ACK, null, true);
                gateway.arm(conn);
                return;
            }
            conn.nxt = conn.una;
            conn.finSent = false;
            if (!gateway.pump(conn) && conn.una < conn.out.length) {
                let data = Uint8Array.from(conn.out.slice(conn.una, conn.una + 1));
                gateway.sendSeg(conn, seqAdd(conn.iss, 1 + conn.base + conn.una), ACK, data);
                gateway.arm(conn);
            }
        }, conn.rto);
    }

    disarm(conn)
    {
        if (conn.timer) {
            clearTimeout(conn.timer);
            conn.timer = null;
        }
    }

    /**
     * drop(conn, why)
     *
     * @this {NetGateway}
     * @param {Object} conn
     * @param {string} why
     */
    drop(conn, why)
    {
        this.disarm(conn);
        this.conns.delete(conn.key);
        this.trace(why + " " + conn.key);
        if (conn.ftp) conn.ftp.close();
        if (conn.smb) conn.smb.close();
        if (conn.pipe) conn.pipe.close();
        if (conn.onClose) conn.onClose(why);
    }

    /**
     * abort(conn)
     *
     * Resets a connection (eg, an FTP data connection, when its transfer is aborted).
     *
     * @this {NetGateway}
     * @param {Object} conn
     */
    abort(conn)
    {
        if (this.conns.get(conn.key) !== conn) return;
        this.sendSeg(conn, this.seqNext(conn), RST | ACK);
        this.drop(conn, "aborted");
    }

    /**
     * sendSeg(conn, seq, flags, data, mss)
     *
     * @this {NetGateway}
     * @param {Object} conn
     * @param {number} seq
     * @param {number} flags
     * @param {Uint8Array|null} [data]
     * @param {boolean} [mss] (true to include an MSS option)
     */
    sendSeg(conn, seq, flags, data = null, mss = false)
    {
        let hlen = mss? 24 : 20;
        let seg = new Uint8Array(hlen + (data? data.length : 0));
        put16(seg, 0, conn.dport);
        put16(seg, 2, conn.sport);
        put32(seg, 4, seq);
        put32(seg, 8, (flags & ACK)? conn.rcvNxt : 0);
        seg[12] = (hlen / 4) << 4;
        seg[13] = flags;
        put16(seg, 14, 4096);
        if (mss) {
            seg[20] = 2;
            seg[21] = 4;
            put16(seg, 22, MSS);
        }
        if (data) seg.set(data, hlen);
        put16(seg, 16, checksum(seg, 0, seg.length, pseudoSum(conn.dst, conn.src, PROTO_TCP, seg.length)));
        this.sendIP(conn.dst, conn.src, PROTO_TCP, seg);
    }

    /**
     * sendReset(src, dst, sport, dport, seq, ack, flags, length)
     *
     * Resets a segment's connection (RFC 793's rules for a segment that has no connection).
     *
     * @this {NetGateway}
     */
    sendReset(src, dst, sport, dport, seq, ack, flags, length)
    {
        let conn = {src, dst, sport, dport, rcvNxt: seqAdd(seq, length + ((flags & SYN)? 1 : 0) + ((flags & FIN)? 1 : 0))};
        if (flags & ACK) {
            this.sendSeg(conn, ack, RST);
        } else {
            this.sendSeg(conn, 0, RST | ACK);
        }
    }

    /**
     * trace(s)
     *
     * @this {NetGateway}
     * @param {string} s
     */
    trace(s)
    {
        if (this.log) this.log(s);
    }
}

/**
 * contentType(path)
 *
 * @param {string} path
 * @returns {string}
 */
export function contentType(path)
{
    let ext = (path.match(/\.([a-z0-9]+)$/i) || ["", ""])[1].toLowerCase();
    return {
        "html": "text/html", "htm": "text/html", "txt": "text/plain", "md": "text/plain", "bas": "text/plain",
        "css": "text/css", "js": "text/javascript", "json": "application/json", "xml": "application/xml",
        "png": "image/png", "gif": "image/gif", "jpg": "image/jpeg", "jpeg": "image/jpeg", "svg": "image/svg+xml"
    }[ext] || "application/octet-stream";
}

/**
 * waybackTime(date)
 *
 * Converts an Accept-Datetime header's date (eg, "Thu, 01 Jan 1998 00:00:00 GMT") to a Wayback timestamp
 * (eg, "19980101000000"); a timestamp (4 to 14 digits) is accepted as is.
 *
 * @param {string} date
 * @returns {string} (or "" if the date isn't valid)
 */
export function waybackTime(date)
{
    if (/^\d{4,14}$/.test(date)) return date;
    let t = Date.parse(date);
    return isNaN(t)? "" : new Date(t).toISOString().replace(/\D/g, "").slice(0, 14);
}

/**
 * getWayback(url, time, proxy)
 *
 * Gets the Wayback Machine's capture of a URL nearest the time (a Wayback timestamp, of any precision): its
 * "id_" form is the page exactly as it was captured (without the Wayback Machine's own banner or rewritten links),
 * and the Wayback Machine redirects it to the nearest capture's address, whose timestamp and original URL are the
 * capture's own (which may be another page's, if the URL was captured as a redirect).  A web page needs a proxy
 * (eg, WAYBACK_PROXY; see tools/cdproxy/worker.js), since captures don't have CORS headers; the proxy follows the
 * redirects, and returns the final address in its X-Wayback-URL header.
 *
 * @param {string} url (eg, "http://www.yahoo.com/")
 * @param {string} time (eg, "1998")
 * @param {string} [proxy] (eg, WAYBACK_PROXY)
 * @returns {Promise.<Object>} ({status, type, body, date, url})
 */
export async function getWayback(url, time, proxy = "")
{
    let target = "https://web.archive.org/web/" + time + "id_/" + url;
    let response = await fetch(proxy? proxy + encodeURIComponent(target) : target);
    let body = new Uint8Array(await response.arrayBuffer());
    let final = (proxy? response.headers.get("X-Wayback-URL") : response.url) || "";
    let match = final.match(/\/web\/\d+id_\/(.*)$/);
    return {
        status: response.status,
        type: (response.headers.get("Content-Type") || "text/html").split(";")[0],
        body,
        date: response.headers.get("Memento-Datetime") || "",
        url: match && match[1] != url? match[1] : ""
    };
}

/**
 * getDownload(url, proxy)
 *
 * Gets one of the Internet Archive's own files (http://archive.org/download/item/file), which the Wayback Machine
 * excludes from its captures, so on a web page, it's read from archive.org, through the proxy, which allows only
 * Range requests of up to 1Mb.
 *
 * @param {string} url
 * @param {string} proxy (eg, WAYBACK_PROXY)
 * @returns {Promise.<Object|null>} ({status, type, body}, or null if the URL isn't a file that can be read)
 */
export async function getDownload(url, proxy)
{
    if (!DOWNLOAD.test(url)) return null;
    let get = (start) => getRemote(url.replace(/^http:/i, "https:"), start, start + DOWNLOAD_CHUNK - 1, proxy);
    let first = await get(0);
    if (first.status != 206) return null;
    if (first.size > DOWNLOAD_MAX) throw new Error("file too large");
    let body = new Uint8Array(first.size), next = DOWNLOAD_CHUNK;
    body.set(first.body);
    let read = async function() {
        while (next < body.length) {
            let start = next;
            next += DOWNLOAD_CHUNK;
            let chunk = await get(start);
            if (chunk.status != 206 || chunk.body.length != Math.min(DOWNLOAD_CHUNK, body.length - start)) {
                throw new Error("download failed (status " + chunk.status + ")");
            }
            body.set(chunk.body, start);
        }
    };
    await Promise.all([read(), read(), read()]);
    return {status: 200, type: contentType(url), body};
}

/**
 * getPage(path, head)
 *
 * Gets one of the site's own pages for a gateway on a web page.
 *
 * @param {string} path
 * @param {boolean} head
 * @returns {Promise.<Object>} ({status, type, body})
 */
async function getPage(path, head)
{
    let response = await fetch(path, {method: head? "HEAD" : "GET"});
    let body = head? new Uint8Array(0) : new Uint8Array(await response.arrayBuffer());
    return {status: response.status == 200? 200 : 404, type: (response.headers.get("Content-Type") || contentType(path)).split(";")[0], body};
}

/**
 * GAME_DISKS
 *
 * The disk images (in the site's diskette library) whose files are the GAMES share's directories (see pageShares).
 */
const GAME_DISKS = {
    CASTLE: "https://gamedisks.pcjs.org/pcx86/game/other/1985/castle_adventure/CASTLE-ADVENTURE-1985.json",
    MORIA: "https://gamedisks.pcjs.org/pcx86/game/other/1992/moria/MORIA-1992.json"
};

/**
 * PipeHub
 *
 * The pipe server's pipes, which every gateway given the same PipeHub shares (eg, every gateway on a page; see
 * pagePipes), so that programs on different machines can send each other messages, as BASIC-DOS's named pipes
 * (PIPE:name) do in one machine.  A connection to PIPE_PORT names its pipe with its first line (up to PIPE_NAME_MAX
 * characters, ending with LF, CR, or both; any case), and then each message it sends (the data of one segment, which
 * is one write for BASIC-DOS's TCP driver) goes, whole, to every other connection with that pipe open (unless a
 * connection has more than PIPE_BACKLOG bytes that it hasn't read, in which case it misses the message).  A message
 * longer than PIPE_MSG_MAX bytes resets the connection, since a BASIC-DOS named pipe refuses one, too, so a program
 * that works with one kind of pipe works with the other.
 */
export class PipeHub {
    constructor()
    {
        this.pipes = new Map();         // the open sessions of each pipe, by name
    }

    /**
     * open(gateway, conn)
     *
     * @this {PipeHub}
     * @param {NetGateway} gateway
     * @param {Object} conn
     * @returns {Object} (the connection's session: receive(data) and close())
     */
    open(gateway, conn)
    {
        let hub = this, name = null, line = "", skipLF = false, closed = false;
        let session = {
            receive(data) {
                let i = 0;
                if (closed) return;
                if (skipLF && data.length) {
                    if (data[0] == 0x0A) i++;
                    skipLF = false;
                }
                while (name == null && i < data.length) {
                    let c = data[i++];
                    if (c == 0x0A || c == 0x0D) {
                        name = line.trim().toUpperCase();
                        if (!name) {
                            gateway.abort(conn);
                            return;
                        }
                        skipLF = c == 0x0D;
                        if (skipLF && i < data.length) {
                            if (data[i] == 0x0A) i++;
                            skipLF = false;
                        }
                        if (!hub.pipes.has(name)) hub.pipes.set(name, new Set());
                        hub.pipes.get(name).add(session);
                        gateway.trace("pipe " + name + " " + conn.key);
                        break;
                    }
                    line += String.fromCharCode(c);
                    if (line.length > PIPE_NAME_MAX) {
                        gateway.abort(conn);
                        return;
                    }
                }
                if (name == null || i >= data.length) return;
                if (data.length - i > PIPE_MSG_MAX) {
                    gateway.abort(conn);
                    return;
                }
                for (let other of hub.pipes.get(name)) {
                    if (other !== session) other.send(data.subarray(i));
                }
            },
            send(data) {
                if (conn.out.length - conn.una > PIPE_BACKLOG) return;
                conn.out.push(...data);
                gateway.pump(conn);
            },
            close() {
                let sessions = name != null && hub.pipes.get(name);
                if (sessions && sessions.delete(session) && !sessions.size) hub.pipes.delete(name);
                closed = true;
            }
        };
        return session;
    }
}

let shares = null, pipes = null;

/**
 * pageShares()
 *
 * Returns the SMB shares of the page's gateways (the same ones for each of them): WORK, whose files are kept in the
 * browser's storage (for every page of the site), and GAMES, with a directory for each of GAME_DISKS, whose files
 * are fetched the first time the directory is used, and whose changes last only as long as the page.
 *
 * @returns {Object}
 */
function pageShares()
{
    if (!shares) {
        let games = {};
        for (let [name, url] of Object.entries(GAME_DISKS)) {
            games[name] = new DiskShare(() => fetch(url).then((response) => {
                if (!response.ok) throw new Error(url + ": " + response.status);
                return response.json();
            }));
        }
        shares = {WORK: new BrowserShare("WORK"), GAMES: new MountShare(games)};
    }
    return shares;
}

/**
 * pagePipes()
 *
 * Returns the pipes of the page's gateways (the same ones for each of them; see PipeHub).
 *
 * @returns {PipeHub}
 */
function pagePipes()
{
    if (!pipes) pipes = new PipeHub();
    return pipes;
}

/**
 * hashValue(name)
 *
 * @param {string} name
 * @returns {string} (the value of "name=" in the page's fragment, or "")
 */
function hashValue(name)
{
    return decodeURIComponent((window.location.hash.match(new RegExp("[#&]" + name + "=([^&]*)")) || ["", ""])[1]);
}

const REMOTE_RETRY = 1000;              // ms to wait before connecting to a remote gateway again
const REMOTE_QUEUE = 16;                // frames to hold while connecting to it

/**
 * RemoteGateway
 *
 * Stands in for a NetGateway on a page whose fragment has #gateway=, the URL of a WebSocket (eg,
 * ws://localhost:5151) that leads to one in another program (see tools/net/gateway.js --ws).  Each message is a frame:
 * an Ethernet frame, or a SLIP frame, including the END that follows it (or from the gateway, any SLIP bytes).
 *
 * The connection is made again when there's a frame to send and no connection, so the other program can start (or
 * restart) after the page does; frames are dropped in the meantime, as on a real network, and TCP.SYS resends them.
 */
class RemoteGateway {
    /**
     * constructor(url, send, ethernet)
     *
     * @this {RemoteGateway}
     * @param {string} url
     * @param {function(Uint8Array)} send (sends a message's bytes to the machine)
     * @param {boolean} [ethernet]
     */
    constructor(url, send, ethernet = false)
    {
        this.url = url;
        this.send = send;
        this.search = ethernet? "?ethernet" : "?serial";
        this.socket = null;
        this.retry = 0;
        this.queue = [];
        this.frame = [];
    }

    /**
     * open()
     *
     * Starts connecting, unless there's a connection already, or the last one ended (or failed) just now.
     *
     * @this {RemoteGateway}
     */
    open()
    {
        if (this.socket || Date.now() < this.retry) return;
        this.retry = Date.now() + REMOTE_RETRY;
        let socket, opened = false;
        try {
            let url = new URL(this.url);
            url.search = this.search;
            socket = new WebSocket(url);
        } catch (err) {
            console.log("net-gateway: " + err.message);
            return;
        }
        this.socket = socket;
        socket.binaryType = "arraybuffer";
        socket.onopen = () => {
            opened = true;
            if (this.socket != socket) return;
            console.log("net-gateway: connected to " + this.url);
            for (let frame of this.queue) socket.send(frame);
            this.queue = [];
        };
        socket.onmessage = (event) => {
            if (this.socket == socket) this.send(new Uint8Array(event.data));
        };
        socket.onclose = () => {
            if (this.socket != socket) return;
            console.log("net-gateway: " + (opened? "disconnected from " : "unable to connect to ") + this.url);
            this.socket = null;
            this.queue = [];
            this.retry = Date.now() + REMOTE_RETRY;
        };
    }

    /**
     * reset()
     *
     * Ends the connection, if any, and with it, the other gateway's connections (eg, when a modem call begins or ends).
     *
     * @this {RemoteGateway}
     */
    reset()
    {
        let socket = this.socket;
        this.socket = null;
        this.retry = 0;
        this.queue = [];
        this.frame = [];
        if (socket) socket.close();
    }

    /**
     * receive(bytes)
     *
     * Collects the serial port's bytes, and sends each complete SLIP frame.
     *
     * @this {RemoteGateway}
     * @param {Array.<number>|Uint8Array} bytes
     */
    receive(bytes)
    {
        for (let b of bytes) {
            if (this.frame.length < (MTU + 1) * 2) this.frame.push(b);
            if (b != SLIP_END) continue;
            let frame = this.frame;
            this.frame = [];
            if (frame.length > 1 && frame[frame.length - 1] == SLIP_END) this.receiveFrame(Uint8Array.from(frame));
        }
    }

    /**
     * receiveFrame(frame)
     *
     * @this {RemoteGateway}
     * @param {Uint8Array} frame
     */
    receiveFrame(frame)
    {
        this.open();
        if (!this.socket) return;
        if (this.socket.readyState == WebSocket.OPEN) {
            this.socket.send(frame);
        } else if (this.queue.length < REMOTE_QUEUE) {
            this.queue.push(frame);
        }
    }
}

/**
 * webOptions(era)
 *
 * Returns the web mapping, FTP, SMB, and pipe options of a gateway on a web page, whose captures and FTP files come
 * through WAYBACK_PROXY (or the proxy in the page's #webproxy= fragment, eg, a local one), whose era is the page's
 * (or #webera=, if any), and whose shares and pipes are the page's (see pageShares and pagePipes).
 *
 * @param {string} [era]
 * @returns {Object}
 */
function webOptions(era)
{
    let proxy = hashValue("webproxy") || WAYBACK_PROXY;
    return {
        getWeb: async (url, time) => await getDownload(url, proxy) || getWayback(url, time, proxy),
        era: hashValue("webera") || era || ERA,
        getFile: (url, start, end) => getRemote(url, start, end, proxy),
        shares: pageShares(),
        pipes: pagePipes()
    };
}

/**
 * connectPage(machineID, [portID], [number], [era])
 *
 * Connects a NetGateway to a machine's serial port on a web page, directly or (with a number) through the port's
 * modem (see serial-line.js); the web server's pages are the site's own, and any other host's are captures from
 * the era (see webOptions).  If the page's fragment has #gateway=, the port gets that gateway instead (see
 * RemoteGateway).
 *
 * @param {string} machineID
 * @param {string} [portID] (default "com2")
 * @param {string} [number] (eg, NET_NUMBER)
 * @param {string} [era] (eg, "1998")
 */
export function connectPage(machineID, portID = "com2", number = "", era = "")
{
    let remote = hashValue("gateway");
    let gateway = remote? new RemoteGateway(remote, (bytes) => line.send(Array.from(bytes))) : new NetGateway(Object.assign({
        send: (bytes) => line.send(bytes),
        getPage
    }, webOptions(era)));
    let line = connectLine(machineID, portID, number, gateway, "net-gateway");
}

/**
 * connectNIC(machineID, [nicID], [era])
 *
 * Connects a NetGateway (with the ethernet option) to a machine's network adapter (eg, an NE2000 or an E100) on a web
 * page; the web server's pages are the site's own, and any other host's are captures from the era (see webOptions).
 * If the page's fragment has #gateway=, the adapter gets that gateway instead (see RemoteGateway).
 *
 * @param {string} machineID
 * @param {string} [nicID] (default "ne2000")
 * @param {string} [era] (eg, "1998")
 */
export function connectNIC(machineID, nicID = "ne2000", era = "")
{
    let nic = null, remote = hashValue("gateway");
    let sendFrame = (frame) => nic['exports']['receiveFrame'].call(nic, frame);
    let gateway = remote? new RemoteGateway(remote, sendFrame, true) : new NetGateway(Object.assign({
        ethernet: true,
        sendFrame,
        getPage
    }, webOptions(era)));
    let id = machineID + "." + nicID;
    let attach = function() {
        let components = window['PCjs'] && window['PCjs']['components'] || [];
        nic = components.find((component) => component['id'] == id && component['exports'] && component['exports']['receiveFrame']) || null;
        if (!nic) {
            setTimeout(attach, 500);
            return;
        }
        if (!nic['exports']['bind'].call(nic, gateway, (frame) => gateway.receiveFrame(Uint8Array.from(frame)))) {
            console.log("net-gateway: " + id + " is already connected");
        } else if (remote) {
            gateway.open();
        }
    };
    attach();
}
