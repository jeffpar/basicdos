/**
 * @fileoverview Lets the visitor resize a page's machines by dragging their side edges
 * @copyright © 2026 Jeff Parsons
 * @license MIT <https://www.pcjs.org/LICENSE.txt>
 *
 * Every machine (a "machine" div from _includes/machine.html) gets a grip on each side edge.  A machine starts at
 * its default width (see .machine in assets/css/pcjs.css, which makes it 80% of its column's width, or more in a
 * narrow column, so that its screen is no narrower than 80 columns of the page's text, and all of it beside another
 * machine) and stays centered in its
 * column, so dragging either grip moves both edges (narrowing or widening it, up to the column's width), and
 * double-clicking a grip restores its default width.  A machine that's beside another one stays next to it instead,
 * and the style sheet hides the grip on that edge, so dragging the other grip moves only its own edge.  Widths are
 * percentages of the column, so they follow the window's width, and each one is saved in localStorage (STORAGE_KEY,
 * which maps a page's path and the machine's id, or else the id of its first element that has one, eg, a VT100's
 * chassis, to its width), so the machine keeps it when the page is reloaded.  _layouts/default.html applies the
 * saved widths, with a style sheet ("machine-widths"), before the page is first drawn, and the inline styles set
 * here replace it.
 */

(function() {
    const MIN_WIDTH = 280;      // the narrowest a machine can be dragged to
    const SNAP_WIDTH = 16;      // within this many pixels of its default width, a machine is restored
    const STORAGE_KEY = "machineWidths";

    let widths = {};
    try {
        widths = JSON.parse(localStorage.getItem(STORAGE_KEY)) || {};
    } catch (e) { /* no storage (or nothing valid in it) */ }

    document.querySelectorAll("div.machine").forEach(function(machine) {
        let id = machine.id || (machine.querySelector("[id]") || {}).id;
        let frame = 0, key = id && location.pathname + "#" + id;

        /**
         * resize(width)
         *
         * Machines rescale their screens on their own, but anything that follows the window's size (eg, the text
         * overlay on a screen, or an open disk menu) needs a "resize" event, at most once per animation frame.
         *
         * @param {string} width (eg, "62.5%", or "" for the default width)
         */
        function resize(width) {
            machine.style.width = width;
            if (!frame) frame = requestAnimationFrame(function() {
                frame = 0;
                window.dispatchEvent(new Event("resize"));
            });
        }

        /**
         * save()
         *
         * Saves the machine's width (or forgets it, at its default), so the page can restore it when it's reloaded.
         */
        function save() {
            if (!key) return;
            if (machine.style.width) widths[key] = machine.style.width; else delete widths[key];
            try {
                localStorage.setItem(STORAGE_KEY, JSON.stringify(widths));
            } catch (e) { /* no storage */ }
        }

        if (widths[key]) resize(widths[key]);
        machine.classList.add("machine-resizable");
        ["left", "right"].forEach(function(side) {
            let grip = document.createElement("div");
            grip.className = "machine-grip machine-grip-" + side;
            grip.title = "Drag to resize (double-click to restore)";
            grip.addEventListener("dblclick", function() { resize(""); save(); });
            grip.addEventListener("pointerdown", function(event) {
                if (event.button) return;
                event.preventDefault();
                grip.setPointerCapture(event.pointerId);
                document.body.classList.add("machine-resizing");
                let startX = event.clientX, startWidth = machine.getBoundingClientRect().width;
                let s = getComputedStyle(machine.parentElement);
                let full = machine.parentElement.clientWidth - parseFloat(s.paddingLeft) - parseFloat(s.paddingRight);
                /*
                 * The default width is whatever the style sheet makes it, so it's measured without the inline width,
                 * and the other edge moves too (doubling the change) unless the style sheet has hidden its grip.
                 */
                let startStyle = machine.style.width;
                machine.style.width = "";
                let normal = machine.getBoundingClientRect().width;
                machine.style.width = startStyle;
                let other = machine.querySelector(":scope > .machine-grip-" + (side == "right"? "left" : "right"));
                let scale = getComputedStyle(other).display == "none"? 1 : 2;
                function move(event) {
                    let dx = (event.clientX - startX) * (side == "right"? scale : -scale);
                    let width = Math.max(MIN_WIDTH, Math.min(full, startWidth + dx));
                    resize(Math.abs(width - normal) < SNAP_WIDTH? "" : (width * 100 / full).toFixed(2) + "%");
                }
                function end() {
                    grip.removeEventListener("pointermove", move);
                    grip.removeEventListener("pointerup", end);
                    grip.removeEventListener("pointercancel", end);
                    document.body.classList.remove("machine-resizing");
                    save();
                }
                grip.addEventListener("pointermove", move);
                grip.addEventListener("pointerup", end);
                grip.addEventListener("pointercancel", end);
            });
            machine.appendChild(grip);
        });
    });

    let style = document.getElementById("machine-widths");
    if (style) style.remove();
})();
