---
layout: sheet
title: BASIC-DOS BASIC Commands
permalink: /docs/bdman/cmd/basic/def/
---

{% include header.html topic="DEF" %}

The **DEF** statement defines single-line functions ("function expressions"):

> DEF *name*[(*parameter*[,*parameter*]...)]=*expression*

The **DEF** statement can also define multi-line functions ("function blocks"), but only from within a BASIC program:

> DEF *name*[(*parameter*[,*parameter*]...)]  
> *statement(s)*  
> RETURN *expression*

Function and parameter names follow the same rules as variable names, so a name ending with `$` defines a string function or parameter, and a name ending with `%` defines an integer function or parameter.

Example:

	LET PI = 3.141593
	DEF AREA(R) = PI * R^2
	PRINT "Area is "; AREA(2)
	Area is  12.566372

Example (in a BAS file):

	DEF HYP(A,B)
	LET C = A*A + B*B
	RETURN SQR(C)
	PRINT HYP(3,4); C
	 5  25

A function block ends with its first RETURN statement that isn't part of an IF statement.  A RETURN after an IF on the same line (in its THEN or ELSE statements) returns early, and the block continues on the next line:

	DEF SIGN(N)
	IF N < 0 THEN RETURN -1 ELSE IF N = 0 THEN RETURN 0
	RETURN 1

A RETURN inside a FOR or WHILE loop can return early this way, too (eg, `IF A(I) = X THEN RETURN I`).  Parameters can't be assigned new values, and any other variables used in a function block are shared with the rest of the program (like C above).

A function can also be used as a command, which calls it and discards its value, so a function block can serve as a subroutine with parameters (a function without parameters is called by its name alone, except on a low memory system; see [Low Memory](../../../lang/#low-memory)):

	DEF BOX(W,H)
	PRINT STRING$(W,"*") : PRINT "*"; SPC(W-2); "*" : PRINT STRING$(W,"*")
	RETURN 0
	BOX(10,3)

A call must be compiled after its DEF (see the note below), so put function blocks before the lines that call them; running past a DEF only defines the function, and continues after its block.  Calls compiled before the DEF don't call the function: in an expression, a name followed by a parenthesis is an array element until it's defined as a function.  A function's name is defined when its block ends, so a function block can't call itself (recursion isn't supported).  A name alone that's defined as a function without parameters calls the function, instead of running a program with that name.

Like variables, functions defined within a BASIC program remain defined after the program ends and can be used in commands typed at the prompt:

	PRINT "Area is "; AREA(3)
	Area is  28.274337

The [DEF SEG](../#def-seg) statement is unrelated; it sets the segment used by PEEK and POKE.

### Differences from Microsoft BASIC

BASIC-DOS does *not* require function names to begin with the letters **FN**, it allows single-line functions to be defined immediately (in "Direct Mode"), and it allows multi-line functions.

A DEF takes effect when it's compiled, not when it runs, for the lines compiled after it (see [BASIC Compilation](../../external/command/#basic-compilation)), so redefining a function doesn't change the lines compiled before the new DEF; they still use the earlier definition.

Note that `DEF FN X=...` (with a space after FN) is not the same as `DEF FNX=...`: BASIC-DOS treats it as the start of a function block, which then swallows the rest of the program.

{% include footer.html prev="BASIC Commands:../" next="GOTO:../goto/" %}
