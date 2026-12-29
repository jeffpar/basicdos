10 defint a-z
11 let limit=1000:if arg$(1)="" then goto 13
12 let limit=val(arg$(1)):if limit<3 or arg$(1)<>mid$(str$(limit),2) or arg$(2)<>"" then goto 99
13 let maxdivisor=2:let maxsquared=4:let advsquared=5
14 let primes=0:let printed=0:let dividend=2
15 let divisor=3
20 if divisor >= maxdivisor then goto 30
21 if dividend mod divisor = 0 then goto 40
22 let divisor = divisor+2:goto 20
30 print dividend;:let printed = printed+1
31 let primes=primes+1
32 if printed < 5 then goto 40
33 print:let printed=0
40 let dividend = (dividend+1) or 1
41 if dividend >= limit then goto 90
50 if dividend < maxsquared then goto 15
51 let maxdivisor = maxdivisor+1
52 let maxsquared = maxsquared+advsquared
53 let advsquared = advsquared+2
55 goto 15
90 print:print "TOTAL PRIMES < ";mid$(str$(limit),2);": ";primes
91 end
99 print "Usage: PRIMES [limit]":print "  limit  prints the primes below it (1000)":end 1
