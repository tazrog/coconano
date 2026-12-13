#!/bin/sh
# build_pydrivewire.sh -- fetch pyDriveWire for test_nanolink.py and the
# emulator's --nanolink: into build/pydrivewire, run with its own Python in
# build/pydw-venv.  pyDriveWire's master branch is Python 2; its develop
# branch runs on Python 3 (pinned below, the commit the tests were run on),
# and needs pyserial and, on Python 3.13 and later, legacy-cgi (the cgi
# module it imports was taken out of Python).
#
#   ./build_pydrivewire.sh
#   build/pydw-venv/bin/python build/pydrivewire/pyDriveWire.py \
#       --accept --port 65504 --hdbdos DISK0.DSK DISK1.DSK
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=https://github.com/n6il/pyDriveWire.git
COMMIT=1f0b6482c386a63c5cbb520fb1d75ea47eb4066e     # develop, 23 July 2026
cd "$HERE/build" 2>/dev/null || { mkdir -p "$HERE/build"; cd "$HERE/build"; }
if [ ! -d pydrivewire/.git ]; then
	git clone -q "$REPO" pydrivewire
fi
git -C pydrivewire fetch -q origin develop
git -C pydrivewire -c advice.detachedHead=false checkout -q "$COMMIT"
[ -x pydw-venv/bin/python ] || python3 -m venv pydw-venv
pydw-venv/bin/pip -q install pyserial legacy-cgi
pydw-venv/bin/python pydrivewire/pyDriveWire.py --help >/dev/null
echo "pyDriveWire ready: $HERE/build/pydrivewire (Python: $HERE/build/pydw-venv/bin/python)"
