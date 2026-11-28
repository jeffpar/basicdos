/*
 * BASIC-DOS "Hello World" Sample for Microsoft C 4.00
 *
 * This builds BIN\HELLO.EXE, an NE program that BASIC-DOS runs in protected
 * mode and, thanks to the NE loader stub that STUB adds, in real mode as well
 * (on BASIC-DOS or any other DOS).  To build it, run:
 *
 *      MAKE MAKEFILE
 *
 * or to build BDC\HELLO.EXE with BDC, the BASIC-DOS C compiler, run:
 *
 *      MAKE MAKEBDC
 *
 * or to build 386\HELLO.EXE, a 32-bit version for an 80386, with the
 * Microsoft 386 C Compiler, run:
 *
 *      MAKE MAKE386
 */

#include <stdio.h>
#include <malloc.h>
#include <dos.h>

/*
 * avail() returns how many bytes malloc can still give the program: it
 * allocates blocks, halving the size whenever one fails, until even a 1-byte
 * block fails.  It works with all three compilers (CL386's library has no
 * _memavl), and the blocks aren't freed, since the program ends right after.
 */
long avail()
{
    long total = 0;
    unsigned size = 0x8000;

    while (size) {
        if (malloc(size))
            total += size;
        else
            size >>= 1;
    }
    return total;
}

/*
 * sysfree() returns the largest free block that DOS function 48h (allocate
 * memory) reports when it's asked for more than there is: in a 16-bit
 * program, in paragraphs in BX (so FFFFh, the most it can ask for, is also
 * the most it can report; if that much is free, DOS allocates it, and frees
 * it when the program ends), and in a 32-bit program, the most bytes that
 * DOS could add to the program's memory, in EBX.
 */
long sysfree()
{
    union REGS r;

#ifdef M_I386
    r.x.eax = 0x4800;
    r.x.ebx = 0xFFFFFFFF;
    intdos(&r, &r);
    return r.x.ebx;
#else
    r.x.ax = 0x4800;
    r.x.bx = 0xFFFF;
    intdos(&r, &r);
    return r.x.bx * 16L;
#endif
}

/*
 * The largest free block is found first, since a 32-bit program's heap grows
 * into the system's free memory.
 */
main(argc, argv)
int argc;
char **argv;
{
    long sys = sysfree();

    printf("Hello, %s!\n", argc > 1 ? argv[1] : "world");
    printf("%ld bytes free for this program\n", avail());
    printf("%ld bytes in the largest free block\n", sys);
    return 0;
}
