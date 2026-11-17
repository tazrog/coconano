#!/usr/bin/env bash
# test_fs.sh -- TangOS's file writing (SAVE COPY DEL REN MKDIR EDIT), in the emulator.
#
# Each test types commands at TangOS with a copy of build/card as the SD card,
# then checks the files that came back into the folder and runs fsck.fat on
# the card image.  Needs: make rom card emu, and fsck.fat (dosfstools).
#
#   tools/test_fs.sh
set -u
cd "$(dirname "$0")/.."
EMU=emu/build/tang09emu
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail=0
ok()  { echo "  ok    $1"; }
bad() { echo "  FAIL  $1"; fail=1; }

fresh() {   # a new card folder
	rm -rf "$T/c" && cp -r build/card "$T/c"
	printf 'hello world\nline two\n' > "$T/c/NOTE.TXT"
	head -c 1000 /dev/urandom > "$T/c/K1.DAT"
	python3 -c "
lines=['line %d'%i for i in range(1,301)]
lines[5]='\tTAB\there'
open('$T/c/BIG.TXT','w',newline='').write('\r\n'.join(lines)+'\r\n')"
}
run() { $EMU --card "$T/c" --dump "$T/img" --type "$1" --frames "${2:-1500}" --text > "$T/screen"; }
fsck_ok() {
	if fsck.fat -n "$T/img" 2>&1 | grep -v "Free cluster summary\|^fsck.fat\|files,.*clusters\|Warning: Filesystem is FAT32\|less than the required\|problems on some" | grep -q .
	then bad "fsck: $1"; fsck.fat -n "$T/img" | head -5
	else ok "fsck clean: $1"; fi
}
same() { if cmp -s "$1" "$2"; then ok "$3"; else bad "$3"; fi; }
gone() { if [ ! -e "$1" ]; then ok "$2"; else bad "$2"; fi; }
says() { if grep -q "$1" "$T/screen"; then ok "$2"; else bad "$2"; fi; }

for spc in 1 8; do
	export FAT_SPC=$spc
	echo "clusters of $spc sectors"
	fresh
	run 'MKDIR A\nMKDIR A/B\nMKDIR A/B\nCOPY K1.DAT A/B\nCD A/B\nCOPY /HELLO.BIN .\nCOPY /NOTE.TXT X.BIN\nCD /\nDEL A\nREN A/B C\nCOPY GAMES/ARCADE/MID.DAT DEMOS\n{WAIT 100}DEL DEMOS/FILE1.TXT\nCOPY K1.DAT GAMES/ARCADE/MID.DAT\nDEL GAMES/ARCADE/BIG.DAT\nMD Z\nDEL Z\n' 2500
	cp build/card/GAMES/ARCADE/MID.DAT "$T/mid"
	same "$T/c/A/C/K1.DAT" "$T/c/K1.DAT" "COPY into a folder, REN a folder"
	same "$T/c/A/C/X.BIN" "$T/c/NOTE.TXT" "COPY to a new name"
	same "$T/c/A/C/HELLO.BIN" build/HELLO.BIN "COPY to ."
	same "$T/c/DEMOS/MID.DAT" "$T/mid" "COPY a multi-cluster file into a full folder"
	same "$T/c/GAMES/ARCADE/MID.DAT" "$T/c/K1.DAT" "COPY over a file"
	gone "$T/c/DEMOS/FILE1.TXT" "DEL an empty file"
	gone "$T/c/GAMES/ARCADE/BIG.DAT" "DEL a big file"
	gone "$T/c/Z" "DEL an empty folder"
	says "Already exists" "MKDIR of a folder that is there"
	says "Folder not empty" "DEL of a full folder refused"
	fsck_ok "file commands"

	fresh
	run 'COPY GAMES/ARCADE/BIG.DAT /BIG2.DAT\nSAVE MEM C000 C0FF\nSAVE RAW.DAT C000 C00F\nLOAD HELLO\nSAVE HELLO2\nHELLO2 hi\n' 3000
	same "$T/c/BIG2.DAT" build/card/GAMES/ARCADE/BIG.DAT "COPY 70 KB"
	head -c 16 build/rom.bin > "$T/raw"
	same "$T/c/RAW.DAT" "$T/raw" "SAVE raw"
	says "You said: hi" "SAVE a program, run it"
	fsck_ok "SAVE"

	fresh
	run 'EDIT BIG.TXT\n{WAIT 30}{PGDN}{PGDN}{WAIT 10}{DOWN}{END}<<{^S}{WAIT 60}{^Q}EDIT NEW.TXT\n{WAIT 20}abc{ENTER}def{ESC}y{WAIT 30}' 900
	python3 -c "
lines=['line %d'%i for i in range(1,301)]
lines[5]='        TAB     here'
lines[87]+='<<'
open('$T/exp','w').write('\n'.join(lines)+'\n')"
	same "$T/c/BIG.TXT" "$T/exp" "EDIT: move, type, save"
	printf 'abc\ndef' > "$T/exp"
	same "$T/c/NEW.TXT" "$T/exp" "EDIT a new file, save on quit"
	fsck_ok "EDIT"

	# A card shared with the CoCos: /TANG09 is the root, and nothing goes outside it
	rm -rf "$T/c" && mkdir -p "$T/c/TANG09" "$T/c/ROM2" "$T/c/ROM3"
	cp -r build/card/* "$T/c/TANG09/"
	run 'MKDIR NEW\nCD NEW\nCD ..\nCD ..\nPWD\nCOPY /HELLO.BIN /NEW/H2.BIN\nCOPY HELLO.BIN /X.BIN\n' 1500
	says "Root is the card's /TANG09" "/TANG09 taken as the root"
	same "$T/c/TANG09/NEW/H2.BIN" build/HELLO.BIN "MKDIR and COPY inside /TANG09"
	same "$T/c/TANG09/X.BIN" build/HELLO.BIN "/ is /TANG09"
	if [ -z "$(find "$T/c/ROM2" "$T/c/ROM3" -mindepth 1)" ] && [ ! -e "$T/c/X.BIN" ]; then ok "nothing written outside /TANG09"
	else bad "nothing written outside /TANG09"; fi
	fsck_ok "/TANG09 as the root (its folders' .. entries)"
done
[ $fail = 0 ] && echo "all passed" || echo "SOME FAILED"
exit $fail
