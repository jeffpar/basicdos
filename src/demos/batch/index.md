---
layout: page
title: Batch Files on an IBM PC AT Running BASIC-DOS
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-ega-640kb.json
    autoType: PIPES\r
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, an Enhanced Color Display, a 20Mb hard disk, and an empty 62Mb hard disk.  It boots BASIC-DOS from the hard disk, whose CONFIG.BD runs [HELLO.BAT](HELLO.BAT), and then runs [PIPES.BAT](PIPES.BAT).  Type `HELLO` or `PIPES` to run them again.

{% include machine.html id="ibm5170" %}

{% include_relative README.md %}
