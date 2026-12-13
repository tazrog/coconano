#!/bin/bash
# nanolink-server.sh -- the PC end of NanoLink: pyDriveWire, serving disks from
# the CoCo Nano profiles' DISKS folder to the NanoLink bridge (docs/nanolink.md).
#
#   nanolink-server.sh install            fetch pyDriveWire and its Python
#   nanolink-server.sh [options] [DISK0 [DISK1 ...]]
#                                         start it: DISK0 in drive 0, and so on
#   nanolink-server.sh list               the disks in DISKS
#
# A disk is a path, or a name in DISKS ("GAMES.DSK", "Games/C/chomp.dsk").
# Options:
#   --port N        the TCP port the bridge connects to (65504)
#   --usb DEVICE    the bridge on USB instead (its USB transport):
#                   /dev/ttyUSB0 at 921,600 baud, no TCP
#   --ui-port N     pyDriveWire's web page on this port as well (off)
#   --profiles DIR  the profiles folder ($COCONANO_PROFILES, else
#                   ~/CoCo Nano profiles)
#
# pyDriveWire runs with --hdbdos: HDB-DOS asks for drive N as drive 0,
# sectors N*630 on, and --hdbdos sends those to the Nth disk.  It stays at
# its own prompt, where "dw disk insert 1 /path/to.dsk", "dw disk show" and
# "dw disk eject 1" change the drives while it runs.
#
# pyDriveWire listens on every network interface: anything on your network
# that can reach the port can read and write the disks.  Keep it to a home
# network, or firewall the port to the bridge's address.
set -e

PYDW_REPO=https://github.com/n6il/pyDriveWire.git
# develop: the Python 3 port (master is Python 2).  The commit NanoLink was
# tested with, so an install is always the same server.
PYDW_COMMIT=1f0b6482c386a63c5cbb520fb1d75ea47eb4066e
HOME_DIR=${NANOLINK_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/coconano/nanolink}
PYDW=$HOME_DIR/pyDriveWire
VENV=$HOME_DIR/venv
PROFILES=${COCONANO_PROFILES:-$HOME/CoCo Nano profiles}

die() { echo "nanolink-server: $*" >&2; exit 1; }

install() {
	command -v git >/dev/null || die "git is needed (sudo apt install git)"
	command -v python3 >/dev/null || die "Python 3 is needed (sudo apt install python3 python3-venv)"
	mkdir -p "$HOME_DIR"
	if [ ! -d "$PYDW/.git" ]; then
		echo "fetching pyDriveWire into $PYDW"
		git clone -q "$PYDW_REPO" "$PYDW"
	fi
	if [ "$(git -C "$PYDW" rev-parse HEAD)" != "$PYDW_COMMIT" ]; then
		git -C "$PYDW" fetch -q origin develop
		git -C "$PYDW" -c advice.detachedHead=false checkout -q "$PYDW_COMMIT"
	fi
	if [ ! -x "$VENV/bin/python" ]; then
		python3 -m venv "$VENV" || die "could not make a Python venv (sudo apt install python3-venv)"
	fi
	# pyserial for --usb; legacy-cgi for Python 3.13 on, which took out the
	# cgi module pyDriveWire's web page imports
	"$VENV/bin/pip" -q install pyserial legacy-cgi
	"$VENV/bin/python" "$PYDW/pyDriveWire.py" --help >/dev/null 2>&1 \
		|| die "pyDriveWire does not start: see $VENV/bin/python $PYDW/pyDriveWire.py --help"
	echo "pyDriveWire is ready."
}

ready() { [ -x "$VENV/bin/python" ] && [ -f "$PYDW/pyDriveWire.py" ]; }

list_disks() {
	[ -d "$PROFILES/DISKS" ] || die "no DISKS folder in $PROFILES"
	(cd "$PROFILES/DISKS" && find . -type f \( -iname '*.dsk' -o -iname '*.vdk' -o -iname '*.os9' \) \
		| sed 's|^\./||' | sort)
}

disk_path() {
	local d=$1
	if [ -f "$d" ]; then readlink -f "$d"; return; fi
	if [ -f "$PROFILES/DISKS/$d" ]; then readlink -f "$PROFILES/DISKS/$d"; return; fi
	# a name in any case, as the CoCo's own menu finds them
	local hit
	hit=$(cd "$PROFILES/DISKS" 2>/dev/null && find . -type f -ipath "./$d" | head -1)
	[ -n "$hit" ] && { readlink -f "$PROFILES/DISKS/${hit#./}"; return; }
	die "no disk $d (a path, or a name in $PROFILES/DISKS: try '$0 list')"
}

PORT=65504 USB= UI=
DISKS=()
case "$1" in
	install) install; exit 0 ;;
	list) list_disks; exit 0 ;;
	-h|--help) sed -n '2,/^set -e/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
esac
while [ $# -gt 0 ]; do
	case "$1" in
		--port) PORT=$2; shift 2 ;;
		--usb) USB=$2; shift 2 ;;
		--ui-port) UI=$2; shift 2 ;;
		--profiles) PROFILES=$2; shift 2 ;;
		-*) die "unknown option $1 (see --help)" ;;
		*) DISKS+=("$(disk_path "$1")"); shift ;;
	esac
done

ready || install

ARGS=(--hdbdos)
if [ -n "$USB" ]; then
	[ -e "$USB" ] || die "no $USB: is the DevKitC's USB cable in?"
	[ -r "$USB" ] && [ -w "$USB" ] || die "no access to $USB (add yourself to the dialout group, then log in again)"
	ARGS+=(--port "$USB" --speed 921600)
	echo "NanoLink over USB: $USB at 921,600 baud"
else
	ARGS+=(--accept --port "$PORT")
	ADDRS=$(hostname -I 2>/dev/null | tr ' ' '\n' | grep -E '^[0-9]+\.' | tr '\n' ' ')
	echo "NanoLink over WiFi: listening on port $PORT"
	echo "  on the bridge's page, the server is this PC: ${ADDRS:-its address} ($(hostname))"
fi
[ -n "$UI" ] && ARGS+=(--ui-port "$UI") && echo "  pyDriveWire's own page: http://localhost:$UI"
if [ ${#DISKS[@]} -eq 0 ]; then
	echo "  no disks given: insert them at the prompt, e.g."
	echo "    dw disk insert 0 \"$PROFILES/DISKS/GAMES.DSK\""
fi
for i in "${!DISKS[@]}"; do echo "  drive $i: ${DISKS[$i]}"; done
echo "  (Ctrl-C to stop)"
cd "$PYDW"
exec "$VENV/bin/python" pyDriveWire.py "${ARGS[@]}" "${DISKS[@]}"
