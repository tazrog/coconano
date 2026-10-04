#!/usr/bin/env bash
# Lay out a FAT32 SD card for the CoCo 2 FPGA.
#
#   ./tools/mkcartsd.sh /media/you/COCO                 # everything it can find
#   ./tools/mkcartsd.sh /media/you/COCO ../cart/*.ccc   # just these cartridges
#
# Creates the folder structure the FPGA scans:
#
#   /CARTS   *.CCC   cartridge images
#   /DISKS   *.DSK   RS-DOS floppy images
#   /TAPES   *.CAS *.WAV   catalogued but not playable yet
#   /ROMS    *.ROM  *.CCC  operating systems: DECB, HDB-DOS, ...
#   /COCO3.CFG       512 bytes of settings, rewritten in place by the FPGA
#
# COCO3.CFG is no longer required up front: the FPGA creates it the first time
# a setting is changed on a card that has none.  It is still made here, because
# doing it from a PC costs nothing and saves the machine a reset.
#
# Blank disks are not required either -- the DISKS menu has NEW BLANK DISK, and
# blank_disks/BLANK0.DSK..BLANK3.DSK in this repository can simply be copied
# into /DISKS.
#
# The FPGA reads FAT32 *short* names, so a long filename like
# "dungeonsofdaggorath.ccc" would show in the menu as "DUNGEO~1". Names are
# truncated to eight uppercase characters up front so the menu is readable,
# collisions get a numeric suffix, and anything too large is skipped.
#
# Cartridges left in the root still work -- they are catalogued alongside
# /CARTS -- so an existing card does not have to be rebuilt.

set -euo pipefail

DEST="${1:-}"
if [[ -z "$DEST" || ! -d "$DEST" ]]; then
    echo "usage: $0 <mounted-sd-card-dir> [cartridge files...]" >&2
    echo "  the card must be FAT32 and already mounted" >&2
    exit 2
fi
shift || true

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROMSRC="$HERE/../roms"

# Adopt whatever the card already has: the FPGA accepts the singular forms and
# COCO as an alias for ROMS, so a card built by hand is not rebuilt underneath
# the user.
pick() {           # pick <preferred> <alternatives...>
    local d
    for d in "$@"; do [[ -d "$DEST/$d" ]] && { echo "$d"; return; }; done
    echo "$1"
}
D_CART=$(pick CARTS CART)
D_DISK=$(pick DISKS DISK)
D_TAPE=$(pick TAPES TAPE)
D_ROM=$(pick ROMS ROM COCO)
D_PRN=$(pick PRINTS PRINT)          # where the CoCo's printer files its jobs

mkdir -p "$DEST/$D_CART" "$DEST/$D_DISK" "$DEST/$D_TAPE" "$DEST/$D_ROM" "$DEST/$D_PRN"

# --- settings file ----------------------------------------------------------
# The FPGA cannot extend a file or touch the FAT, so this has to exist before
# it can save anything: it rewrites this one 512-byte sector where it already
# lies. Creating it here is what makes settings persistent.
if [[ ! -f "$DEST/COCO3.CFG" ]]; then
    python3 - "$DEST/COCO3.CFG" <<'PY'
import sys
# "CC2CFG01", then the settings word little-endian; default = artifact phase A
open(sys.argv[1], "wb").write(b"CC2CFG01" + bytes([0x01, 0x00]) + bytes(502))
PY
    echo "make  COCO3.CFG  (512 bytes, settings)"
fi

