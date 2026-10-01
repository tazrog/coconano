#!/usr/bin/env bash
# Release the Tang Nano 20K's JTAG interface from the ftdi_sio kernel driver.
#
#   sudo ./tools/unbind-ftdi.sh
#
# There are TWO separate things in the way, and fixing only one is not enough:
#
#   1. ftdi_sio grabs both of the FT2232's interfaces.  Interface 0 is JTAG and
#      has to be released; interface 1 is the USB-serial console and is left
#      alone, so /dev/ttyUSB1 keeps working.
#   2. The raw USB node under /dev/bus/usb defaults to mode 0664 root:root, so
#      an ordinary user can read it but not write it -- and libusb needs write
#      access to claim the interface.  Without this the programmer still fails
#      with "Cable failed to open via the channel" even after the unbind.
#
# The effect lasts until the board is unplugged.  For a permanent fix, load
# the shipped udev rule instead:
#
#   sudo udevadm control --reload-rules && sudo udevadm trigger
#
# then replug the board.

set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "needs root: sudo $0" >&2
    exit 1
fi

found=0
for dev in /sys/bus/usb/devices/*; do
    [[ -f "$dev/idVendor" && -f "$dev/idProduct" ]] || continue
    [[ "$(cat "$dev/idVendor")"  == "0403" ]] || continue
    [[ "$(cat "$dev/idProduct")" == "6010" ]] || continue

    iface="$(basename "$dev"):1.0"
    [[ -d "/sys/bus/usb/devices/$iface" ]] || continue
    found=1

    if [[ -e "/sys/bus/usb/devices/$iface/driver" ]]; then
        echo -n "$iface" > /sys/bus/usb/drivers/ftdi_sio/unbind
        echo "released $iface from ftdi_sio"
    else
        echo "$iface already free"
    fi

    # Give the raw USB node read/write for everyone, which is what the udev
    # rule's MODE="0666" would have done.
    busnum=$(cat "$dev/busnum"); devnum=$(cat "$dev/devnum")
    node=$(printf "/dev/bus/usb/%03d/%03d" "$busnum" "$devnum")
    if [[ -e "$node" ]]; then
        chmod 666 "$node"
        echo "opened $node for read/write"
    fi
done

if [[ $found -eq 0 ]]; then
    echo "no Tang Nano 20K (0403:6010) found -- is it plugged in?" >&2
    exit 1
fi
