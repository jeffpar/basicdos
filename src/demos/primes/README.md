# PRIMES

[PRIMES.BAS](PRIMES.BAS) prints every prime below a limit, five to a row, ending with the total number pf primes found:

    PRIMES [limit]

The limit is 1000 unless the command line gives one (eg, `PRIMES 100000`).  It tests each odd number by dividing it by the odd numbers up to its square root, keeping track of the square root as it goes, rather than computing it.

It's written in the style of early BASIC programs (every line numbered, and every assignment a LET), and the [Generation](/blog/2026/10/23/) blog post uses it to show how BASIC-DOS compiles a program into 8086 code, one line at a time.
