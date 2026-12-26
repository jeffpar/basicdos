---
layout: page
title: PAINT on an IBM PC AT Running BASIC-DOS
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-ega-640kb.json
    autoType: PAINT\r
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, an Enhanced Color Display, a 20Mb hard disk, an empty 62Mb hard disk, and a serial mouse on COM1.  It boots BASIC-DOS from the hard disk and runs [PAINT.BAS](PAINT.BAS), which draws with the mouse.

{% include machine.html id="ibm5170" %}

{% include_relative README.md %}
