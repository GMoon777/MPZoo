import re, sys, mmap
p=sys.argv[1]
f=open(p,'rb'); m=mmap.mmap(f.fileno(),0,access=mmap.ACCESS_READ)
pats=[rb'\$Lua[^\0]{0,60}', rb'Lua 5\.[0-9][^\0]{0,40}', rb'luaopen_[a-z]+', rb'[^\0]{0,30}loadlib[^\0]{0,30}', rb'[^\0]{0,40}cpath[^\0]{0,40}', rb'LUA_[A-Z_]{3,20}',
 rb'[^\0]{0,60}already running[^\0]{0,60}', rb'Global\\[^\0]{1,60}', rb'Local\\[^\0]{1,60}', rb'[^\0]{0,40}[Mm]ultiple instance[^\0]{0,40}', rb'[^\0]{0,30}SingleInstance[^\0]{0,30}',
 rb'Denuvo[^\0]{0,40}', rb'[^\0]{0,40}ovldata[^\0]{0,60}', rb'[^\0]{0,30}Manifest\.xml[^\0]{0,30}', rb'-[a-zA-Z]{3,20}=%', rb'[^\0]{0,40}Saved Games[^\0]{0,40}', rb'[^\0]{0,20}ModificationsDetected[^\0]{0,20}', rb'[^\0]{0,40}[Mm]odif[a-z]+ [Dd]etected[^\0]{0,40}',
 rb'[^\0]{0,30}Backtrace[^\0]{0,30}', rb'steam_appid[^\0]{0,20}', rb'SteamAppId[^\0]{0,20}', rb'[^\0]{0,30}CommandLine[^\0]{0,30}', rb'PUC-Rio']
for pat in pats:
    s=set()
    for x in re.finditer(pat,m):
        t=x.group(0)
        if all(32<=c<127 for c in t): s.add((t.decode(),))
        if len(s)>40: break
    print('==',pat.decode(), len(s))
    for (t,) in sorted(s)[:40]: print('   ',t)
