#!/usr/bin/env node
/**
 * Converts the MZ tools in src/tools/dos/bin to NE executables in
 * src/tools/bd/bin.  BASIC-DOS loads the NE image, a restricted form of
 * NE, in protected mode, and in real mode, NESTUB.BIN (see
 * src/tools/bd/stub/nestub.asm), an NE loader that replaces the MZ image, does
 * the same, so one image runs in either mode, including under other versions of
 * DOS.  All of a program's patches must therefore be safe in real mode, using
 * only 8086 instructions, since these tools run on an 8088, too.
 *
 * Usage: node tools/misc/mkne.js
 *
 * To convert another program, add a section to PROGRAMS (see the end of this
 * file): its name, its MZ file's SHA-256 (since all its patches are specific to
 * that file), and a function that patches the NE copy of its image and returns
 * its segments, its relocations' frames, and its initial registers.
 *
 * These are the problems to look for in another program:
 *
 *   - Segment arithmetic, which is invalid with selectors.  The usual suspects
 *     are memory sizing at startup, the end of memory at PSP:0002h, and
 *     EPB_ENVSEG (see MAKE).
 *   - CLI and STI, which fault at ring 3.  They usually surround a stack switch,
 *     where they're unnecessary, because MOV SS inhibits interrupts.
 *   - Writes through CS, since code segments are read-only.
 *   - A return to PSP:0000h, which isn't code in protected mode (see
 *     EXE2BIN).
 *   - The initial SP, which BASIC-DOS uses to build the program's first register
 *     frame.  An MZ program's SP is relative to its own stack segment, so an NE
 *     program that puts its stack in DGROUP needs a new SP (see patchStartup).
 *
 * A banner ending in "BD" identifies each conversion.
 *
 * To add the NE loader to any NE program (eg, one that LINK built, whose stub it
 * then replaces):
 *
 *      node tools/misc/mkne.js --stub in.exe out.exe
 */

import crypto from "node:crypto";
import fs from "node:fs";

const TOOLS = new URL("../../src/tools/", import.meta.url);

const word = (buffer, offset) => buffer.readUInt16LE(offset);
const hex = value => value.toString(16);
const hexWord = value => {
    const buffer = Buffer.alloc(2);
    buffer.writeUInt16LE(value & 0xffff);
    return buffer.toString("hex");
};

/**
 * Converts hex text, which can contain spaces and // comments, to bytes.
 */
const bytes = text => Buffer.from(
    text.replace(/\/\/.*/g, "").replace(/\s/g, ""), "hex");

/**
 * Replaces the original bytes at offset (hex text, so a wrong offset fails here
 * rather than at run time), filling any remainder with NOPs.
 */
function patch(image, offset, original, replacement = "") {
    const before = bytes(original);
    const after = bytes(replacement);
    if (after.length > before.length) {
        throw new Error(`patch at ${hex(offset)} is too long`);
    }
    if (!image.subarray(offset, offset + before.length).equals(before)) {
        throw new Error(`unexpected bytes at ${hex(offset)}`);
    }
    image.fill(0x90, offset, offset + before.length);
    after.copy(image, offset);
}

/**
 * Returns the bytes of a near call from one image offset to another.
 */
const nearCall = (from, to) => `e8 ${hexWord(to - (from + 3))}`;

/**
 * Patches the startup code that the Microsoft C run-time uses, in the NE image.
 *
 * Its code sizes DGROUP and shrinks the MZ allocation with real-mode segment
 * arithmetic.  NE segments are separate blocks, so give DGROUP the same
 * 1000h-paragraph cap directly, and leave the PSP's allocation alone.  Replace
 * the CLI and STI around its stack switch.
 *
 * It also adds the MZ header's SP, which is relative to a separate stack segment,
 * to the offset of that segment in DGROUP.  BASIC-DOS builds the program's first
 * register frame below its initial SP, so starting at the MZ SP would overwrite
 * initialized data, which is why we start at the final SP and add nothing to it.
 *
 * start is the offset of the code's MOV SI,[2], shrink is the offset of its ADD
 * SI,DI, and sp is the MZ header's SP.  Returns the initial SP, including any
 * extra room for the caller's use at the bottom of the stack.
 */
function patchStartup(image, start, shrink, sp, extra = 0) {
    patch(image, start, "8b360200 2bf7 81fe0010 7203 be0010", "be0010");
    patch(image, start + 0x0f, "fa");
    const stack = word(image, start + 0x14);
    patch(image, start + 0x12, `81c4 ${hexWord(stack)}`, "81c4 0000");
    patch(image, start + 0x16, "fb");
    patch(image, shrink, "03f7 89360200 8cc3 2bde f7db b44a cd21");
    return sp + stack + extra;
}

/**
 * Returns an EXEPACKed MZ image's original image, relocations, and registers.
 * A later EXEPACK (eg, the one that packed C 5.10) has a ninth word in its
 * header, before the signature: the paragraphs between the packed data and the
 * header, plus one.
 */
function unpackExepack(source, image) {
    const base = word(source, 0x16) * 16;
    const [ip, cs, , , sp, ss, paragraphs, skip, signature] = Array.from(
        { length: 9 }, (_, i) => word(image, base + i * 2));
    if (skip !== 0x4252 && signature !== 0x4252) {
        throw new Error("EXEPACK signature not found");
    }
    const output = Buffer.alloc(paragraphs * 16);
    let from = base - 1 - (skip === 0x4252 ? 0 : (skip - 1) * 16);
    let to = output.length;
    while (image[from] === 0xff) from--;
    for (let last = false; !last; ) {
        const op = image[from];
        const count = image[from - 1] * 256 + image[from - 2];
        from -= 3;
        last = !!(op & 1);
        if ((op & 0xfe) === 0xb0) {
            output.fill(image[from--], to - count, to);
            to -= count;
        } else if ((op & 0xfe) === 0xb2) {
            for (let i = 0; i < count; i++) output[--to] = image[from--];
        } else {
            throw new Error(`bad EXEPACK opcode ${hex(op)}`);
        }
    }
    image.copy(output, 0, 0, from + 1);

    /* After the stub's message: 16 lists of offsets, one per 64K frame. */
    const relocations = [];
    let table = image.indexOf("Packed file is corrupt") + 22;
    for (let frame = 0; frame < 16; frame++) {
        const count = word(image, table);
        table += 2;
        for (let i = 0; i < count; i++, table += 2) {
            relocations.push(relocationAt(output, frame * 0x1000,
                word(image, table)));
        }
    }
    return { image: output, relocations, ip, cs, sp, ss };
}

