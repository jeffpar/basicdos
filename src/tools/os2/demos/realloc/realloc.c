/*
 * Example of DOSREALLOCSEG.
 *
 * Shows how to allocate a segment, then change
 * it's size. DOSREALLOCSEG can be used to grow or
 * shrink a segment. Works Family API.
 *
 * Compile as:  cl -AL -G2 realloc.c
 *
 * Copyright (C) Microsoft Corp. 1986
 */

#include <doscalls.h>

#define NOTSHARED 0

main()
{
	unsigned segment;

	/* allocate a segment, 1024 bytes big */
	DOSALLOCSEG(1024, &segment, NOTSHARED);

	/* now grow it to 4000 bytes */
	DOSREALLOCSEG(4000, segment);

	/* now shrink it to 20 bytes */
	DOSREALLOCSEG(20, segment);
}
