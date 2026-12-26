---
layout: page
title: PRIMES on an IBM PC AT Running BASIC-DOS
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-ega-640kb.json
    autoType: PRIMES\r
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, an Enhanced Color Display, a 20Mb hard disk, and an empty 62Mb hard disk.  It boots BASIC-DOS from the hard disk and runs [PRIMES.BAS](PRIMES.BAS), which prints the primes below 1000 (type `PRIMES` followed by a larger limit to see more).

{% include machine.html id="ibm5170" %}

{% include_relative README.md %}
