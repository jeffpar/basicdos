This demo boots the same diskette as the [Color Graphics](../../s80/{{ include.hw }}/) demo (see its page for the diskette's **CONFIG.BD** and the BASIC samples on Disk 2), on a machine with a math coprocessor.  BASIC-DOS's FPU driver detects the coprocessor at boot, and BASIC-DOS then uses it for floating-point arithmetic and math functions (eg, `PRINT SQR(2)` or `PRINT ATN(1)*4`) instead of its software emulation.  Arithmetic results are the same either way, bit for bit, so programs behave the same with or without a coprocessor; the coprocessor only makes them faster.  See the [Floating-Point Interface](/docs/bdtech/fpu/) for details, and [Performance](/machines/demos/preview/part6/) for benchmarks with and without an 8087.

{{ include.options }}

{% include listings.html %}
