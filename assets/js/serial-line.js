/**
 * @fileoverview Connects a gateway to a PCjs machine's serial port, directly or through its modem
 * @copyright © 2026 Jeff Parsons
 * @license MIT <https://www.pcjs.org/LICENSE.txt>
 *
 * connectLine() waits for the machine's serial port (eg, "ibm5160.com2") to appear on the page, and then either
 * binds the gateway to it directly (so the gateway gets everything the port sends), or with a phone number, adds
 * the number to the port's Hayes-compatible modem (see machines/pcx86/modules/v2/modem.js), so that the gateway
 * gets only the calls to that number.  Several gateways can share one port that way (eg, CLAUDE.BAS and TCP.SYS
 * on COM2), each with its own number.
 *
 * connectHost() gives the port's modem a host service, so that dialing a host instead of a number (eg, "ATDT
 * telehack.com", or "ATDT bbs.example.com:2323") connects to it, through a relay that turns a WebSocket into a TCP
 * connection (HOST_RELAY, the tcp option of tools/cdproxy/worker.js).
 */

export const HOST_RELAY = "wss://cdproxy.basicdos.workers.dev/?tcp=";

/**
 * connectLine(machineID, portID, number, gateway)
 *
 * The gateway's receive(data) gets the port's bytes, and its send function should call the returned line's
 * send(data).  With a number, the gateway's reset() (if any) is called whenever a call begins or ends.
 *
 * @param {string} machineID (eg, "ibm5160")
 * @param {string} portID (eg, "com2")
 * @param {string} number (eg, "555-0100"), or "" to bind directly
 * @param {Object} gateway
 * @param {string} name (for messages)
 * @returns {Object} (the line, with a send(data) function)
 */
export function connectLine(machineID, portID, number, gateway, name)
{
    let line = {send: function() {}};
    let id = machineID + "." + portID;
    whenPort(id, function(port) {
        if (number) {
            let reset = function() {
                line.send = function() {};
                if (gateway.reset) gateway.reset();
            };
            if (!port['exports']['addNumber'] || !port['exports']['addNumber'].call(port, number, {
                'connect': function(send, hangup) {
                    reset();
                    line.send = send;
                },
                'receive': function(data) {
                    gateway.receive(data);
                },
                'disconnect': reset
            })) {
                console.log(name + ": unable to add " + number + " to " + id);
            }
        } else {
            line.send = function(data) {
                port['exports']['receiveData'].call(port, data);
            };
            if (!port['exports']['bind'].call(port, gateway, function(b) {
                gateway.receive([b]);
                return true;
            })) {
                console.log(name + ": " + id + " is already connected");
            }
        }
    });
    return line;
}

/**
 * connectHost(machineID, portID, relay)
 *
 * The relay's URL gets the host and port (eg, "telehack.com:23"); the relay opens the WebSocket only after it has
 * connected to the host, so a WebSocket that closes without opening means the host couldn't be reached.
 *
 * @param {string} machineID (eg, "ibm5160")
 * @param {string} portID (eg, "com2")
 * @param {string} [relay] (default is HOST_RELAY)
 */
export function connectHost(machineID, portID, relay = HOST_RELAY)
{
    let id = machineID + "." + portID;
    whenPort(id, function(port) {
        let socket = null;
        if (!port['exports']['addHost'] || !port['exports']['addHost'].call(port, {
            'connect': function(send, hangup, address) {
                return new Promise(function(resolve, reject) {
                    let s = socket = new WebSocket(relay + encodeURIComponent(address));
                    let open = false;
                    s.binaryType = "arraybuffer";
                    s.onopen = function() {
                        open = true;
                        resolve();
                    };
                    s.onmessage = function(event) {
                        if (socket == s) send(Array.from(new Uint8Array(event.data)));
                    };
                    s.onclose = function() {
                        if (socket != s) return;
                        socket = null;
                        if (open) hangup(); else reject();
                    };
                });
            },
            'receive': function(data) {
                if (socket && socket.readyState == WebSocket.OPEN) socket.send(new Uint8Array(data));
            },
            'disconnect': function() {
                let s = socket;
                socket = null;
                if (s) s.close();
            }
        })) {
            console.log("host service: unable to add to " + id);
        }
    });
}

/**
 * whenPort(id, callback)
 *
 * Calls back with the serial port component whose ID is id (eg, "ibm5160.com2") once it appears on the page.
 *
 * @param {string} id
 * @param {function(Object)} callback
 */
function whenPort(id, callback)
{
    let components = window['PCjs'] && window['PCjs']['components'] || [];
    let port = components.find((component) => component['id'] == id && component['exports'] && component['exports']['bind']) || null;
    if (port) callback(port); else setTimeout(() => whenPort(id, callback), 500);
}