function relocationAt(image, segment, offset) {
    const linear = segment * 16 + offset;
    return { linear, target: word(image, linear) };
}

/**
 * Reads the MZ executable, which must have the given SHA-256, and returns it,
 * along with a copy of its load image (for the NE segments, so that patches
 * never touch the MZ stub) and its relocations, where linear is an image offset
 * and target is the segment value there.
 */
function loadMZ(name, sourceHash) {
    const source = fs.readFileSync(new URL(`dos/bin/${name}.EXE`, TOOLS));
    const hash = crypto.createHash("sha256").update(source).digest("hex");
    if (hash !== sourceHash) {
        throw new Error(`unsupported ${name}.EXE (SHA-256 ${hash})`);
    }
    const image = Buffer.from(source.subarray(word(source, 0x08) * 16));
    const relocations = [];
    for (let i = 0; i < word(source, 0x06); i++) {
        const entry = word(source, 0x18) + i * 4;
        relocations.push(relocationAt(image, word(source, entry + 2),
            word(source, entry)));
    }
    return { source, image, relocations };
}

/**
 * Writes the NE executable, with the NE loader stub.  Each segment is { start, end, data, size,
 * extra }: its contents are image bytes start through end, followed by extra,
 * if any; size is its size in memory (0 means 64K; its contents' length if
 * omitted).  Every relocation applies to the segments containing it, and frames
 * maps each target value to a one-based segment number.
 */
function writeNE(name, { image, relocations, frames, segments, autoData,
    ip, cs, sp, ss }) {
    const bySegment = segments.map(() => []);
    for (const { linear, target } of relocations) {
        if (!frames.has(target)) {
            throw new Error(`no NE segment for MZ frame ${hex(target)}`);
        }
        const inSegments = segments.filter(segment =>
            linear >= segment.start && linear + 2 <= segment.end);
        if (!inSegments.length) {
            throw new Error(`no NE segment contains ${hex(linear)}`);
        }
        for (const segment of inSegments) {
            bySegment[segments.indexOf(segment)].push({
                offset: linear - segment.start,
                target: frames.get(target)
            });
        }
    }

    /*
     * Start with an empty stub, which stubNE replaces, and the NE header at 0040h.
     */
    const align = buffer => Buffer.concat(
        [buffer, Buffer.alloc((16 - buffer.length % 16) % 16)]);
    const stub = Buffer.alloc(0x40);
    const neOffset = stub.length;
    stub.writeUInt32LE(neOffset, 0x3c);

    const neHeader = Buffer.alloc(0x40 + segments.length * 8);
    neHeader.writeUInt16LE(0x454e, 0x00);       // NE signature
    neHeader.writeUInt16LE(0x0500, 0x02);       // linker version
    neHeader.writeUInt16LE(0x0008, 0x0c);       // protected mode only
    neHeader.writeUInt16LE(autoData, 0x0e);     // automatic data segment
    neHeader.writeUInt16LE(ip, 0x14);
    neHeader.writeUInt16LE(cs, 0x16);
    neHeader.writeUInt16LE(sp, 0x18);
    neHeader.writeUInt16LE(ss, 0x1a);
    neHeader.writeUInt16LE(segments.length, 0x1c);
    neHeader.writeUInt16LE(0x40, 0x22);         // segment table offset
    neHeader.writeUInt16LE(4, 0x32);            // 16-byte segment alignment

    let output = Buffer.concat([stub, neHeader]);
    segments.forEach((segment, i) => {
        output = align(output);
        const contents = Buffer.concat([
            image.subarray(segment.start, segment.end),
            segment.extra || Buffer.alloc(0)
        ]);
        const records = bySegment[i];
        const entry = neOffset + 0x40 + i * 8;
        output.writeUInt16LE(contents.length ? output.length / 16 : 0, entry);
        output.writeUInt16LE(contents.length, entry + 2);
        output.writeUInt16LE((segment.data ? 0x0001 : 0) |
            (records.length ? 0x0100 : 0), entry + 4);
        output.writeUInt16LE(segment.size ?? contents.length, entry + 6);
        output = Buffer.concat([output, contents]);
        if (records.length) {
            const list = Buffer.alloc(2 + records.length * 8);
            list.writeUInt16LE(records.length, 0);
            records.forEach((record, j) => {
                list[j * 8 + 2] = 2;            // 16-bit selector
                list[j * 8 + 3] = 4;            // additive, so no chain
                list.writeUInt16LE(record.offset, j * 8 + 4);
                list.writeUInt16LE(record.target, j * 8 + 6);
            });
            output = Buffer.concat([output, list]);
        }
    });

    output = stubNE(output, readStub());
    fs.mkdirSync(new URL("bd/bin/", TOOLS), { recursive: true });
    fs.writeFileSync(new URL(`bd/bin/${name}.EXE`, TOOLS), output);
    console.log(`${name}.EXE: ${output.length} bytes`);
}

/**
 * Returns a copy of an NE file with its stub replaced by the NE loader stub.
 *
 * The new MZ header has a header size of zero, so DOS loads the entire file, and
 * a file offset is an image offset.  Its minimum allocation covers what the stub
 * will need (it must agree with the stub's first step), plus its stack.  A stub
 * of a different size moves the rest of the file, by a multiple of the file's
 * alignment, so the NE header's file offsets must be adjusted, too.
 */
