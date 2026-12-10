# SIEVE

[SIEVE.BAS](SIEVE.BAS) is the Eratosthenes Sieve benchmark from [BYTE Magazine, September 1981](https://archive.org/details/byte-magazine-1981-09/page/n181) (p. 188), which counts the primes it finds in an 8,191-element array (it prints `1899 PRIMES`).  BYTE published the timings of many languages and machines running it, and revisited it in [January 1983](https://archive.org/details/byte-magazine-1983-01/page/n291).

The one change from the original is `DEFINT A-Z`, so that FLAGS is an array of integers: BASICA and GW-BASIC would make it single-precision, but BASIC-DOS has only double-precision floats, which would make the array too large, and the comparison unfair.
