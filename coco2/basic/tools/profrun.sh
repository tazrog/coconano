#!/bin/bash
# profrun.sh FILE.bas [SECS] [N]: type the program in, RUN it, and profile
# from RUN to the next OK (tools/profile.py's report, top N)
here=$(cd "$(dirname "$0")" && pwd)
L=$here/../build/nanobasic.lst
sym() { grep -E "^\[ G\] $1 " "$L" | awk '{print $NF}'; }
k='NEW\r'$(sed 's/$/\\r/' "$1" | tr -d '\n')'RUN\r'
p=$(mktemp)
timeout 600 "$here/cocomini" -X -t "${2:-200}" -p "$p" -q "$(sym RUN)" -Q "$(sym OKKEEP)" -k "$k" "$here/../build/nanobasic.rom" | grep -v '^|  *|$' | tail -3 | head -1
python3 "$here/profile.py" "$p" "${3:-25}"; rm -f "$p"