function stubNE(file, stub) {
    const STUB_STACK = 0x20;                    // paragraphs
    const offsetNE = file.readUInt32LE(0x3c);
    const header = file.subarray(offsetNE);
    if (word(header, 0) !== 0x454e) {
        throw new Error("no NE header");
    }
    const shift = word(header, 0x32) || 9;
    if (shift < 4) {
        throw new Error(`unsupported alignment shift ${shift}`);
    }
    const prefix = (0x40 + stub.length + 15) & ~15;
    const delta = Math.floor((offsetNE - prefix) / (1 << shift)) * (1 << shift);
    const newNE = offsetNE - delta;
    const output = Buffer.alloc(newNE + header.length);
    header.copy(output, newNE);
    stub.copy(output, 0x40);
    const entryNE = newNE + word(header, 0x22);
    const count = word(header, 0x1c);
    const autoData = word(header, 0x0e);
    const nonresident = header.readUInt32LE(0x2c);
    if (nonresident) {
        output.writeUInt32LE(nonresident - delta, newNE + 0x2c);
    }
    output.writeUInt32LE(0, newNE + 0x08);      // the file's CRC is now wrong
    let next = (entryNE + count * 8 + 15) >> 4;
    for (let i = 0; i < count; i++) {
        const entry = entryNE + i * 8;
        const sector = word(output, entry);
        let start = next;
        if (sector) {
            const moved = sector - delta / (1 << shift);
            output.writeUInt16LE(moved, entry);
            start = Math.max(next, moved << (shift - 4));
        }
        let size = word(output, entry + 6) || 0x10000;
        if (i + 1 === autoData) {
            size += word(header, 0x10) + word(header, 0x12);
        }
        next = start + ((size + 15) >> 4);
    }
    const image = (output.length + 15) >> 4;
    const stack = Math.max(next, image);
    const mz = output.subarray(0, 0x40);
    mz.writeUInt16LE(0x5a4d, 0x00);
    mz.writeUInt16LE(output.length % 512, 0x02);
    mz.writeUInt16LE((output.length + 511) >> 9, 0x04);
    mz.writeUInt16LE(stack + STUB_STACK - image, 0x0a);     // minimum
    mz.writeUInt16LE(stack + STUB_STACK - image, 0x0c);     // maximum
    mz.writeUInt16LE(stack, 0x0e);                          // SS
    mz.writeUInt16LE(STUB_STACK << 4, 0x10);                // SP
    mz.writeUInt16LE(0x40, 0x14);                           // IP
    mz.writeUInt16LE(0x40, 0x18);                           // relocation table
    mz.writeUInt32LE(newNE, 0x3c);
    return output;
}

const readStub = () => fs.readFileSync(new URL("bd/stub/NESTUB.BIN", TOOLS));

/**
 * Converts one of the C 5.10 compiler's passes, whose MZ image is EXEPACKed.
 *
 * Each frame that a relocation names is a separate NE segment, with the same
 * offsets, extended by the next frame's first paragraph (see MAPSYM), since a
 * segment can end in the paragraph where the next one starts.  The frames in
 * code are code segments, the rest are data, and the last one is DGROUP.
 *
 * Every pass contains Microsoft's 8087 emulator (which the compiler uses for
 * floating-point constants), in the last code segment, with a data segment of
 * its own, whose selector it loads from relocated instructions.  It can't run
 * at ring 3 as it is:
 *
 *   - The compiler's floating-point instructions are INT 34h through 3Dh, but
 *     ring 3 code can't issue or hook those.  It can use INT 3, so each of the
 *     instructions (see sites) begins with a one-byte INT 3 instead of an
 *     INT's first byte, and a handler for INT 3 moves the return address past
 *     the second byte, and jumps to the emulator's handler for it.  That takes
 *     one vector, in either mode, where the emulator took ten.
 *   - INT 3Dh's handler (FWAIT) replaces its INT with MOV AX,AX, in a code
 *     segment, so those are replaced here.
 *   - Two of its handlers begin with STI.  INT 3's handler restores the
 *     caller's flags with POPF instead, which never faults.
 *
 * The emulator's startup saves eleven vectors in its data segment and sets
 * ten, and its shutdown restores them; ours do the same for INT 3 alone, in
 * the same places (hook and unhook), using the first of those eleven slots.
 *
 * start and shrink are patchStartup's offsets.
 */
function convertPass({ source, image: packed }, { start, shrink, code, hook,
    hookLength, unhook, sites, patches }) {
    const unpacked = unpackExepack(source, packed);
    const { image, relocations } = unpacked;
    const sp = patchStartup(image, start, shrink, unpacked.sp);
    const frames = [...new Set(relocations.map(r => r.target))]
        .sort((a, b) => a - b);
    const segments = frames.map((frame, i) => ({
        start: frame * 16,
        end: i === frames.length - 1 ? image.length : frames[i + 1] * 16 + 16,
        data: !code.includes(frame)
    }));
    segments[segments.length - 1].size = 0;

    /*
     * The emulator's startup: MOV CX,11, MOV AX,3534h, MOV DI,saved, a loop
     * that gets the vectors, MOV DX, SI, and DI with the handlers for INT
     * 34h-3Bh, 3Ch, and 3Dh, and the code that sets them, ending with RET.
     */
    const emuFrame = code[code.length - 1];
    const emuSegment = segments[frames.indexOf(emuFrame)];
    const emu = emuFrame * 16;
    const saved = word(image, hook + 7);
    const handlers = [word(image, hook + 0x17), word(image, hook + 0x1a)];
    const handler = emuSegment.end - emuSegment.start;
    patch(image, hook, `
        b90b00 b83435 bf ${hexWord(saved)} cd21 40 891d 8c4502 83c704 e2f3
        ba ${hexWord(handlers[0])} be ${hexWord(handlers[1])}
    `, `
        b80335 cd21             // DOS_MSC_GETVEC, INT 3
        891e ${hexWord(saved)}  // mov [saved],bx
        8c06 ${hexWord(saved + 2)}  // mov [saved+2],es
        1e 0e 1f                // push ds / push cs / pop ds
        ba ${hexWord(handler)}  // mov dx,handler
        b80325 cd21             // DOS_MSC_SETVEC, INT 3
        1f                      // pop ds
        c3                      // ret
    `);
    patch(image, hook + hookLength - 6, "8bd7 cd21 1f c3");
    image.fill(0x90, hook + 0x1c, hook + hookLength);
    patch(image, unhook, `
        b90b00 b83425 bf ${hexWord(saved)} 1e c515 cd21 1f 40 83c704 e2f4 c3
    `, `
        1e                      // push ds
        c516 ${hexWord(saved)}  // lds dx,[saved]
        b80325 cd21             // DOS_MSC_SETVEC, INT 3
        1f                      // pop ds
        c3                      // ret
    `);
    patch(image, emu + handlers[0], "fb");
    patch(image, emu + handlers[1], "fb");

    const jump = (from, to) => `e9 ${hexWord(to - (from + 3))}`;
    emuSegment.extra = bytes(`
        55                      // push bp
        8bec                    // mov bp,sp
        50 53 1e                // push ax / push bx / push ds
        c55e02                  // lds bx,[bp+2] (the return address)
        8a07                    // mov al,[bx] (the INT's second byte)
        ff4602                  // inc word ptr [bp+2]
        1f 5b                   // pop ds / pop bx
        ff7606 9d               // push [bp+6] / popf (the caller's flags)
        3c3c                    // cmp al,3Ch
        58 5d                   // pop ax / pop bp
        7203                    // jb $+5
        ${jump(handler + 0x1a, handlers[1])}    // INT 3Ch
        ${jump(handler + 0x1d, handlers[0])}    // INT 34h-3Bh
    `);

    for (const [offset, original, replacement] of patches || []) {
        patch(image, offset, original, replacement);
    }
    for (const site of sites) {
        if (image[site] !== 0xcd || image[site + 1] < 0x34 ||
            image[site + 1] > 0x3d) {
            throw new Error(`unexpected bytes at ${hex(site)}`);
        }
        if (image[site + 1] === 0x3d) {
            image.writeUInt16BE(0x89c0, site);
        } else {
            image[site] = 0xcc;
        }
    }
    return {
        image,
        relocations,
        frames: new Map(frames.map((frame, i) => [frame, i + 1])),
        segments,
        autoData: frames.length,
        ip: unpacked.ip,
        cs: frames.indexOf(unpacked.cs) + 1,
        sp,
        ss: frames.length
    };
}

