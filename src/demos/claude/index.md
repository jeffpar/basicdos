---
layout: page
title: CLAUDE on an IBM PC AT Running BASIC-DOS
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-ega-640kb.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, an Enhanced Color Display, a 20Mb hard disk, and an empty 62Mb hard disk.  It boots BASIC-DOS from the hard disk and has a modem on COM2 that calls Claude.  Type `CLAUDE` followed by a question (eg, `CLAUDE tell me about BASIC-DOS`), and paste your API key when it asks for one.

{% include machine.html id="ibm5170" %}
{% include modem.html id="ibm5170" %}

{% include_relative README.md %}
