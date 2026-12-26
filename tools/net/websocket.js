/**
 * @fileoverview A minimal WebSocket server (RFC 6455) for gateway.js, which connects it to web pages
 * @copyright © 2026 Jeff Parsons
 * @license MIT <https://www.pcjs.org/LICENSE.txt>
 *
 * The server listens only on the loopback address, so only programs on this computer can connect to it.  That
 * includes every page in its browsers, though, and a WebSocket isn't subject to the same-origin policy, so the
 * server also checks each page's origin (which a browser always sends, and a page can't change).
 *
 * It can also answer ordinary requests for the URLs that start with a prefix (see discs.js), but only from this
 * computer's own pages.
 */

import crypto from "crypto";
import http from "http";

const GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
const OP_CONT = 0, OP_TEXT = 1, OP_BINARY = 2, OP_CLOSE = 8, OP_PING = 9, OP_PONG = 10;
const CLOSE_PROTOCOL = 1002, CLOSE_TOOBIG = 1009;
const MAX_MESSAGE = 64 * 1024;
const LOOPBACK = ["localhost", "127.0.0.1", "[::1]"];

/**
 * isAllowed(origin, origins)
 *
 * @param {string|undefined} origin (of the page, eg, "http://localhost:4040")
 * @param {Array.<string>} origins (the origins allowed besides this computer's own pages)
 * @returns {boolean}
 */
function isAllowed(origin, origins)
{
    try {
        return origins.includes(origin) || LOOPBACK.includes(new URL(origin).hostname);
    } catch (err) {
        return false;
    }
}

/**
 * listen(port, origins, onConnect, onRefuse, onReady, prefix, onRequest)
 *
 * Calls onConnect(url, send) for each WebSocket, with the URL it asked for (eg, "/?ethernet") and a function that
 * sends it a binary message; onConnect returns its handlers: {receive(data), close()}, where data is a binary
 * message (a Buffer).
 *
 * @param {number} port
 * @param {Array.<string>} origins
 * @param {function(string,function(Uint8Array))} onConnect
 * @param {function(string)} onRefuse (called with the origin of a page that isn't allowed)
 * @param {function()} onReady
 * @param {string} [prefix] (of the URLs that onRequest serves, eg, "/private/?")
 * @param {function(http.IncomingMessage,http.ServerResponse)} [onRequest]
 * @returns {http.Server}
 */
export function listen(port, origins, onConnect, onRefuse, onReady, prefix, onRequest)
{
    let server = http.createServer(function(req, res) {
        if (prefix && req.url.startsWith(prefix)) {
            let origin = req.headers["origin"];
            if (!isAllowed(origin, [])) {
                res.writeHead(403);
                res.end();
                return;
            }
            res.setHeader("Access-Control-Allow-Origin", origin);
            res.setHeader("Vary", "Origin");
            if (req.method == "OPTIONS") {
                res.writeHead(204, {"Access-Control-Allow-Methods": "GET", "Access-Control-Allow-Headers": "Range"});
                res.end();
            } else {
                onRequest(req, res);
            }
            return;
        }
        res.writeHead(426, {"Content-Type": "text/plain", "Upgrade": "websocket"});
        res.end("This port is for WebSockets.\n");
    });
    server.on("upgrade", function(req, socket, head) {
        let key = req.headers["sec-websocket-key"], origin = req.headers["origin"];
        socket.on("error", () => socket.destroy());
        if (!isAllowed(origin, origins)) {
            onRefuse(origin || "(none)");
            socket.end("HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n");
            return;
        }
        if (!key || req.headers["sec-websocket-version"] != "13") {
            socket.end("HTTP/1.1 400 Bad Request\r\nConnection: close\r\nSec-WebSocket-Version: 13\r\n\r\n");
            return;
        }
        let accept = crypto.createHash("sha1").update(key + GUID).digest("base64");
        socket.write("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
            "Sec-WebSocket-Accept: " + accept + "\r\n\r\n");
        socket.setNoDelay(true);
        serve(socket, head, (send) => onConnect(req.url, send));
    });
    server.listen(port, "127.0.0.1", onReady);
    return server;
}

/**
 * serve(socket, head, onConnect)
 *
 * @param {net.Socket} socket
 * @param {Buffer} head (any data that followed the request)
 * @param {function(function(Uint8Array))} onConnect (see listen)
 */
function serve(socket, head, onConnect)
{
    let input = head, parts = [], size = 0, opcode = 0, closed = false;

    let output = function(op, data) {
        if (closed) return;
        let n = data.length;
        let header = n < 126? Buffer.from([0x80 | op, n]) : Buffer.from([0x80 | op, 126, n >> 8, n & 0xff]);
        socket.write(Buffer.concat([header, data]));
    };
    let close = function(code) {
        if (closed) return;
        output(OP_CLOSE, code? Buffer.from([code >> 8, code & 0xff]) : Buffer.alloc(0));
        closed = true;
        socket.end();
    };
    let handlers = onConnect((data) => output(OP_BINARY, data));

    /*
     * Processes the frames in input, leaving any partial one there.
     */
    let process = function() {
        while (!closed && input.length >= 2) {
            let fin = input[0] & 0x80, op = input[0] & 0x0f, n = input[1] & 0x7f, i = 2;
            if ((input[0] & 0x70) || !(input[1] & 0x80)) return close(CLOSE_PROTOCOL);
            if (op >= OP_CLOSE && (!fin || n > 125)) return close(CLOSE_PROTOCOL);
            if (n == 127) return close(CLOSE_TOOBIG);
            if (n == 126) {
                if (input.length < 4) return;
                n = input.readUInt16BE(2);
                i = 4;
            }
            if (input.length < i + 4 + n) return;
            let mask = input.subarray(i, i + 4), data = Buffer.from(input.subarray(i + 4, i + 4 + n));
            for (let j = 0; j < n; j++) data[j] ^= mask[j & 3];
            input = input.subarray(i + 4 + n);
            switch (op) {
            case OP_TEXT:
            case OP_BINARY:
            case OP_CONT:
                if ((op == OP_CONT) != (opcode != 0)) return close(CLOSE_PROTOCOL);
                if (op) opcode = op;
                size += n;
                if (size > MAX_MESSAGE) return close(CLOSE_TOOBIG);
                parts.push(data);
                if (fin) {
                    let message = Buffer.concat(parts), binary = opcode == OP_BINARY;
                    parts = [];
                    size = opcode = 0;
                    if (binary) handlers.receive(message);
                }
                break;
            case OP_PING:
                output(OP_PONG, data);
                break;
            case OP_PONG:
                break;
            case OP_CLOSE:
                return close();
            default:
                return close(CLOSE_PROTOCOL);
            }
        }
    };
    socket.on("data", function(data) {
        input = input.length? Buffer.concat([input, data]) : data;
        process();
    });
    socket.on("end", () => socket.end());
    socket.on("close", function() {
        closed = true;
        handlers.close();
    });
    process();
}
