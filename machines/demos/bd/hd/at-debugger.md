---
layout: page
title: BASIC-DOS on an IBM PC AT with 20Mb Hard Disk and Debugger
permalink: /machines/demos/bd/hd/at/debugger/
redirect_from:
  - /demos/bd/hd/at/debugger/
  - /demos/hd/at/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-ega-2mb.json
    debugger: true
---

{% include machine.html id="ibm5170" %}
{% include modem.html id="ibm5170" nic="ne2000" %}
