/*
 * Example of DOSSLEEP usage
 *
 * This call suspends the execution, of the process or thread which issues
 * the call, for the specified abount of time.  Other processes and threads
 * in the system will continue to execute.
 *
 * This program sleeps for the number of milliseconds specified on the
 * command line, or 2000 if none given. It works Family API.
 *
 * Compile as: cl -AL -Lp -G0 sleep.c
 *
 * Copyright (C) Microsoft Corp. 1986
 */

#include  <doscalls.h>

extern long atol();

main(argc, argv)
int argc;
char *argv[];
{
	unsigned long TimeInterval;       /* Number of milliseconds to delay */

	if(argc > 1)
		TimeInterval = atol(argv[1]);	/* user specified delay */
	else
		TimeInterval = (long)2000;	/* default 2 seconds */

	printf("Sleeping for %ld milliseconds.\n", TimeInterval);

	DOSSLEEP(TimeInterval);

	printf("Sleep completed.\n");
}
