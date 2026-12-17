#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026, RedGale7
# Unit tests for the installer's pure logic (no UI, no root, no disks touched).
HERE=$(cd "$(dirname "$0")" && pwd)
export VOID_INSTALL_DRYRUN=1 VOID_INSTALL_LOG=$(mktemp /tmp/vi-unit.XXXXXX)
# shellcheck disable=SC1090
source "$HERE/../iso-overlay/usr/bin/void-install"
pass=0; fail=0
eq() { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL: $1"; echo "   want: $3"; echo "   got:  $2"; fi; }
yes_() { if "$@"; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL (expected success): $*"; fi; }
no_()  { if "$@"; then fail=$((fail+1)); echo "FAIL (expected failure): $*"; else pass=$((pass+1)); fi; }

# partition naming
eq "sda1"        "$(pdev /dev/sda 1)"       /dev/sda1
eq "nvme p-suffix" "$(pdev /dev/nvme0n1 2)" /dev/nvme0n1p2
eq "mmc p-suffix"  "$(pdev /dev/mmcblk0 1)" /dev/mmcblk0p1

# auto layout, UEFI, swap + home
UEFI=1; C[DISK_MODE]=auto; C[DISK]=/dev/sda; C[FS]=ext4; C[SWAP_GB]=4; C[SEP_HOME]=1
build_layout
eq "uefi rows" "${#LAYOUT[@]}" 4
eq "uefi esp" "${LAYOUT[0]%%|*}" /dev/sda1
eq "uefi root" "$(printf '%s\n' "${LAYOUT[@]}" | grep '|/|' | cut -d'|' -f1)" /dev/sda3
eq "uefi home" "$(printf '%s\n' "${LAYOUT[@]}" | grep '|/home|' | cut -d'|' -f1)" /dev/sda4
# BIOS: partition 1 is the bios_grub area, so root moves up
UEFI=0; C[SWAP_GB]=0; C[SEP_HOME]=0; build_layout
eq "bios rows" "${#LAYOUT[@]}" 1
eq "bios root" "${LAYOUT[0]%%|*}" /dev/sda2
UEFI=1

# account validation
eq "root is NOT locked by default" "${C[ROOT_MODE]}" set
C[USERNAME]=""; C[ADMIN]=1; C[ROOT_MODE]=lock; USERPASS=""; ROOTPASS=""
no_  account_ok                                   # nothing set, root locked: nobody can log in
C[USERNAME]=bob;                    no_ account_ok # user without password (e.g. config loaded)
USERPASS=x;                         yes_ account_ok
yes_ root_ok                                      # locked on purpose
C[ADMIN]=0;                         no_ account_ok # non-admin and root locked: nobody can administer
C[ROOT_MODE]=set;                   yes_ account_ok
no_  root_ok                                      # root password still missing
ROOTPASS=y;                         yes_ root_ok
C[USERNAME]="";                     yes_ account_ok # root-only system is allowed

# packages: NetworkManager always; iwd never (wpa_supplicant arrives as an NM dependency)
C[PROFILE]=xfce; C[DISK_MODE]=auto
pk=" $(all_packages) "
case $pk in *" NetworkManager "*" "*) pass=$((pass+1));; *) fail=$((fail+1)); echo "FAIL: NetworkManager missing";; esac
case $pk in *" iwd "*) fail=$((fail+1)); echo "FAIL: iwd in package list";; *) pass=$((pass+1));; esac
eq "no duplicates" "$(echo $pk | tr ' ' '\n' | sort | uniq -d | wc -l)" 0

# server profile: tools present, no desktop, no graphics/audio extras
C[PROFILE]=server; pk=" $(all_packages) "
for want in htop openssh docker NetworkManager; do
    case $pk in *" $want "*) pass=$((pass+1));; *) fail=$((fail+1)); echo "FAIL: server missing $want";; esac
done
case $pk in *" xorg-minimal "*|*" mesa-dri "*|*" pipewire "*) fail=$((fail+1)); echo "FAIL: server pulled desktop packages";; *) pass=$((pass+1));; esac
eq "server services" "$(profile_services server)" "sshd containerd docker"
no_ is_desktop
C[PROFILE]=xfce; yes_ is_desktop

# config round trip: passwords are not stored, and only known keys are accepted
CONF_FILE=$(mktemp); C[HOSTNAME]=myhost; C[USERNAME]=carol; USERPASS=secret123
save_config() { :; }; : >"$CONF_FILE"
{ for k in HOSTNAME USERNAME; do printf '%s=%s\n' "$k" "${C[$k]}"; done; echo 'EVIL=$(touch /tmp/vi-pwned)'; echo 'bad key=1'; } >"$CONF_FILE"
C[HOSTNAME]=other; load_config "$CONF_FILE"
eq "config loads hostname" "${C[HOSTNAME]}" myhost
[ ! -e /tmp/vi-pwned ] && pass=$((pass+1)) || { fail=$((fail+1)); echo "FAIL: config file executed code"; }
rm -f "$CONF_FILE" "$VOID_INSTALL_LOG"

echo "unit: passed $pass, failed $fail"
[ "$fail" -eq 0 ]
