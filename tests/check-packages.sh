#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026, RedGale7
# Verifies, WITHOUT root, that every package the installer would request exists
# in the Void repository and that each profile resolves (wpa_supplicant comes
# in as NetworkManager's dependency, as on stock Void).
#
#   tests/check-packages.sh [repo-url]
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
INSTALLER="$HERE/../iso-overlay/usr/bin/void-install"
REPO=${1:-https://repo-default.voidlinux.org/current}
# on disk, not tmpfs: xbps checks free space even for --dry-run
mkdir -p "$HOME/.cache" && WORK=$(mktemp -d "$HOME/.cache/void-pkgcheck.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
export XBPS_ARCH=x86_64

mkdir -p "$WORK/root/var/db/xbps" "$WORK/xbps.d"
cp -r /var/db/xbps/keys "$WORK/root/var/db/xbps/"
echo "repository=$REPO" >"$WORK/xbps.d/repo.conf"
XI=(xbps-install -C "$WORK/xbps.d" -r "$WORK/root")
XQ=(xbps-query -C "$WORK/xbps.d" -r "$WORK/root")

"${XI[@]}" -S -y >/dev/null 2>&1 || { echo "cannot sync repository $REPO"; exit 2; }

fail=0
for profile in minimal server xfce kde gnome lxqt; do
    pkgs=$(VOID_INSTALL_DRYRUN=1 "$INSTALLER" --list-packages "$profile")
    # hardware extras (firmware, graphics, bluetooth)
    pkgs+=" grub grub-x86_64-efi grub-i386-efi efibootmgr os-prober linux-firmware-amd linux-firmware-intel linux-firmware-nvidia mesa-vulkan-intel intel-video-accel mesa-vulkan-radeon mesa-vaapi bluez blueman"
    missing=""
    for p in $pkgs; do "${XQ[@]}" -R -p pkgver "$p" >/dev/null 2>&1 || missing+=" $p"; done
    if [ -n "$missing" ]; then echo "FAIL  $profile: missing packages:$missing"; fail=1; continue; fi
    out=$("${XI[@]}" -n -y $pkgs 2>&1); rc=$?
    if [ $rc -ne 0 ]; then echo "FAIL  $profile: resolution failed (rc=$rc)"; echo "$out" | tail -5; fail=1; continue; fi
    echo "$out" | grep -q '^wpa_supplicant-' || { echo "FAIL  $profile: wpa_supplicant not pulled in by NetworkManager"; fail=1; continue; }
    echo "$out" | grep -q '^iwd-' && { echo "FAIL  $profile: iwd unexpectedly installed"; fail=1; continue; }
    n=$(echo "$out" | grep -c . )
    echo "ok    $profile: $(echo $pkgs | wc -w) requested, resolves, wpa_supplicant via NM, no iwd"
done
exit $fail
