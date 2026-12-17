#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026, RedGale7
#
# Run by void-mklive just before the initramfs is generated ("-x" option); $1 is the
# ISO's root filesystem. Writes a manifest of every package in the ISO and its
# licence, to $MANIFEST_OUT. Needed to redistribute the ISO (see LEGAL.md).
# Never fails the build.
R=$1
OUT=${MANIFEST_OUT:-}
[ -n "$OUT" ] && [ -d "$R" ] || exit 0
export XBPS_ARCH=${XBPS_ARCH:-x86_64}
{
    printf '# package\tlicense   (void-friendly ISO, generated %s)\n' "$(date -u +%FT%TZ)"
    xbps-query -r "$R" -l 2>/dev/null | awk '{print $2}' | sort | while read -r pv; do
        name=$(xbps-uhelper getpkgname "$pv")
        printf '%s\t%s\n' "$pv" "$(xbps-query -r "$R" -p license "$name" 2>/dev/null)"
    done
} >"$OUT" 2>/dev/null
exit 0
