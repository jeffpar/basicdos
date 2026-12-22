/*
 * Copyright (C) Microsoft Corp. 1986
 *
 * Example of DOSQHANDTYPE usage
 *	
 * First do a DOSQHANDTYPE on the handle returned by DOSOPEN
 * when a normal file is opened.  This is expected to return
 * a zero in 'handtype'.  Then open a device, CON, and expect
 * to have a one returned in 'handtype' indicating a device
 * handle. This program works Family API.
 *
 * Compile as:	cl -AL -Lp -G0
 */

#include <doscalls.h>

char	*devfil = "CON";		/* device we use to demo QHandType */
char	*tstfil = "demo.fil";		/* file we open to demo QHandType */
int	retcode;			/* return code from calls */

int	printf(char *, );
void	CheckHandType( int );

main()
{
	int action, attr, openflag, handle, openmode;
	long size;

	attr = 0;
	openflag = 0x11;
	openmode = 0x42;
	size = 0;

	printf("DOSQHANDTYPE on file handle\n");

	/* open a file for testing */
	printf("\tOpen a file, %s, with attribute 0x%x", tstfil, attr);
	printf(", openflag 0x%x, openmode 0x%x\n", openflag, openmode );

	DOSOPEN( tstfil, (unsigned *)&handle, (unsigned *)&action, size, attr, 
	    openflag, openmode, 0L);

	/* do a DosQHandType call to see what kind of handle we have */
	CheckHandType( handle );

	/* close and delete file */
	DOSCLOSE( handle );
	DOSDELETE( tstfil, 0L );

	/* open a device */
	printf("DOSQHANDTYPE on device handle\n");
	printf("\tNow open device CON\n");

	DOSOPEN( devfil, (unsigned *)&handle, (unsigned *)&action, size, 
		 attr, openflag, openmode, 0L);

	printf("\tCheck the handle with DOSQHANDTYPE\n");

	CheckHandType( handle );
	DOSCLOSE( handle );
}

/***	CheckHandType
 *
 *	ENTRY: handle = handle returned by DosOpen
 *	EXIT: none
 */
void CheckHandType( handle )
int handle;
{
	int handtype;
	int flagword;

	retcode = DOSQHANDTYPE(handle, (unsigned *)&handtype, 
	    (unsigned *)&flagword);

	if ( (retcode == 0) && (handtype  == 0) )
		printf("\tDOSQHANDTYPE found a file-system handle\n");
	else if ( (retcode == 0) && (handtype == 1) ) {
		printf("\tDOSQHANDTYPE found a device handle and reported\n");
		printf("\t that the device drive attribute word is 0x%x\n");
	} else
		printf("\tDOSQHANDTYPE returned an error %d\n");
}
