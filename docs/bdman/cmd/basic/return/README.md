---
layout: sheet
title: BASIC-DOS BASIC Commands
permalink: /docs/bdman/cmd/basic/return/
---

{% include header.html topic="RETURN" %}

The **RETURN** statement returns from a [GOSUB](../#gosub) subroutine, or returns the value of *expression* from a multi-line function (see [DEF](../def/)):

> RETURN [*expression*]

A function block ends with its first RETURN statement that isn't part of an IF statement; a RETURN after an IF on the same line (eg, `IF N < 0 THEN RETURN 0`) returns early, and the block continues on the next line.

{% include footer.html prev="LET:../let/" next="BASIC Functions:../func/" %}
