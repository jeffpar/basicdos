/***	SetMaxFH  
 *
 *	This call sets the maximum number of file handles that may be 
 *	opened at one time.  The only indicator you have that the
 *	call succeeded is the return code.  There is no call which will
 *	check the current maximum so you either use the system default
 *	or set your own.  There is also no call to tell you how many of
 *	the handles are currently available.  The only way to check 
 *	is to use them all up.
 *
 *	The system default may be increased by using the DOSSETMAXFH
 *	call.  It may NOT be decreased.
 *
 *	This function does NOT work in Family API mode.
 *
 *	This program increases the file handle limit to 30, or whatever
 *	is specified as the first parameter to main(). You can experiment
 *	with values less than 20 which should fail because you can't
 *	decrease the limit, and really big values which should fail due
 *	to system resource limits.
 *
 *	Copyright (C) Microsoft Corp. 1986
 */

#include "doscalls.h"

main(argc, argv)
int argc;
char *argv[];
{
	int max_files;
	int rc;

	if(argc == 2)
		max_files = atoi(argv[1]);
	else
		max_files = 30;

	rc = DOSSETMAXFH(max_files);

	if(rc == 0)
		printf("DOSSETMAXFH(%d) succeeded.\n", max_files);
	else
		printf("DOSSETMAXFH(%d) failed, error = %d\n", max_files, rc);
}