# --- operating system ROMs --------------------------------------------------
shopt -s nullglob
declare -A ROMNAME=(
    [disk11.rom]=DECB11
    [hdbdosdw3cc2.rom]=HDBDOS
    [hdbdw3bck.rom]=HDBBACK
)
for d in "$ROMSRC"/*.rom "$ROMSRC"/Backup/*.rom; do
    b="$(basename "$d")"
    case "$b" in
        bas13.rom|extbas11.rom) continue ;;   # already built into the bitstream
    esac
    short="${ROMNAME[$b]:-}"
    if [[ -z "$short" ]]; then
        short=$(printf '%s' "${b%.rom}" | tr 'a-z' 'A-Z' | tr -cd 'A-Z0-9' | cut -c1-8)
    fi
    # Disk Extended Color BASIC is a cartridge ROM like any other -- 8 KB at
    # $C000 with the "DK" autostart signature -- so it also goes in /CARTS,
    # where it boots from the menu exactly like a game.
    cp -f "$d" "$DEST/$D_ROM/$short.ROM"
    printf 'copy  %-22s -> %s/%s.ROM\n' "$b" "$D_ROM" "$short"
    if [[ "$b" == "disk11.rom" ]]; then
        cp -f "$d" "$DEST/$D_CART/DISKBAS.CCC"
        echo "copy  disk11.rom             -> $D_CART/DISKBAS.CCC  (Disk BASIC)"
    fi
done

# The stock BASIC image.  This is not an extra: the FPGA carries no BASIC of
# its own, so a card without a 16 KB ROM in the ROM folder leaves the machine
# held in reset with its menu on screen.  Joining the two halves here is what
# gives it an operating system.
if [[ -f "$ROMSRC/extbas11.rom" && -f "$ROMSRC/bas13.rom" ]]; then
    cat "$ROMSRC/extbas11.rom" "$ROMSRC/bas13.rom" > "$DEST/$D_ROM/COCOBAS.ROM"
    echo "make  extbas11+bas13         -> $D_ROM/COCOBAS.ROM  (stock BASIC)"
elif [[ -f "$ROMSRC/bas13.rom" ]]; then
    # Color BASIC on its own is a whole machine, just not an Extended one:
    # the FPGA loads an 8 KB image at $A000 and leaves $8000 empty.
    cp "$ROMSRC/bas13.rom" "$DEST/$D_ROM/COCOBAS.ROM"
    echo "make  bas13                  -> $D_ROM/COCOBAS.ROM  (Color BASIC, no Extended)"
else
    echo "WARNING: no bas13.rom in $ROMSRC, so no COCOBAS.ROM." >&2
    echo "         Unless another BASIC is in $D_ROM, the CoCo will not start" >&2
    echo "         from this card -- it has no BASIC of its own." >&2
fi

# --- disk images ------------------------------------------------------------
for f in "$HERE"/../disks/*.dsk "$HERE"/../disk/*.dsk \
         "$HERE"/../../disks/*.dsk "$HERE"/../../disk/*.dsk; do
    [[ -f "$f" ]] || continue
    base=$(basename "$f" .dsk)
    short=$(printf '%s' "$base" | tr 'a-z' 'A-Z' | tr -cd 'A-Z0-9' | cut -c1-8)
    [[ -n "$short" ]] || short="DISK"
    cp -f "$f" "$DEST/$D_DISK/$short.DSK"
    printf 'copy  %-22s -> %s/%s.DSK\n' "$(basename "$f")" "$D_DISK" "$short"
done

# --- tape images ------------------------------------------------------------
for f in "$HERE"/../tapes/* "$HERE"/../tape/* \
         "$HERE"/../../tapes/* "$HERE"/../../tape/*; do
    [[ -f "$f" ]] || continue
    ext="${f##*.}"; ext="${ext,,}"
    [[ "$ext" == "cas" || "$ext" == "wav" ]] || continue
    base=$(basename "$f"); base="${base%.*}"
    short=$(printf '%s' "$base" | tr 'a-z' 'A-Z' | tr -cd 'A-Z0-9' | cut -c1-8)
    [[ -n "$short" ]] || short="TAPE"
    cp -f "$f" "$DEST/$D_TAPE/$short.${ext^^}"
    printf 'copy  %-22s -> %s/%s.%s\n' "$(basename "$f")" "$D_TAPE" "$short" "${ext^^}"
done

# --- cartridges -------------------------------------------------------------
if [[ $# -eq 0 ]]; then
    set -- "$HERE"/../../cart/*.ccc
fi

MAX=16384
declare -A seen
copied=0 skipped=0

for f in "$@"; do
    [[ -f "$f" ]] || continue

    size=$(stat -c%s "$f")
    if (( size > MAX )); then
        echo "skip  $(basename "$f") -- ${size} bytes, larger than the 16 KB window"
        skipped=$((skipped+1))
        continue
    fi

    base=$(basename "$f" .ccc)
    short=$(printf '%s' "$base" | tr 'a-z' 'A-Z' | tr -cd 'A-Z0-9' | cut -c1-8)
    [[ -n "$short" ]] || short="CART"

    if [[ -n "${seen[$short]:-}" ]]; then
        n=1
        while [[ -n "${seen[$(printf '%s%d' "${short:0:7}" $n)]:-}" ]]; do n=$((n+1)); done
        short=$(printf '%s%d' "${short:0:7}" $n)
    fi
    seen[$short]=1

    cp -f "$f" "$DEST/$D_CART/$short.CCC"
    printf 'copy  %-22s -> %s/%s.CCC  (%d bytes)\n' "$(basename "$f")" "$D_CART" "$short" "$size"
    copied=$((copied+1))
done

sync
echo
echo "$copied cartridges copied, $skipped skipped, into $DEST"
echo "Drop .dsk images into $DEST/$D_DISK yourself if they live elsewhere."
echo "Unmount the card before removing it."
