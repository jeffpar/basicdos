/**
 * @fileoverview CD-ROM image and Wayback page proxy (a Cloudflare Worker, which also runs under Node for testing)
 * @copyright © 2026 Jeff Parsons
 * @license MIT <https://basicdos.com/LICENSE.txt>
 *
 * PCjs reads a CD-ROM image (an ISO file) 32K at a time, with HTTP Range requests (see WebLib.getRange() and
 * HDC.processPacket()), but some sites that host ISO files (eg, archive.org) support Range requests without CORS,
 * so a browser page can't read their files directly.  This proxy forwards a page's Range request to an allowed host
 * and returns the response with CORS headers; a machine's CD-ROM drive uses it with a path like:
 *
 *      https://<proxy>/?url=https://archive.org/download/ms-technet-tncd1-9612/TNCD1-9612.iso
 *
 * Only GET requests with a single Range of at most MAXLEN bytes are forwarded (plus CORS preflight requests), only
 * to HTTPS URLs on the hosts that HOSTS matches, and only from pages whose origins ORIGINS matches, so the proxy
 * can't be used to download whole files, to reach other sites, or by other sites.  Responses are cacheable, since
 * an ISO file's bytes don't change, but an error isn't (eg, the Wayback Machine's 429, "Too Many Requests"), unless
 * it's what the Wayback Machine captured (which has a Memento-Datetime header).
 *
 * The one exception is a Wayback Machine capture (a URL that WAYBACK matches, whose "id_" form is the page as it
 * was captured; see getWayback() in assets/js/net-gateway.js, which BASIC-DOS's network gateway uses to browse old
 * web pages): it's forwarded without a Range, but its response is cut off after MAXLEN bytes, and the Wayback
 * Machine's redirects (to the nearest capture) are followed only to other captures.  Its response has the final
 * capture's address in an X-Wayback-URL header, and keeps the capture's Memento-Datetime header.
 *
 * The other exception is a bitsavers.org directory listing (a URL that LISTING matches, which ends with "/"; see
 * getRemote() in assets/js/net-gateway.js, which the gateway's FTP server uses to browse bitsavers.org): it's
 * forwarded without a Range, with the same MAXLEN limit, and redirects only to other listings.  A bitsavers.org
 * file is read with Range requests, like an ISO file.  Every request carries AGENT as its User-Agent, since
 * bitsavers.org refuses some clients' defaults (eg, curl's and Wget's).
 *
 * Finally, a WebSocket request with a "tcp" parameter (eg, wss://<proxy>/?tcp=telehack.com:23) is a TCP relay for
 * the host service of a PCjs modem (see connectHost() in assets/js/serial-line.js), which lets a machine on a page
 * dial a host (eg, "ATDT telehack.com").  The proxy connects to the host (with Cloudflare's connect()), accepts the
 * WebSocket only once that succeeds, and then relays bytes both ways, until either side closes or nothing has been
 * relayed for IDLE milliseconds.  Only ports 23 and 1024-65535 are allowed (Cloudflare refuses port 25 anyway), and
 * only from pages whose origins ORIGINS matches (an Origin is required); since other clients can forge an Origin,
 * this is an open relay to those ports, which only a page should have reason to use.
 *
 * The BASIC-DOS demos use it at https://cdproxy.basicdos.workers.dev/.  To deploy it, create a Cloudflare Worker
 * from this file (eg, "npx wrangler deploy tools/cdproxy/worker.js
 * --name cdproxy --compatibility-date 2026-11-01").  To test it locally, run "node tools/cdproxy/worker.js
 * --port=8732", which serves the same requests at http://127.0.0.1:8732/.
 */

