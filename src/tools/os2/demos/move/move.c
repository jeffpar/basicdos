/*
 * Program to demonstrate DOSFINDFIRST and DOSMOVE.
 *
 * Compile as: cl -AL -G2 -Lp move.c
 */

#include <doscalls.h>
#include <stdio.h>
#include <string.h>

#define BYTE	unsigned char
#define	WORD	unsigned int
#define DWORD	unsigned long

main (argc, argv)
	int	argc ;
	char	*argv [] ;
	{
	struct	FileFindBuf	findbuf ;
	WORD	handle = 0xFFFF ;
	WORD	count  = 1 ;
	char	oldpath [81], newpath [81], oldspec [81], newspec [81] ;
	WORD	code ;
	char	*ptr ;

	if (argc < 3) {
		printf ("Syntax: MOVE filespec directory") ;
		exit (1) ;
	}

	strcpy (oldpath, strlwr (argv [1])) ;

	if (NULL != (ptr = strrchr (oldpath, '\\')) ||
			NULL != (ptr = strrchr (oldpath, ':')))
		*(ptr + 1) = '\0' ;
	else
		*oldpath = '\0' ;

	strcpy (newpath, strlwr (argv [2])) ;

	if (newpath [strlen (newpath) - 1] != '\\')
		strcat (newpath, "\\") ;

	DOSFINDFIRST (argv [1], &handle, 7, &findbuf,
			sizeof (findbuf), &count, 0L) ;

	while(count) {
		strcpy (oldspec, oldpath) ;
		strcat (oldspec, findbuf.file_name) ;

		strcpy (newspec, newpath) ;
		strcat (newspec, findbuf.file_name) ;

		code = DOSMOVE (oldspec, newspec, 0L) ;

		printf ("%s --> %s %s\n", oldspec, newspec,
				code ? "FAILED" : "") ;

		DOSFINDNEXT (handle, &findbuf, sizeof (findbuf), &count) ;
	}

	DOSFINDCLOSE (handle) ;
}
