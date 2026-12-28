#!/bin/bash
# Installs the current mod on PC 2 (same path as here: H:\Planete zoo 2\mod_test) and prints its version.
set -e
cd "$(dirname "$0")"
P=$(python lanconf.py)
S="ssh -o BatchMode=yes $P"
$S 'if not exist "H:\Planete zoo 2\mod_test\dev" mkdir "H:\Planete zoo 2\mod_test\dev"' 2>/dev/null
$S 'if not exist "C:\Program Files (x86)\Steam\steamapps\common\Planet Zoo 2\Win64\ovldata\MPZoo" mkdir "C:\Program Files (x86)\Steam\steamapps\common\Planet Zoo 2\Win64\ovldata\MPZoo"' 2>/dev/null
scp -q -o BatchMode=yes mpzoo.dll "$P:H:/Planete zoo 2/mod_test/" 2>/dev/null || echo "DLL copy failed (game running on PC 2?)"
# cmd.lua is this PC's console command: copying it would make PC 2 run it
scp -q -o BatchMode=yes $(ls dev/*.lua | grep -v "/cmd.lua$\|/config.lua$") dev/token.txt "$P:H:/Planete zoo 2/mod_test/dev/" 2>/dev/null
scp -q -o BatchMode=yes pack/MPZoo/Main.ovl pack/MPZoo/Manifest.xml "$P:C:/Program Files (x86)/Steam/steamapps/common/Planet Zoo 2/Win64/ovldata/MPZoo/" 2>/dev/null
# the test console of PC 2 answers the other PC (it only answers its own otherwise, src/mpzoo.c)
$S 'echo lan> "H:\Planete zoo 2\mod_test\dev\console_lan.txt"' 2>/dev/null
echo "local: $(cat dev/version.lua)"; echo "pc2:   $($S 'type "H:\Planete zoo 2\mod_test\dev\version.lua"' 2>/dev/null)"
