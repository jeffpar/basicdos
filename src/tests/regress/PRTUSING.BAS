10 REM PRTUSING.BAS: PRINTF USING and PRINT USING tests (prints "failed" on error)
20 OPEN "FT3.DAT" FOR OUTPUT AS #1
30 PRINTF #1, USING "%d|%5d|%-5d|%ld|%u"; 42, -7, 3, 123456, 65535
40 PRINTF #1, USING "%s|%-6s|%.2s|%c%c|%%"; "abc", "de", "fgh", 65, "xyz"
50 PRINTF #1, USING "%f|%.2f|%8.3f|%#d"; 2.5, 3.14159, -1.5, 9
60 PRINTF #1, USING "%x|%s|%d"; 255, 12, "str"
70 PRINTF #1, USING "no newline";
80 PRINTF #1, USING "%s"; " then more"
90 PRINTF #1, USING "%d%%"; 50
92 D% = 23896 : T% = 26813
94 PRINTF #1, USING "%.3W %.3F %2D %Y %X|%H:%02N:%02S %G%A"; D%, D%, D%, D%, D%, T%, T%, T%, T%, T%
96 PRINTF #1, USING "%,d|%,d|%,d|%,d|%13,d|%-9,d|%,u|%*,d"; 999, 1000, -1234567, 0, 2147483647, 65536, -1, 7, 1000
98 PRINTF #1, USING "%,.2f|%14,.0f|%,f|%,.1f|%010d"; 1234567.891, 4294967296., 123456.5, -999.5, 42
100 CLOSE #1
110 OPEN "FT3.DAT" FOR INPUT AS #1
120 LINE INPUT #1, L$
130 IF L$ <> "42|   -7|3    |123456|65535" THEN PRINT "numbers failed: "; L$ : FAILS = FAILS + 1
140 LINE INPUT #1, L$
150 IF L$ <> "abc|de    |fg|Ax|%" THEN PRINT "strings failed: "; L$ : FAILS = FAILS + 1
160 LINE INPUT #1, L$
170 IF L$ <> "2.5|3.14|  -1.500| 9" THEN PRINT "doubles failed: "; L$ : FAILS = FAILS + 1
180 LINE INPUT #1, L$
190 IF L$ <> "FF|%s|%d" THEN PRINT "mismatch failed: "; L$ : FAILS = FAILS + 1
200 LINE INPUT #1, L$
210 IF L$ <> "no newline then more" THEN PRINT "separator failed: "; L$ : FAILS = FAILS + 1
220 LINE INPUT #1, L$
230 IF L$ <> "50%" THEN PRINT "percent failed: "; L$ : FAILS = FAILS + 1
232 LINE INPUT #1, L$
234 IF L$ <> "Sat Oct 24 2026 26|13:05:58 1p" THEN PRINT "dates failed: "; L$ : FAILS = FAILS + 1
236 LINE INPUT #1, L$
237 IF L$ <> "999|1,000|-1,234,567|0|2,147,483,647|65,536   |4,294,967,295|  1,000" THEN PRINT "commas failed: "; L$ : FAILS = FAILS + 1
238 LINE INPUT #1, L$
239 IF L$ <> "1,234,567.89| 4,294,967,296|123,456.5|-999.5|0000000042" THEN PRINT "double commas failed: "; L$ : FAILS = FAILS + 1
240 CLOSE
242 REM PRINT USING (numeric fields only, converted to PRINTF formats)
244 PRINT USING "##|###,###.##|#.# ";7,1234.567,2;45 :> FT3.DAT
246 OPEN "FT3.DAT" FOR INPUT AS #1 : LINE INPUT #1, L$ : CLOSE
248 IF L$ <> " 7|  1,234.57|2.0 45|" THEN PRINT "PRINT USING failed: "; L$ : FAILS = FAILS + 1
250 DEL FT3.DAT
260 IF FAILS THEN PRINT "PRTUSING failed" ELSE PRINT "PRTUSING passed"
