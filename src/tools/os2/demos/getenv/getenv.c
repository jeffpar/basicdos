/*
 * Example of DOSGETENV usage
 *
 * This call gets the addresses of the environment strings and command
 * line arguments belonging to the current process
 *
 * Compile as: cl -AL -Lp -G2 getenv.c
 *
 * Copyright (C) Microsoft Corp. 1986
 */

#include  <doscalls.h>

main()
{
	unsigned int EnvSegment;      /* Segment handle to the env strings */
	unsigned int CmdOffset;       /* Offset within EnvSegment where the
                                         command line arguments can be found */
	char *arg;                    /* Pointer to data */

	DOSGETENV(&EnvSegment,&CmdOffset); /* Get environment information */

	/* Set arg to point to the environment strings */
	arg = (char *)((long)EnvSegment << 16);

	/* Print first environment string */
	printf("Environment parameter #1: %s\n",arg);

	/* Set arg to point to the command line arguments */
	arg = (char *)(((long)EnvSegment << 16) + CmdOffset);

	/* Print first command line argument */
	printf("Command line argument #1: %s\n",arg);
}
