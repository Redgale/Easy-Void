#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026, RedGale7
# Build the friendly Void Linux live ISO.
#
#   sudo ./build.sh [-o output.iso]
#
# Needs: root, xbps (run it from a Void Linux system), curl, git, internet.
# Uses upstream void-mklive. The ISO differs from the official base image by:
#   * NetworkManager + nmtui + dbus start at boot (Wi-Fi via wpa_supplicant, started by NM)
#   * our `void-install` replaces `void-installer` and starts on tty1
set -euo pipefail
cd "$(dirname "$0")"
HERE=$PWD

MKLIVE_REPO=${MKLIVE_REPO:-https://github.com/void-linux/void-mklive}
MKLIVE_REF=${MKLIVE_REF:-92e580a90a5e806649f95b772650f03a598c9f35}   # tested-against upstream commit
# mklive is not safe with spaces in paths (it leaves $ROOTFS unquoted), so build in a
# space-free directory and move the finished ISO next to this script.
BUILD=${BUILD_DIR:-/var/tmp/void-friendly-build}
case $BUILD in *" "*) echo "BUILD_DIR must not contain spaces: $BUILD" >&2; exit 1;; esac
FINAL=${OUT:-$HERE/void-friendly-x86_64-$(date -u +%Y%m%d).iso}
OUT=$BUILD/void-friendly.iso
while getopts "o:h" o; do case $o in o) FINAL=$(realpath -m "$OPTARG");; *) sed -n '2,10p' "$0"; exit 1;; esac; done

[ "$(id -u)" -eq 0 ] || { echo "Please run as root:  sudo $0" >&2; exit 1; }
command -v xbps-install >/dev/null || { echo "xbps-install not found - build on a Void Linux host." >&2; exit 1; }

# --- fetch mklive at the pinned commit
mkdir -p "$BUILD"
if [ ! -d "$BUILD/void-mklive/.git" ]; then
    git clone "$MKLIVE_REPO" "$BUILD/void-mklive"
fi
git -C "$BUILD/void-mklive" fetch --quiet origin "$MKLIVE_REF" 2>/dev/null || true
git -C "$BUILD/void-mklive" checkout --quiet "$MKLIVE_REF"

# --- package set
# Same ingredients as the official live image (kernel, firmware, grub for both
# BIOS and UEFI, disk tools, accessibility helpers), with NetworkManager replacing
# the dhcpcd/wpa_supplicant services.
PKGS="dialog NetworkManager cryptsetup lvm2 mdadm xmirror chrony tmux nano \
terminus-font gptfdisk parted efibootmgr curl pciutils dosfstools \
grub-i386-efi grub-x86_64-efi espeakup void-live-audio brltty"
SERVICES="dbus NetworkManager chronyd acpid"

# Stage the overlay in the space-free build dir too.
rm -rf "$BUILD/overlay"; mkdir -p "$BUILD"
cp -a "$HERE/iso-overlay" "$BUILD/overlay"
chmod 0755 "$BUILD/overlay/usr/bin/void-install"
cp "$HERE/tools/postsetup.sh" "$BUILD/postsetup.sh"; chmod 0755 "$BUILD/postsetup.sh"
export MANIFEST_OUT="$BUILD/packages.tsv"; rm -f "$MANIFEST_OUT"

cd "$BUILD/void-mklive"
./mklive.sh \
    -a x86_64 \
    -b base-system \
    -p "$PKGS" \
    -S "$SERVICES" \
    -I "$BUILD/overlay" \
    -C "live.autologin" \
    -x "$BUILD/postsetup.sh" \
    -T "Void Linux (friendly installer)" \
    -o "$OUT"

mv -f "$OUT" "$FINAL"
[ -s "$MANIFEST_OUT" ] && cp "$MANIFEST_OUT" "${FINAL%.iso}.packages.tsv"
( cd "$(dirname "$FINAL")" && sha256sum "$(basename "$FINAL")" >"$(basename "$FINAL").sha256" )
if [ -n "${SUDO_USER:-}" ]; then
    chown "$SUDO_USER" "$FINAL" "$FINAL.sha256" "${FINAL%.iso}.packages.tsv" 2>/dev/null || true
fi
echo
echo "Built: $FINAL"
echo "Also:  $FINAL.sha256  and  ${FINAL%.iso}.packages.tsv  (publish these WITH the ISO; see LEGAL.md)"
echo "Test it first:  tests/boot-qemu.sh '$FINAL'   (or write it to a USB stick)"