const PROGRAMS = [

    /*
     * MASM 4.00
     */
    {
        name: "MASM",
        hash: "6a32bdafb3a79ad9bfa8bfc92762bd7f450baaca242ef0e1c87951ae83df4c52",
        convert({ source, image }) {
            const sp = patchStartup(image, 0xdd6d, 0xddd4, word(source, 0x10));

            /*
             * Use a copy of the banner with room for "BD", in unused zeros.
             */
            image.write("Microsoft (R) Macro Assembler  Version 4.00BD\0",
                0x12e80 + 0x0900, "ascii");
            patch(image, 0x8822, "b81406", "b80009");

            /*
             * MZ relocation frames reveal MASM's logical segments.  Its two code
             * segments overlap by design, as do the end of the second code
             * segment and the beginning of the first data segment.
             */
            return {
                frames: new Map([
                    [0x0fb3, 2], [0x1054, 3], [0x1119, 4], [0x12a2, 5],
                    [0x12e8, 6]
                ]),
                segments: [
                    { start: 0x00000, end: 0x0fb30 },
                    { start: 0x0fb30, end: 0x10543, size: 0x00a13 },
                    { start: 0x10540, end: 0x11190, data: true },
                    { start: 0x11190, end: 0x12a20, data: true },
                    { start: 0x12a20, end: 0x12e80, data: true },
                    { start: 0x12e80, end: 0x1463e, size: 0, data: true }
                ],
                autoData: 6,
                ip: 0xdd6a,
                cs: 1,
                sp,
                ss: 6
            };
        }
    },

    /*
     * MAKE 4.07 (from C 5.10)
     *
     * The MZ image is EXEPACKed.  It's a small-model C program: one code
     * segment, a segment of far messages, and DGROUP.
     */
    {
        name: "MAKE",
        hash: "575b32ee118e82bb1d5c745abfdd9987b6c08775bc3316dc0f7b14004794ee67",
        convert({ source, image: packed }) {
            const unpacked = unpackExepack(source, packed);
            const { image, relocations } = unpacked;
            const sp = patchStartup(image, 0x1c61, 0x1ca3, unpacked.sp);

            /*
             * Before DOS 3.00, the C run-time's EXEC helper saves SS, SP, DS,
             * and two words of its data in its code segment, which is read-only
             * in protected mode, and restores them afterward.  BASIC-DOS
             * preserves them, as DOS 3.00 does, so always skip both.
             */
            patch(image, 0x48dd, "7d21", "eb21");
            patch(image, 0x4930, "7d21", "eb21");

            /*
             * The same helper builds EPB_ENVSEG as DS + (offset >> 4), for a copy
             * of the environment in MAKE's data segment, but that sum isn't a
             * selector, and the child faults when it loads it.  MAKE never changes
             * its environment, so pass zero, which makes the child share MAKE's.
             * All the child loses is the copy's ;C_FILE_INFO entry, which programs
             * that COMMAND runs don't get either.
             */
            patch(image, 0x48a6, "8cd8 8b5e0a b104 d3eb 03c3", "33c0");

            /*
             * MAKE warns about every target that doesn't exist yet (U4000), which
             * is every target in a clean build, so skip the warning (and the
             * flush of stdout before it).
             */
            patch(image, 0x0c2a, "b81006 50 e83718 83c402 ff7402 b8a00f 50 2bc0" +
                " 50 e807fb 83c406", "eb18");

            /*
             * MAKE redirects a command's input and output itself ("<" and ">"),
             * with DOS function 46h, which BASIC-DOS doesn't have.  Treat both
             * like "|" instead, which runs the whole command with COMMAND /C
             * (as MAKE 4.02 did).
             */
            patch(image, 0x12d8, "7434", "7471");
            patch(image, 0x12dd, "7473", "746c");

            /*
             * Three unused bytes follow the banner's format string, which is
             * room for "BD".
             */
            const banner = image.indexOf("%s 4.07\n\0\0\0\0", 0x5500);
            if (banner < 0) {
                throw new Error("banner not found");
            }
            image.write("%s 4.07BD\n\0", banner, "latin1");

            /*
             * The banner starts with a blank line and ends with one, which is
             * two between one MAKE's output and the next, so skip the first.
             */
            patch(image, 0x1c24, "b8d406", "b8d506");

            /*
             * MZ relocation frames reveal the components that LINK combined in
             * DGROUP.  Its 0554h frame starts 40h bytes after the 0550h group base;
             * NE has no groups, so combine both frames in the automatic data
             * segment and adjust the two far-pointer offsets that were relative to
             * the later frame.  The far messages' frame (0510h) starts in the code
             * segment's last paragraph, which their segment repeats.
             */
            for (const { linear, target } of relocations) {
                if (target === 0x0554) {
                    image.writeUInt16LE(word(image, linear - 2) + 0x40,
                        linear - 2);
                }
            }
            return {
                image,
                relocations,
                frames: new Map([[0x0510, 2], [0x0550, 3], [0x0554, 3]]),
                segments: [
                    { start: 0, end: 0x5104 },
                    { start: 0x5100, end: 0x5500, data: true },
                    { start: 0x5500, end: image.length, size: 0, data: true }
                ],
                autoData: 3,
                ip: unpacked.ip,
                cs: 1,
                sp,
                ss: 3
            };
        }
    },

    /*
     * LINK 5.01.17 (Windows 3.1 DDK)
     *
     * A medium-model C program, with two code segments (frames 0 and FC6h), a
     * far data segment (its messages, at 1545h), and DGROUP (1712h).  Each code
     * segment's last function runs into the next frame's first paragraph.
     */
    {
        name: "LINK",
        hash: "a0ca9ccca97dc1b6f597cf9f6ff8a3f0807dddbd0b552635e0f77754fbdfab71",
        convert({ source, image }) {
            const sp = patchStartup(image, 0x13b59, 0x13b9e, word(source, 0x10));

            /*
             * The /EXEPACK code reaches two parts of DGROUP, the header of the
             * unpacker that it writes (at AB0h) and three of its variables (at
             * 918h), through a table of frames inside DGROUP (17BDh and 1716h),
             * using offsets from those frames.  An NE segment for such a frame
             * would be a separate copy of the bytes, so the table gets DGROUP's
             * selector instead, and each of those offsets (the last word of
             * each instruction here) moves up by its frame's distance from
             * DGROUP.
             */
            const dgroup = 0x1712;
            for (const [frame, sites] of [
                [0x1716, [
                    [0x11adf, "26a1dc08"],      // mov ax,es:[8DCh]
                    [0x11b79, "26ff36d808"],    // push es:[8D8h]
                    [0x11c74, "26a1da08"]       // mov ax,es:[8DAh]
                ]],
                [0x17bd, [
                    [0x11a7d, "26a30c00"],      // mov es:[0Ch],ax
                    [0x11b30, "26a30000"],      // mov es:[0],ax
                    [0x11b3b, "26a30200"],      // mov es:[2],ax
                    [0x11b46, "2601060600"],    // add es:[6],ax
                    [0x11b52, "26a30800"],      // mov es:[8],ax
                    [0x11b5d, "26a30a00"],      // mov es:[0Ah],ax
                    [0x11b69, "26a10600"],      // mov ax,es:[6]
                    [0x11bf2, "26a10600"],      // mov ax,es:[6]
                    [0x11c2e, "26a10600"],      // mov ax,es:[6]
                    [0x11c53, "2603060c00"],    // add ax,es:[0Ch]
                    [0x11c61, "26a10c00"]       // mov ax,es:[0Ch]
                ]]
            ]) {
                for (const [site, original] of sites) {
                    const moved = bytes(original);
                    const last = moved.length - 2;
                    moved.writeUInt16LE(word(moved, last) +
                        (frame - dgroup) * 16, last);
                    patch(image, site, original, moved.toString("hex"));
                }
            }

            /*
             * The symbol allocator gets 32K blocks from DOS, and while they
             * lie within 64K of the first block, it returns pointers relative
             * to that block's segment, computed from the difference between
             * the two segments, and searches the symbols with near pointers.
             * Taking its other path from the start (the one it switches to
             * when a block is out of range) makes every pointer the block's
             * own segment and offset, and the searches use far pointers.
             */
            patch(image, 0xd0f4, "752a", "eb2a");   // jnz -> jmp

            /*
             * The only intdosx() call (a read) never sets the SREGS es field,
             * so intdosx() would load whatever is on the stack into ES; load
             * it from the DS field instead, as a selector must be valid.
             */
            patch(image, 0x13e2a, "8e058e5d06", "8e5d061e07");

            /*
             * The banner ends with its version, and the copyright line that
             * follows it has two spaces before "All rights reserved", and a
             * byte of padding after it, so moving the copyright line up two
             * bytes, without one of those spaces, makes room for "BD".
             */
            const text = string => Buffer.from(string, "latin1")
                .toString("hex");
            const banner = "\r\nMicrosoft (R) Segmented-Executable Linker" +
                "  %s 5.01.17";
            const copyright = "\r\nCopyright (C) Microsoft Corp 1984-1988.";
            const tail = " %s.\r\n\r\n\0";
            patch(image, dgroup * 16 + 0x182a,
                text(`${banner}\0${copyright} ${tail}\0`),
                text(`${banner}BD\0${copyright}${tail}`));
            patch(image, 0x12b25, "b86218", "b86418");  // mov ax,copyright

            return {
                frames: new Map([[0, 1], [0x0fc6, 2], [0x1545, 3],
                    [dgroup, 4], [0x1716, 4], [0x17bd, 4]]),
                segments: [
                    { start: 0, end: 0xfc70 },
                    { start: 0xfc60, end: 0x15460 },
                    { start: 0x15450, end: dgroup * 16, data: true },
                    { start: dgroup * 16, end: image.length, size: 0,
                      data: true }
                ],
                autoData: 4,
                ip: word(source, 0x14),
                cs: 2,
                sp,
                ss: 4
            };
        }
    },

    /*
     * EXEMOD 4.02 (from C 5.10)
     */
    {
        name: "EXEMOD",
        hash: "efe11a2f61d257c2737ca0ab2b731fd9e2ddcf0f06bb79e77aa6cefdb4c0c399",
        convert({ source, image }) {
            const sp = patchStartup(image, 0x0875, 0x08b7, word(source, 0x10));

            /*
             * A spare byte follows each of the two message prefixes that precede
             * the banner, so move the second prefix down by one byte and the banner
             * by two, which makes room for "BD", and adjust the one reference to
             * each (the banner's skips the blank line that it starts with, as
             * MAKE's does).
             */
            const codeEnd = 0x2450;
            const prefix = "EXEMOD : error U%04d: ";
            const banner = "\nMicrosoft (R) EXE File Header Utility  Version 4.02";
            if (image.indexOf(prefix + "\0\0" + banner + "\n\0", codeEnd) !==
                codeEnd + 0x578) {
                throw new Error("unexpected banner offset");
            }
            image.write(prefix + "\0" + banner + "BD\n\0", codeEnd + 0x577,
                "latin1");
            patch(image, 0x07bd, "b87805", "b87705");
            patch(image, codeEnd + 0x4c, "9005", "8f05");

            return {
                frames: new Map([[0x0245, 2]]),
                segments: [
                    { start: 0, end: codeEnd },
                    { start: codeEnd, end: image.length, size: 0, data: true }
                ],
                autoData: 2,
                ip: 0x0868,
                cs: 1,
                sp,
                ss: 2
            };
        }
    },

    /*
     * MAPSYM 4.00
     *
     * The MZ image is EXEPACKed, so the NE segments come from its unpacked image.
     */
    {
        name: "MAPSYM",
        hash: "fbc2a5f04b944de86011fd3161ef28e88c4b1462d3358d75eeef56f98b9694e6",
        convert({ source, image: packed }) {
            const unpacked = unpackExepack(source, packed);
            const { image, relocations } = unpacked;

            /* Its C run-time is in the code segment at frame 01A0h. */
            const sp = patchStartup(image, 0x1a38, 0x1a9f, unpacked.sp);

            /*
             * This is a large-model program, whose code is in many segments, and
             * the near jumps and tables in each are relative to its frame, so each
             * frame that a relocation names stays a separate NE segment, with the
             * same offsets.  A frame's code can extend into the next frame's first
             * paragraph (a frame is its segment's start rounded down), hence the
             * extra 16 bytes in each.
             *
             * Two frames aren't code: 03BAh is a zero-filled far data segment, and
             * 12A0h is DGROUP.
             */
            const farData = 0x03ba, dgroup = 0x12a0;
            const codeFrames = [...new Set(relocations.map(r => r.target))]
                .filter(frame => frame < farData)
                .sort((a, b) => a - b);
            const segments = codeFrames.map((frame, i) => ({
                start: frame * 16,
                end: Math.min((codeFrames[i + 1] ?? farData) * 16 + 16,
                    farData * 16)
            }));

            /*
             * Put the banner in the first code segment, instead of DGROUP, which
             * has no room for "BD".  PRINTF takes a far pointer, so PUSH CS comes
             * first, and it's the MOV that gets the banner's new offset.
             */
            segments[0].extra = Buffer.from(
                "Microsoft (R) Symbol File Generator  Version 4.00BD\n\0",
                "ascii");
            patch(image, 0x153a, "b87915 1e 50",
                `0e b8 ${hexWord(segments[0].end)} 50`);

            segments.push(
                { start: farData * 16, end: farData * 16,
                  size: (dgroup - farData) * 16, data: true },
                { start: dgroup * 16, end: image.length, size: 0, data: true }
            );
            const frames = new Map(codeFrames.map((frame, i) => [frame, i + 1]));
            frames.set(farData, codeFrames.length + 1);
            frames.set(dgroup, codeFrames.length + 2);

            return {
                image,
                relocations,
                frames,
                segments,
                autoData: frames.get(dgroup),
                ip: unpacked.ip,
                cs: frames.get(unpacked.cs),
                sp,
                ss: frames.get(dgroup)
            };
        }
    },

    /*
     * MASM 5.10B (Windows 3.1 DDK)
     *
     * The MZ image is EXEPACKed, and it's a large-model C program with the same
     * C run-time as MAPSYM.
     */
    {
        name: "MASM5",
        hash: "e8a09ca1b6f5c42162ac44f6278e715490e257720f5f8a3849f999d8cc2ffc3d",
        convert({ source, image: packed }) {
            const unpacked = unpackExepack(source, packed);
            const { image, relocations } = unpacked;
            const sp = patchStartup(image, 0x12319, 0x1235e, unpacked.sp);

            /*
             * The banner (in the listing header, too) is the SCCS string less its
             * last 20 characters (the date), so "BD" replaces the space before it.
             */
            patch(image, 0x1b15f, "422041", "424441");

            /*
             * Each frame that a relocation names stays a separate NE segment,
             * with the same offsets, extended by the next frame's first paragraph
             * (see MAPSYM).  Frames 1640h through 19BDh are far data, and 1A2Eh
             * is DGROUP.
             */
            const dgroup = 0x1a2e;
            const frames = [...new Set(relocations.map(r => r.target))]
                .sort((a, b) => a - b);
            const segments = frames.map((frame, i) => ({
                start: frame * 16,
                end: frame === dgroup ? image.length :
                    Math.min(frames[i + 1] * 16 + 16, dgroup * 16),
                data: frame >= 0x1640
            }));
            segments[segments.length - 1].size = 0;
            return {
                image,
                relocations,
                frames: new Map(frames.map((frame, i) => [frame, i + 1])),
                segments,
                autoData: frames.length,
                ip: unpacked.ip,
                cs: frames.indexOf(unpacked.cs) + 1,
                sp,
                ss: frames.length
            };
        }
    },

    /*
     * CL 5.10 (the C compiler's driver)
     *
     * The MZ image is EXEPACKed.  It's a small-model C program: one code
     * segment, and DGROUP.
     */
    {
        name: "CL",
        hash: "cad40cef732beea3455225fbd62286c664166db7c3f87e2402e22b2e3f107771",
        convert({ source, image: packed }) {
            const unpacked = unpackExepack(source, packed);
            const { image, relocations } = unpacked;
            const sp = patchStartup(image, 0x3faf, 0x3ff0, unpacked.sp);

            /*
             * CL changes each "\\" in an include directory to "/", which
             * BASIC-DOS doesn't accept in a path, so both loops that do that
             * store the "\\" they found (see C1, too).
             */
            patch(image, 0x271f, "c6052f", "c6055c");
            patch(image, 0x2ebd, "c6042f", "c6045c");

            /*
             * Before DOS 3.00, the C run-time's EXEC helper saves SS, SP, DS,
             * and two words of its data in its code segment, which is read-only
             * in protected mode, and restores them afterward.  BASIC-DOS
             * preserves them, as DOS 3.00 does, so always skip both.
             */
            patch(image, 0x651b, "7d21", "eb21");
            patch(image, 0x656e, "7d21", "eb21");

            /*
             * The helper's EPB_ENVSEG isn't a selector (see MAKE), but CL
             * passes each compiler pass its arguments in the environment, so
             * the pass can't share CL's.  A helper at the end of the code
             * segment copies the new environment to a block of its own, whose
             * segment (or 0, without the memory) becomes EPB_ENVSEG, and
             * another, in place of the DOS version check that no longer
             * matters, frees the block when the pass ends.
             */
            const codeEnd = 0x65f0;
            const copyEnv = bytes(`
                56 57 06                // push si / push di / push es
                8b760a                  // mov si,[bp+0Ah] (the environment)
                1e 07                   // push ds / pop es
                8bfe                    // mov di,si
                33c0                    // xor ax,ax
                b9ffff                  // mov cx,-1
                f2ae                    // repne scasb (each string's end)
                ae                      // scasb (the last one?)
                75fb                    // jne $-3
                2bfe                    // sub di,si
                8bcf                    // mov cx,di (its length)
                8d5d0f                  // lea bx,[di+15]
                d1eb d1eb d1eb d1eb     // shr bx,1 (4 times)
                b448 cd21               // DOS_MEM_ALLOC
                7208                    // jc $+10
                8ec0                    // mov es,ax
                33ff                    // xor di,di
                f3a4                    // rep movsb
                eb02                    // jmp $+4
                33c0                    // xor ax,ax
                07 5f 5e                // pop es / pop di / pop si
                c3                      // ret
            `);
            const freeEnv = bytes(`
                368e063013              // mov es,ss:[1330h] (EPB_ENVSEG)
                8cc0                    // mov ax,es
                85c0                    // test ax,ax
                7404                    // jz $+6
                b449 cd21               // DOS_MEM_FREE
                c3                      // ret
            `);
            patch(image, 0x64e4, "8cd8 8b5e0a b104 d3eb 03c3",
                nearCall(0x64e4, codeEnd));
            patch(image, 0x6566, "b430 cd21 3c03",
                nearCall(0x6566, codeEnd + copyEnv.length));

            /*
             * CL prints its banner's name and version with an fputs call (to
             * stderr, which isn't buffered); a helper in its place makes the
             * same call, and then writes "BD".
             */
            const writer = codeEnd + copyEnv.length + freeEnv.length;
            const writeBanner = bytes(`
                55 8bec                 // push bp / mov bp,sp
                ff7606 ff7604           // push [bp+6] / push [bp+4]
                ${nearCall(writer + 9, 0x3710)} // call fputs
                83c404                  // add sp,4
                1e                      // push ds
                0e 1f                   // push cs / pop ds
                ba ${hexWord(writer + 34)}      // mov dx,"BD"
                b9 0200                 // mov cx,2
                bb 0200                 // mov bx,stderr
                b4 40                   // mov ah,40h
                cd 21                   // int 21h
                1f 5d                   // pop ds / pop bp
                c3                      // ret
            `);
            patch(image, 0x267c, "e89110", nearCall(0x267c, writer));

            /*
             * The 0663h frame starts 40h bytes after DGROUP's (see MAKE).
             */
            for (const { linear, target } of relocations) {
                if (target === 0x0663) {
                    image.writeUInt16LE(word(image, linear - 2) + 0x40,
                        linear - 2);
                }
            }
            return {
                image,
                relocations,
                frames: new Map([[0x0000, 1], [0x065f, 2], [0x0663, 2]]),
                segments: [
                    { start: 0, end: codeEnd,
                      extra: Buffer.concat([copyEnv, freeEnv, writeBanner,
                        Buffer.from("BD", "ascii")]) },
                    { start: codeEnd, end: image.length, size: 0, data: true }
                ],
                autoData: 2,
                ip: unpacked.ip,
                cs: 1,
                sp,
                ss: 2
            };
        }
    },

    /*
     * C1, C2, and C3 5.10 (the C compiler's passes)
     *
     * C1 joins each include directory and a file's name with "/", which
     * BASIC-DOS doesn't accept in a path, so it stores "\\" instead.
     */
    {
        name: "C1",
        hash: "8d33c6d87aa74b042b7d7cb01a23241c4cc3b1b8b446b8f1548bd167e3c7bf62",
        convert: mz => convertPass(mz, {
            start: 0x13f01,
            shrink: 0x13f46,
            code: [0x0000, 0x050d, 0x1345],
            hook: 0x16e23,
            hookLength: 0x38,
            unhook: 0x16e5b,
            patches: [[0x155e, "c647ff2f", "c647ff5c"]],
            sites: [
                0x135a5, 0x135ad, 0x135f6, 0x13630, 0x1366a, 0x136a4, 0x136d8,
                0x136db, 0x136ea, 0x13703, 0x13706, 0x13712, 0x13728, 0x13746,
                0x13764, 0x13782, 0x13793, 0x1379f, 0x137b5, 0x137b8, 0x137bb,
                0x137c0, 0x137c2, 0x137cf, 0x137d2, 0x137e3, 0x137ef, 0x1380b,
                0x1380e, 0x13813, 0x1381d, 0x13820, 0x1385a, 0x1385d, 0x13862,
                0x1386c, 0x1386f, 0x138ab, 0x138ae, 0x138b1, 0x138b6, 0x138e0,
                0x138e3, 0x138ed, 0x138f4, 0x13900, 0x13903, 0x13909, 0x1390c,
                0x1390f, 0x13914, 0x1391d, 0x13921, 0x13924, 0x13927, 0x1392c,
                0x13931, 0x1393e, 0x13943, 0x13948, 0x13952, 0x139a3, 0x139a8,
                0x139ba, 0x139bf, 0x13ae0, 0x13ae3, 0x13ae6, 0x13aeb, 0x13aee,
                0x13af3, 0x13afc, 0x13aff, 0x13b0e, 0x13b80, 0x13c18, 0x13c1b,
                0x13e96, 0x13e9a, 0x16215, 0x16218, 0x1621d, 0x16220, 0x16224,
                0x16283, 0x16287, 0x1628a, 0x16c36, 0x16c3b, 0x16c45, 0x16c4a,
                0x16c4d, 0x16c50, 0x16c53, 0x16c8b, 0x16c8f, 0x16c92, 0x16c97,
                0x16ca4, 0x16ca8, 0x16cac, 0x16caf, 0x16cb4
            ]
        })
    },
    {
        name: "C2",
        hash: "a513c98bc2ce11bd00901b560252b5727ab9b6bacd9319b9eaba08f9e314b99b",
        convert: mz => convertPass(mz, {
            start: 0x16b6f,
            shrink: 0x16bb4,
            code: [0x0000, 0x0f54, 0x1e74],
            hook: 0x22e23,
            hookLength: 0x38,
            unhook: 0x22e5b,
            sites: [
                0x166b0, 0x166b3, 0x166b6, 0x166b9, 0x166bd, 0x166e0, 0x166e3,
                0x166e6, 0x1671a, 0x1671d, 0x16720, 0x16754, 0x16757, 0x1675a,
                0x1678e, 0x16791, 0x16794, 0x167c5, 0x167c8, 0x167d7, 0x167ed,
                0x167f0, 0x167ff, 0x16815, 0x16833, 0x16851, 0x1687a, 0x1689c,
                0x168a5, 0x168b1, 0x168ca, 0x168cd, 0x168d2, 0x168dd, 0x168e2,
                0x168e6, 0x1690c, 0x1690f, 0x16912, 0x16917, 0x16919, 0x16926,
                0x16929, 0x16932, 0x1693e, 0x16957, 0x1695a, 0x1695d, 0x16960,
                0x16965, 0x1696f, 0x16972, 0x169a6, 0x169a9, 0x169ac, 0x169af,
                0x169b4, 0x169be, 0x169c1, 0x169f7, 0x169fa, 0x169fd, 0x16a00,
                0x16a03, 0x16a08, 0x16a32, 0x16a37, 0x16a42, 0x16a47, 0x16a4a,
                0x16a56, 0x16a5d, 0x16a69, 0x16a6c, 0x16a72, 0x16a75, 0x16a78,
                0x16a7d, 0x16a86, 0x16a8a, 0x16a8d, 0x16a90, 0x16a95, 0x16a9a,
                0x16aa6
            ]
        })
    },

    /*
     * C3's emulator is the only one that looks for an 8087, which its
     * handlers would then use by replacing each INT with the instruction it
     * stands for, so its test never finds one.
     */
    {
        name: "C3",
        hash: "c1269628534d5deb48171ba9e42f761dcb1c28a0087c73780db0ee2e4352e6fa",
        convert: mz => convertPass(mz, {
            start: 0x14873,
            shrink: 0x148b8,
            code: [0x0000, 0x0d56],
            hook: 0x18b66,
            hookLength: 0x48,
            unhook: 0x18bae,
            patches: [[0x18a9f, "59 40 f7065800bfb8", "59 90 f7065800bfb8"]],
            sites: [
                0x0b61f, 0x0b627, 0x0b62a, 0x0c565, 0x0c56e, 0x0c571, 0x0c5a8,
                0x0c5b1, 0x0c5b4, 0x17987, 0x1798a, 0x1798f, 0x17992, 0x17996,
                0x179f5, 0x179f9, 0x179fc, 0x18262, 0x18267, 0x18271, 0x18276,
                0x18279, 0x1827c, 0x1827f, 0x182b7, 0x182bb, 0x182be, 0x182c3,
                0x182d0, 0x182d4, 0x182d8, 0x182db, 0x182e0, 0x1851d, 0x18521,
                0x18592, 0x18597, 0x185a1, 0x185fb, 0x18600, 0x18612, 0x18617,
                0x1876a, 0x1876d, 0x18770, 0x18775, 0x18778, 0x1877d, 0x18786,
                0x18789, 0x1878c, 0x18791, 0x187ac, 0x1881e, 0x188b8, 0x188bb,
                0x188be, 0x188c3
            ]
        })
    },

    /*
     * EXE2BIN (MS-DOS 3.20)
     */
    {
        name: "EXE2BIN",
        hash: "3bce593d0d4f015677515c9a0adcc9ab9a66cfbb89641cff7e97843228adf77a",
        convert({ image }) {

            /*
             * EXE2BIN insists on DOS 3.20 exactly, which BASIC-DOS accommodates by
             * recognizing its version check (see DOS_MSC_GETVER).  That's
             * unnecessary here, so always take the branch for the right version.
             */
            patch(image, 0x000d, "7411", "eb11");

            /*
             * The program's file buffer becomes its own 64K NE segment, so there's
             * no need to compare the end of the program (a selector plus a size)
             * with the end of memory.  The buffer can't overflow, because EXE2BIN
             * rejects a larger program.
             */
            patch(image, 0x021e, "03d5 3bd3 7783");

            /*
             * A fixup's segment is relative to the buffer, which is one selector,
             * so add it to the offset, in a helper at the end of the code segment.
             * CX is still 4, from reading the fixup.
             */
            const codeEnd = 0x03a0;
            const fixup = bytes(`
                8b3e4201                // mov di,[142h]
                a14401                  // mov ax,[144h]
                d3e0                    // shl ax,cl
                03f8                    // add di,ax
                8ec3                    // mov es,bx
                c3                      // ret
            `);
            patch(image, 0x030b, "8b3e4201 a14401 03c3 8ec0",
                nearCall(0x030b, codeEnd));

            /*
             * EXE2BIN ends by returning to PSP:0000h, but the PSP's selector isn't
             * code in protected mode, so it starts in a helper instead of with its
             * PUSH DS, XOR AX,AX, and PUSH AX, to return to an INT 21h exit.
             */
            const exit = codeEnd + fixup.length;
            const start = exit + 5;

            /*
             * The print routines keep their state in their code segment (offsets
             * 0Ah through 47h), which is read-only in protected mode.  Put a copy
             * at the same offsets of the stack segment, below the stack, and make
             * them use SS instead of CS.
             */
            const printStart = 0x0770;
            const printData = 0x48;
            for (const offset of [
                0x07ed, 0x07f2, 0x07f8, 0x07fd, 0x0829, 0x0831, 0x083b, 0x0840,
                0x0849, 0x0850, 0x0857, 0x0882, 0x0888, 0x0892, 0x089c, 0x08ab,
                0x08bd, 0x08c6, 0x08df, 0x08e7, 0x0916, 0x092c, 0x0931, 0x0960,
                0x0971, 0x0979, 0x0990, 0x09a8, 0x09cf, 0x09d3, 0x09d7, 0x09db,
                0x09df, 0x09e5
            ]) {
                patch(image, offset, "2e", "36");
            }
            for (const offset of [0x07c2, 0x0982, 0x09ae]) {
                patch(image, offset, "0e", "16");
            }

            const stack = 0x016a;
            return {
                frames: new Map([[0x0039, 2], [0x0077, 4], [0x009f, 5]]),
                segments: [
                    { start: 0, end: codeEnd,
                      extra: Buffer.concat([fixup, bytes(`
                        b8004c cd21             // exit: mov ax,4C00h; int 21h
                        0e                      // start: push cs
                        b8 ${hexWord(exit)}     // mov ax,exit
                        50                      // push ax
                        33c0                    // xor ax,ax
                        e9 ${hexWord(4 - (start + 10))}
                      `)]) },
                    { start: 0x0390, end: 0x0610, data: true },
                    { start: printStart, end: printStart + printData,
                      size: printData + stack, data: true },
                    { start: printStart, end: image.length },
                    { start: 0, end: 0, size: 0, data: true }
                ],
                autoData: 2,
                ip: start,
                cs: 1,
                sp: printData + stack,
                ss: 3
            };
        }
    }
];

if (process.argv[2] === "--stub") {
    const [input, output] = process.argv.slice(3);
    const result = stubNE(fs.readFileSync(input), readStub());
    fs.writeFileSync(output, result);
    console.log(`${output}: ${result.length} bytes`);
} else {
    for (const { name, hash, convert } of PROGRAMS) {
        const mz = loadMZ(name, hash);
        writeNE(name, { ...mz, ...convert(mz) });
    }
}
