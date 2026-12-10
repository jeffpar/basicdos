# DIR

[DIR.BAS](DIR.BAS) displays a directory listing like the DIR command, using the [DIR$](/docs/bdman/cmd/basic/func/#dir) function:

    DIR.BAS [filespec] [/A]

Type the extension (`DIR.BAS`), or the DIR command runs instead.  Each DIR$ result has a file's attributes (1 byte), time (2), date (2), and size (4), followed by its name.  As with DIR, hidden files are listed only with `/A`, with a `*` after the name.  Unlike DIR, the total is the sum of the file sizes (not of the clusters they occupy), there's no free space line, and the directory's path is shown as given (eg, `..` isn't resolved), after the current directory if it's relative to it.
