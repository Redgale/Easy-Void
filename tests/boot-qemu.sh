#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026, RedGale7
# Boot the built ISO in QEMU with a blank 40 GiB virtual disk, to try a full install safely.
#   tests/boot-qemu.sh path/to/void-friendly.iso [uefi|bios]
# Needs qemu-system-x86_64 (and the `ovmf` package's OVMF_CODE.fd for UEFI mode).
set -eu
ISO=${1:?usage: $0 file.iso [uefi|bios]}
MODE=${2:-uefi}
DISK=${DISK:-/tmp/void-friendly-test.qcow2}
[ -f "$DISK" ] || qemu-img create -f qcow2 "$DISK" 40G
args=(-m 4G -smp 2 -enable-kvm -cpu host -drive file="$DISK",if=virtio -cdrom "$ISO" -boot d
      -nic user,model=virtio-net-pci -device virtio-vga -display gtk)
if [ "$MODE" = uefi ]; then
    for f in /usr/share/ovmf/OVMF_CODE.fd /usr/share/edk2/x64/OVMF_CODE.fd /usr/share/OVMF/OVMF_CODE.fd; do
        [ -f "$f" ] && { args+=(-drive if=pflash,format=raw,readonly=on,file="$f"); break; }
    done
fi
exec qemu-system-x86_64 "${args[@]}"
