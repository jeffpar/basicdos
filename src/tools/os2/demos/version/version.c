/*
 * Example of DOSGETVERSION usage
 *
 * This program gets the DOS version and revision numbers.
 * It works as a Family API Program.
 *
 * Compile as: cl -AL -Lp -G0 version.c
 *
 * Copyright (C) Microsoft Corp. 1986
 */

#include  <doscalls.h>

main()
{
	unsigned int VersionWord;
	unsigned int major, minor;

	DOSGETVERSION(&VersionWord);	/* Call DOS to get the version */

	major = VersionWord >> 8;           /* High byte is major version */
	minor = VersionWord & 0xff;         /* Low byte is minor revision */

	printf("Version %d.%d\n", major, minor);
}
