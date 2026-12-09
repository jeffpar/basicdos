---
layout: sheet
title: PING
permalink: /docs/bdman/cmd/external/ping/
---

{% include header.html %}

> PING [/N:*count*] *host*

Checks that *host* (a host name or an address) answers on the network: PING sends it an ICMP echo request with 32 bytes of data, once a second, and displays each reply's size and time, or `No reply from` *host* if none arrives within a second.  It sends 4 requests, unless `/N:` gives the *count*.  For example:

	PING 10.0.2.2
	Reply from 10.0.2.2: bytes=32 time=50ms
	Reply from 10.0.2.2: bytes=32 time=55ms
	Reply from 10.0.2.2: bytes=32 time=110ms
	Reply from 10.0.2.2: bytes=32 time=55ms

Times come from [TIMER](../../basic/func/#timer), which counts about 18 times a second, so they're multiples of about 55ms (a reply that arrives within the same tick is 0ms).  CTRL-C stops PING early.

PING uses the same TCP driver as [FETCH](../fetch/#the-network), so on the BASIC-DOS network, the gateway (10.0.2.2, or basicdos.com) and the name server (10.0.2.3) answer; the gateway doesn't pass requests on to other hosts.  On a real network, the hosts that answer are those whose firewalls allow it.  TCP.SYS answers other machines' requests, too, while a program is using the network (eg, while PING runs), and [NET STAT](../net/#stat) counts the ICMP messages received and sent.

### Errors

If *host* can't be found, PING displays `Unable to find` *host* (ERRORLEVEL 53), and if the network can't be reached (eg, a serial link with no gateway answering), `Unable to connect to` *host*.  If no request is answered, PING ends with ERRORLEVEL 1.  A *count* less than 1, an unknown switch, or a missing or extra operand is a [usage error](../../#usage-errors).

Source: [PING.BAS](https://github.com/jeffpar/basicdos/blob/main/src/os/util/bas/PING.BAS)

{% include footer.html prev="NET:../net/" next="SED:../sed/" %}
