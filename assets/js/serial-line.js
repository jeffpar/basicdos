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
 */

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
    let attach = function() {
        let components = window['PCjs'] && window['PCjs']['components'] || [];
        let port = components.find((component) => component['id'] == id && component['exports'] && component['exports']['bind']) || null;
        if (!port) {
            setTimeout(attach, 500);
            return;
        }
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
    };
    attach();
    return line;
}
