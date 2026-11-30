/**
 * @fileoverview CD-ROM image proxy (a Cloudflare Worker, which also runs under Node for testing)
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
 * an ISO file's bytes don't change.
 *
 * The BASIC-DOS demos use it at https://cdproxy.basicdos.workers.dev/.  To deploy it, create a Cloudflare Worker
 * from this file (eg, "npx wrangler deploy tools/cdproxy/worker.js
 * --name cdproxy --compatibility-date 2026-11-01").  To test it locally, run "node tools/cdproxy/worker.js
 * --port=8732", which serves the same requests at http://127.0.0.1:8732/.
 */

const HOSTS = /^([a-z0-9-]+\.)*archive\.org$/i;
/**
 * ORIGINS matches the origins of the pages that may use the proxy (the BASIC-DOS and PCjs sites, plus local
 * servers); a browser request from any other page is refused, so other sites can't use up the proxy's daily
 * request limit.  A request without an Origin (eg, from pc.js) is allowed, since only browsers enforce CORS.
 */
const ORIGINS = new RegExp("^https?://((www\\.)?(basicdos\\.com|pcjs\\.org)" +
    "|localhost|127\\.0\\.0\\.1|0\\.0\\.0\\.0|[a-z0-9-]+\\.local)(:\\d+)?$", "i");
const MAXLEN = 1024 * 1024;
const TIMEOUT = 20000;
const CORS = {
    'Access-Control-Allow-Methods': 'GET, OPTIONS',
    'Access-Control-Allow-Headers': 'Range',
    'Access-Control-Expose-Headers': 'Content-Length, Content-Range',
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
    let target;
    try {
        target = new URL(new URL(request.url).searchParams.get("url"));
    } catch (err) {
        return reply(400, "invalid url");
    }
    if (target.protocol != "https:" || !HOSTS.test(target.hostname)) return reply(403, "host not allowed");
    let match = (request.headers.get("Range") || "").match(/^bytes=(\d+)-(\d+)$/);
    if (!match || +match[2] < +match[1] || +match[2] - +match[1] >= MAXLEN) return reply(416, "invalid range");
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
            response = await fetch(target, {
                headers: {'Range': match[0]}, redirect: "manual", signal: AbortSignal.timeout(TIMEOUT)
            });
            let location = response.headers.get("Location");
            if (response.status < 300 || response.status > 399 || !location) break;
            if (hops >= 4) return reply(508, "too many redirects");
            target = new URL(location, target);
            if (target.protocol != "https:" || !HOSTS.test(target.hostname)) return reply(403, "host not allowed");
        }
    } catch (err) {
        return reply(err.name == "TimeoutError"? 504 : 502, "request failed: " + err.message);
    }
    if (response.status != 206) {
        if (response.body) response.body.cancel();
        return reply(502, "range not returned (status " + response.status + ")");
    }
    let headers = new Headers(cors);
    for (let name of ["Content-Type", "Content-Length", "Content-Range", "ETag", "Last-Modified"]) {
        let value = response.headers.get(name);
        if (value) headers.set(name, value);
    }
    headers.set("Cache-Control", "public, max-age=604800");
    return new Response(response.body, {status: response.status, headers});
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
