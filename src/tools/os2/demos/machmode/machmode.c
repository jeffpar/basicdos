/*
 * machmode.c - Print current machine mode
 *
 * This program illustrates the DosGetMachineMode call.
 *
 * Compile as:	cl -AL -G0 -Lp machmode.c
 *
 * Copyright (C) Microsoft Corp. 1986
 */

#include <doscalls.h>

main()
{
	char machineMode;

	DOSGETMACHINEMODE(&machineMode);

	printf("Machine Mode is %s\n", machineMode ? "protected" : "real");
}
