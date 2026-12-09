---
layout: sheet
manual: BASIC-DOS Technical Reference
title: Contents
permalink: /docs/bdtech/
---

{% include header.html %}

The BASIC-DOS Technical Reference describes BASIC-DOS's internal architecture and programming interfaces, for programmers writing software that runs on BASIC-DOS or working on BASIC-DOS itself.  For information on using BASIC-DOS, see the [BASIC-DOS Manual](../bdman/).

1. [Architecture](arch/)
	- [Components](arch/#components)
	- [Boot Process](arch/#boot-process)
	- [Memory Layout](arch/#memory-layout)
	- [Sessions](arch/#sessions)
	- [Interrupt Vectors](arch/#interrupt-vectors)
2. [DOS Functions](dos/) (INT 21h)
	- [Function Summary](dos/#function-summary)
	- [Differences from PC DOS](dos/#differences-from-pc-dos)
	- [Error Codes](dos/#error-codes)
3. [Utility Functions](util/) (INT 2Bh)
4. [Device Drivers](dev/)
	- [Driver Headers](dev/#driver-headers)
	- [Request Packets](dev/#request-packets)
	- [IOCTL Functions](dev/#ioctl-functions)
	- [Serial Consoles](dev/#serial-consoles)
	- [Built-in Drivers](dev/#built-in-drivers)
	- [Network Drives](dev/#network-drives)
5. [Networking](net/)
	- [Layers](net/#layers)
	- [Links](net/#links)
	- [Mode-Independent Drivers](net/#modeless)
	- [What Works in Each Mode](net/#modes)
	- [Sessions](net/#sessions)
	- [Limitations](net/#limits)
6. [Floating-Point Interface](fpu/) (FPU)
7. [Data Structures](data/)
8. [Protected Mode and Memory Management](mmu/) (CPU)
	- [The CPU Drivers](mmu/#cpu)
	- [Physical Memory Arena](mmu/#arena)
	- [Protected-Mode Initialization](mmu/#pminit)
	- [Protected-Mode Interrupts](mmu/#interrupts)
	- [Running Programs at Ring 3](mmu/#ring3)
	- [Limitations](mmu/#limits)
9. [BASIC-DOS vs. DOS Extenders](ext/)
	- [Traditional DOS Extenders](ext/#extenders)
	- [COM Programs in Either Mode](ext/#com)
	- [Dual NE and MZ Programs](ext/#dual)
	- [The NE Loader Stub](ext/#stub)
	- [Advantages](ext/#advantages)
	- [Disadvantages](ext/#disadvantages)
10. [Running in PCjs](pcjs/)
	- [Date and Time](pcjs/#clock)
	- [Disk Requests](pcjs/#requests)
	- [Disk Indexes](pcjs/#indexes)
	- [Disk Images](pcjs/#disks)
	- [Claude Gateway](pcjs/#claude)
	- [pc.js](pcjs/#pcjs-tool)
	- [Conventions](pcjs/#conventions)

The definitions referred to throughout are found in the BASIC-DOS source code, primarily in these include files (in `src/os/inc`):

- **dosapi.inc**: interrupt vectors, the basic FCB, open modes, MCB, standard handles, error codes, and the other DOS interfaces; optional sections are enabled by defining DOSFUNC (DOS and utility function numbers), DOSPSP (the PSP, EPB, SPB, and EXE header structures, which also enables DOSHEAP), DOSHEAP (just COMDATA/COMHEAP for COM files that can't afford DOSPSP, eg DEBUG.COM), DOSFCB (the full and extended FCB structures), or DOSFFB (the FFB) before including it
- **devapi.inc**: device driver headers, attributes, and IOCTL codes
- **dev.inc**: device driver commands, packets, and error codes
- **dos.inc**: internal structures (SCB, MCB, SFB, and the register frame)
- **fpu.inc**: the FPU function table
- **cpu.inc**: the CPU types, functions, and physical memory blocks (PMBs)

**NOTE**: BASIC-DOS is a work-in-progress, and these interfaces may change.

{% include footer.html prev="Cover:/docs/" next="Architecture:arch/" %}
