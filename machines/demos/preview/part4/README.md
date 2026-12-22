---
layout: page
title: BASIC-DOS Preview
permalink: /machines/demos/preview/part4/
redirect_from:
  - /demos/preview/part4/
  - /preview/part4/
machines:
  - id: ibm5150-2
    type: pcx86
    config: /machines/pcx86/ibm/5150/ibm-5150-cga-128kb.json
    autoMount:
      A: "BASIC-DOS 40-Column Demo"
  - id: ibm5150-3
    type: pcx86
    config: /machines/pcx86/ibm/5150/ibm-5150-cga-128kb.json
    autoMount:
      A: "BASIC-DOS 80-Column Demo"
    autoType: START\r
---

### Part 4: Pipes and Sessions

The two machines below each run two *foreground* sessions on the same screen.  The first boots the `BASICDOS-360K-D40` diskette, whose CONFIG.SYS defines two 40-column sessions side by side.  The second boots the `BASICDOS-360K-D80` diskette, whose CONFIG.SYS defines two 80-column sessions, one above the other, and runs `START` to list both sessions.

{% include machine.html id="ibm5150-2" %}

{% include machine.html id="ibm5150-3" %}

In the first machine, use **SHIFT-TAB** to toggle keyboard focus between the sessions, and notice how the border changes to indicate which session has focus.  Its second session runs `DIR` and then waits for a command; try `DIR | TR a-z A-Z`.

In PC DOS, pipes require a writable disk with enough disk space to contain the entire pipe output; in other words, pipe operations are really just "faked" using temporary files.  BASIC-DOS doesn't need any disk space for pipes, thanks to two features that PC DOS never included:

 1. A PIPE driver
 2. Background sessions

For a command such as:

    TYPE PRIMES.BAS | TR a-z A-Z

the interpreter opens a `PIPE` handle to create a FIFO queue and passes the handle as STDIN for a new background session running TR.COM, a BASIC-DOS I/O filter program that translates characters (here, from lower-case to upper-case).  Pipelines can have any number of filters (eg, `DIR | SORT | MORE`), the filters run *simultaneously*, and the amount of piped data is unlimited.  BASIC-DOS includes FIND, MORE, SORT, TEE, TR, and WC filters, and output can be redirected with `>` and `>>` at the end of any command or pipeline.

### What is a Session?

BASIC-DOS supports a tasking unit known as a "session".  Sessions represent separate execution environments, each of which can run a separate DOS program. Each program can open its own files, allocate its own memory, define its own signal handlers, etc, and BASIC-DOS smoothly multitasks between them.

BASIC-DOS maintains session state using internal structures called Session Control Blocks (SCBs).  These contain all per-session kernel state, including the session's current drive and directories, its handles, and its CTRL-C and critical error handlers.  `KILL` alone lists every session's number, console, and program, and `KILL` *n* can end any of them (see `HELP KILL`).

Sessions can run entirely in the *background*, or they can be assigned to specific regions of the screen, like the *foreground* sessions in the machines above.

### Next: [Part 5: Were Dual Monitors Ever This Cool?](../part5/)
