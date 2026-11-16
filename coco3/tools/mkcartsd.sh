#!/usr/bin/env bash
# Lay out a FAT32 SD card for the CoCo 3 Nano.
#
#   ./tools/mkcartsd.sh /media/you/COCO                 # everything it can find
#   ./tools/mkcartsd.sh /media/you/COCO path/*.ccc      # just these cartridges
#
# Creates the folders the FPGA scans (src/sd/sd_store.v):
#
#   /CARTS   *.CCC          cartridge images, up to 32 KB
#   /DISKS   *.DSK          RS-DOS floppy images
#   /TAPES   *.CAS *.WAV    tapes
#   /ROMS    *.ROM *.BIN    the machine: the 32 KB CoCo 3 ROM and a disk ROM
#   /CUSTOM                 other ROMs, and ROM sets (a folder each)
#   /AUTO                   the one program started at power-up
#   /COCO3.CFG              512 bytes of settings
#
# The ROMs are yours to supply: this repository carries none.  They are looked
# for in ./roms (coco3.rom, and a disk ROM whose name begins with "d": the
# 8 KB disk11.rom, or a 16 KB-less-256 dump such as Disk21.bin).  Cartridges
# come from ./COCO3Only/Carts and ./Coco2&3/cart, disks from ./COCO3Only/DIsks,
# when no cartridges are named on the command line.
#
# The FPGA reads FAT32 *short* names, so every file is given an eight-character
# upper-case name here; collisions get a numeric suffix.

set -euo pipefail

DEST="${1:-}"
if [[ -z "$DEST" || ! -d "$DEST" ]]; then
    echo "usage: $0 <mounted-sd-card-dir> [cartridge files...]" >&2
    echo "  the card must be FAT32 and already mounted" >&2
    exit 2
fi
shift || true

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROMSRC="$HERE/roms"
[[ -d "$ROMSRC" ]] || ROMSRC="$HERE/../roms"

# Adopt whatever the card already has: the FPGA accepts the singular forms and
# COCO as an alias for ROMS.
pick() {           # pick <preferred> <alternatives...>
    local d
    for d in "$@"; do [[ -d "$DEST/$d" ]] && { echo "$d"; return; }; done
    echo "$1"
}
D_CART=$(pick CARTS CART)
D_DISK=$(pick DISKS DISK)
D_TAPE=$(pick TAPES TAPE)
D_ROM=$(pick ROMS ROM COCO)

mkdir -p "$DEST/$D_CART" "$DEST/$D_DISK" "$DEST/$D_TAPE" "$DEST/$D_ROM" \
         "$DEST/CUSTOM" "$DEST/AUTO"

declare -A seen
short_name() {     # short_name <file name> <fallback>: eight characters, unique
    local base="${1%.*}" s n
    s=$(printf '%s' "$base" | tr 'a-z' 'A-Z' | tr -cd 'A-Z0-9' | cut -c1-8)
    [[ -n "$s" ]] || s="$2"
    if [[ -n "${seen[$3$s]:-}" ]]; then
        n=1
        while [[ -n "${seen[$3$(printf '%s%d' "${s:0:7}" $n)]:-}" ]]; do n=$((n+1)); done
        s=$(printf '%s%d' "${s:0:7}" $n)
    fi
    seen[$3$s]=1
    printf '%s' "$s"
}

# --- settings file ----------------------------------------------------------
# The FPGA makes one itself at the first change; doing it here saves that.
# "CC3CFG01", then the settings word little-endian: $0009 is artifact phase A
# on a composite monitor, 512K (add $0080 for 2 MB).
if [[ ! -f "$DEST/COCO3.CFG" ]]; then
    python3 - "$DEST/COCO3.CFG" <<'PY'
import sys
open(sys.argv[1], "wb").write(b"CC3CFG01" + bytes([0x09, 0x00]) + bytes(502))
PY
    echo "make  COCO3.CFG  (512 bytes, settings)"
fi

# --- the machine's ROMs -----------------------------------------------------
shopt -s nullglob nocaseglob
have_rom=0
for d in "$ROMSRC"/*.rom "$ROMSRC"/*.bin; do
    b="$(basename "$d")"
    size=$(stat -c%s "$d")
    low="${b,,}"
    if (( size == 32768 )) && [[ "$low" == coco3.rom ]]; then
        cp -f "$d" "$DEST/$D_ROM/COCO3.ROM"
        echo "copy  $b -> $D_ROM/COCO3.ROM  (the CoCo 3's ROM: the FPGA starts on this)"
        have_rom=1
    elif (( size >= 8192 && size < 16384 )) && [[ "$low" == d* ]]; then
        s=$(short_name "$b" DISK rom)
        cp -f "$d" "$DEST/$D_ROM/$s.ROM"
        echo "copy  $b -> $D_ROM/$s.ROM  (disk ROM: loaded on top at power-up)"
    elif (( size == 32768 )); then
        s=$(short_name "$b" ROM cus)
        cp -f "$d" "$DEST/CUSTOM/$s.ROM"
        echo "copy  $b -> CUSTOM/$s.ROM  (another 32 KB ROM: pick it from ROM SETS)"
    else
        s=$(short_name "$b" ROM cus)
        cp -f "$d" "$DEST/CUSTOM/$s.ROM"
        echo "copy  $b -> CUSTOM/$s.ROM"
    fi
done
if (( ! have_rom )); then
    echo "WARNING: no coco3.rom in $ROMSRC.  The CoCo 3 has no ROM of its own:" >&2
    echo "         without a 32 KB ROM in /$D_ROM it holds in reset and shows its menu." >&2
fi

# --- disk images ------------------------------------------------------------
for f in "$HERE"/COCO3Only/DIsks/*.dsk "$HERE"/COCO3Only/Disks/*.dsk "$HERE"/disks/*.dsk; do
    [[ -f "$f" ]] || continue
    s=$(short_name "$(basename "$f")" DISK dsk)
    cp -f "$f" "$DEST/$D_DISK/$s.DSK"
    printf 'copy  %-22s -> %s/%s.DSK\n' "$(basename "$f")" "$D_DISK" "$s"
done

# --- tape images ------------------------------------------------------------
for f in "$HERE"/tapes/*.cas "$HERE"/tapes/*.wav; do
    [[ -f "$f" ]] || continue
    ext="${f##*.}"
    s=$(short_name "$(basename "$f")" TAPE tap)
    cp -f "$f" "$DEST/$D_TAPE/$s.${ext^^}"
    printf 'copy  %-22s -> %s/%s.%s\n' "$(basename "$f")" "$D_TAPE" "$s" "${ext^^}"
done

# --- cartridges -------------------------------------------------------------
if [[ $# -eq 0 ]]; then
    set -- "$HERE"/COCO3Only/Carts/*.ccc "$HERE"/"Coco2&3"/cart/*.ccc
fi

MAX=32768
copied=0 skipped=0
for f in "$@"; do
    [[ -f "$f" ]] || continue
    size=$(stat -c%s "$f")
    if (( size > MAX )); then
        echo "skip  $(basename "$f") -- ${size} bytes, larger than the 32 KB a cartridge can be"
        skipped=$((skipped+1))
        continue
    fi
    s=$(short_name "$(basename "$f")" CART ccc)
    cp -f "$f" "$DEST/$D_CART/$s.CCC"
    printf 'copy  %-22s -> %s/%s.CCC  (%d bytes)\n' "$(basename "$f")" "$D_CART" "$s" "$size"
    copied=$((copied+1))
done

sync
echo
echo "$copied cartridges copied, $skipped skipped, into $DEST"
echo "Unmount the card before removing it."