const HOSTS = /^(([a-z0-9-]+\.)*archive\.org|(www\.)?bitsavers\.org|bitsavers\.trailing-edge\.com)$/i;
const WAYBACK = /^https:\/\/web\.archive\.org\/web\/\d{1,14}id_\/https?:\/\//i;
const LISTING = /^https:\/\/((www\.)?bitsavers\.org|bitsavers\.trailing-edge\.com)\/([^?#]*\/)?$/i;
const AGENT = "BASIC-DOS-cdproxy/1.0 (+https://basicdos.com)";
/**
 * ORIGINS matches the origins of the pages that may use the proxy (the BASIC-DOS and PCjs sites, plus local
 * servers); a browser request from any other page is refused, so other sites can't use up the proxy's daily
 * request limit.  A request without an Origin (eg, from pc.js) is allowed, since only browsers enforce CORS.
 */
const ORIGINS = new RegExp("^https?://((www\\.)?(basicdos\\.com|pcjs\\.org)" +
    "|localhost|127\\.0\\.0\\.1|0\\.0\\.0\\.0|[a-z0-9-]+\\.local)(:\\d+)?$", "i");
const MAXLEN = 1024 * 1024;
const TIMEOUT = 20000;
const IDLE = 15 * 60 * 1000;
const CORS = {
    'Access-Control-Allow-Methods': 'GET, OPTIONS',
    'Access-Control-Allow-Headers': 'Range',
    'Access-Control-Expose-Headers': 'Content-Length, Content-Range, Memento-Datetime, X-Wayback-URL',
    'Vary': 'Origin'
};

/**
 * proxy(request)
 *
 * @param {Request} request
 * @returns {Promise<Response>}
 */
async function proxy(request)
{
    let origin = request.headers.get("Origin");
    if (origin && !ORIGINS.test(origin)) return new Response("origin not allowed", {status: 403});
    let cors = Object.assign({'Access-Control-Allow-Origin': origin || '*'}, CORS);
    let reply = (status, text) => new Response(text, {status, headers: cors});
    if (request.method == "OPTIONS") return new Response(null, {status: 204, headers: cors});
    if (request.method != "GET") return reply(405, "method not allowed");
    let address = new URL(request.url).searchParams.get("tcp");
    if (address != null) return relay(request, address, origin, reply);
    let target;
    try {
        target = new URL(new URL(request.url).searchParams.get("url"));
    } catch (err) {
        return reply(400, "invalid url");
    }
    if (target.protocol != "https:" || !HOSTS.test(target.hostname)) return reply(403, "host not allowed");
    let page = [WAYBACK, LISTING].find((re) => re.test(target.href));
    let match = (request.headers.get("Range") || "").match(/^bytes=(\d+)-(\d+)$/);
    if (page) match = null;
    else if (!match || +match[2] < +match[1] || +match[2] - +match[1] >= MAXLEN) return reply(416, "invalid range");
    /**
     * We follow any redirects ourselves (eg, archive.org's to one of its download servers), since Cloudflare's
     * fetch() drops the Range header when it follows them, and every host along the way must be allowed, too.
     * And since we never want to send an entire file, any response other than 206 (Partial Content) fails.
     */
    /**
     * A request that fails or takes longer than TIMEOUT milliseconds gets an error response (502 or 504) that still
     * has the CORS headers, since an uncaught exception would get Cloudflare's own error page, which a browser can
     * report only as a network error; the client (see HDC.fetchChunk()) retries either way.
     */
    let response;
    try {
        for (let hops = 0; ; hops++) {
            let headers = {'User-Agent': AGENT};
            if (match) Object.assign(headers, {'Range': match[0], 'Accept-Encoding': "identity"});
            response = await fetch(target, {headers, redirect: "manual", signal: AbortSignal.timeout(TIMEOUT)});
            let location = response.headers.get("Location");
            if (response.status < 300 || response.status > 399 || !location) break;
            if (hops >= 4) return reply(508, "too many redirects");
            target = new URL(location, target);
            if (target.protocol != "https:" || !HOSTS.test(target.hostname) || page && !page.test(target.href)) {
                return reply(403, "host not allowed");
            }
        }
    } catch (err) {
        return reply(err.name == "TimeoutError"? 504 : 502, "request failed: " + err.message);
    }
    if (!page && response.status != 206) {
        if (response.body) response.body.cancel();
        return reply(502, "range not returned (status " + response.status + ")");
    }
    let headers = new Headers(cors);
    /**
     * fetch() decompresses a compressed response, so its Content-Length (the compressed size) doesn't apply.
     */
    let encoded = !!response.headers.get("Content-Encoding");
    for (let name of ["Content-Type", "Content-Length", "Content-Range", "ETag", "Last-Modified", "Memento-Datetime"]) {
        let value = response.headers.get(name);
        if (value && !(encoded && name == "Content-Length")) headers.set(name, value);
    }
    let cacheable = response.ok || headers.has("Memento-Datetime");
    headers.set("Cache-Control", cacheable? "public, max-age=" + (page == LISTING? 86400 : 604800) : "no-store");
    let body = response.body;
    if (page) {
        if (page == WAYBACK) headers.set("X-Wayback-URL", target.href);
        if (+headers.get("Content-Length") > MAXLEN) {
            if (body) body.cancel();
            return reply(502, "page too large");
        }
        let n = 0;
        if (body) body = body.pipeThrough(new TransformStream({
            transform(chunk, controller) {
                if ((n += chunk.length) > MAXLEN) controller.error(new Error("page too large"));
                else controller.enqueue(chunk);
            }
        }));
    }
    return new Response(body, {status: response.status, headers});
}

/**
 * relay(request, address, origin, reply)
 *
 * @param {Request} request
 * @param {string} address (eg, "telehack.com:23")
 * @param {string|null} origin
 * @param {function(number,string)} reply
 * @returns {Promise<Response>}
 */
async function relay(request, address, origin, reply)
{
    if (request.headers.get("Upgrade") != "websocket") return reply(426, "websocket required");
    if (!origin) return reply(403, "origin required");
    let match = address.match(/^([a-z0-9][a-z0-9.-]*):(\d{1,5})$/i);
    let port = match? +match[2] : 0;
    if (port != 23 && (port < 1024 || port > 65535)) return reply(403, "port not allowed");
    if (typeof WebSocketPair == "undefined") return reply(501, "relay not available");
    let { connect } = await import("cloudflare:sockets");
    let socket, timer;
    try {
        socket = connect({hostname: match[1], port});
        await Promise.race([socket.opened, new Promise((resolve, reject) => {
            timer = setTimeout(() => reject(new Error("timeout")), TIMEOUT);
        })]);
    } catch (err) {
        if (socket) socket.close().catch(() => {});
        return reply(502, "connection failed: " + err.message);
    } finally {
        clearTimeout(timer);
    }
    let [client, server] = Object.values(new WebSocketPair());
    let writer = socket.writable.getWriter();
    let close = () => {
        clearTimeout(timer);
        try { server.close(1000); } catch (err) { /* already closed */ }
        socket.close().catch(() => {});
    };
    let active = () => {
        clearTimeout(timer);
        timer = setTimeout(close, IDLE);
    };
    server.binaryType = "arraybuffer";  // (a newer runtime's default is "blob")
    server.accept();
    server.addEventListener("message", (event) => {
        active();
        let data = event.data;
        writer.write(typeof data == "string"? new TextEncoder().encode(data) : new Uint8Array(data)).catch(close);
    });
    server.addEventListener("close", close);
    server.addEventListener("error", close);
    socket.readable.pipeTo(new WritableStream({
        write(chunk) {
            active();
            server.send(chunk);
        },
        close, abort: close
    })).catch(close);
    active();
    return new Response(null, {status: 101, webSocket: client});
}

export default { fetch: proxy };

/**
 * Under Node (eg, "node tools/cdproxy/worker.js --port=8732"), serve the same requests locally.
 */
if (typeof process == "object" && process.argv[1] && import.meta.url.endsWith(process.argv[1].replace(/\\/g, '/'))) {
    let http = await import("node:http");
    let { Readable } = await import("node:stream");
    let port = +((process.argv.find((arg) => arg.startsWith("--port=")) || "").slice(7) || 8732);
    http.createServer(async (req, res) => {
        try {
            let request = new Request("http://127.0.0.1" + req.url, {method: req.method, headers: req.headers});
            let response = await proxy(request);
            res.writeHead(response.status, Object.fromEntries(response.headers));
            if (response.body) Readable.fromWeb(response.body).pipe(res); else res.end();
        } catch (err) {
            res.writeHead(502, CORS);
            res.end(err.message);
        }
    }).listen(port, "127.0.0.1", () => console.log("cdproxy listening on http://127.0.0.1:" + port + "/"));
}
