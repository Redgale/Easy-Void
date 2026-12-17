#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026, RedGale7
# End-to-end smoke test of the installer UI, in DRY-RUN mode (changes nothing,
# needs no root). Drives the real dialog UI inside tmux and asserts on what is
# drawn and on the commands the installer would have run (from its log).
#
#   tests/ui-smoke.sh
#
# Needs tmux and dialog. If they are not installed system-wide, point
# VOID_TEST_TOOLS at a directory containing usr/bin and usr/lib with them
# (e.g. made with:  xbps-install -r DIR -S dialog tmux).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
INSTALLER="$HERE/../iso-overlay/usr/bin/void-install"

if [ -n "${VOID_TEST_TOOLS:-}" ]; then
    export PATH="$VOID_TEST_TOOLS/usr/bin:$PATH" LD_LIBRARY_PATH="$VOID_TEST_TOOLS/usr/lib:${LD_LIBRARY_PATH:-}"
fi
for t in tmux dialog; do command -v $t >/dev/null || { echo "SKIP: $t not found (see header)"; exit 77; }; done

LOG=$(mktemp /tmp/vi-smoke-log.XXXXXX); CONF=$(mktemp /tmp/vi-smoke-conf.XXXXXX); rm -f "$CONF"
S=vismoke$$
pass=0; failn=0
ok()   { echo "  ok    $1"; pass=$((pass+1)); }
bad()  { echo "  FAIL  $1"; failn=$((failn+1)); }
snap() { tmux capture-pane -p -t $S | sed 's/[[:space:]]*$//'; }
wf()   { local i; for i in $(seq 1 60); do snap | grep -q -- "$1" && return 0; sleep 0.2; done; echo "  (timeout waiting for: $1)"; snap | head -30; return 1; }
k()    { local x; for x in "$@"; do tmux send-keys -t $S "$x"; sleep 0.15; done; sleep 0.25; }
step() { wf "$1" || { bad "never saw: $1"; return 1; }; shift; k "$@"; }

# Main menu rows, in order, so we can move the cursor by label.
ROWS=("Network" "Keyboard layout" "Language" "Time zone" "Disk" "User account" "Root account" "Computer name" "Desktop" "Extra software" "Download server" "Bootloader" "Save settings" "INSTALL" "Exit")
CUR=0
goto() { # label -> select it in the main menu
    local want=-1 i
    for i in "${!ROWS[@]}"; do [ "${ROWS[$i]}" = "$1" ] && want=$i; done
    wf "Main menu" || return 1
    local d=$((want - CUR))
    while ((d > 0)); do k Down; d=$((d-1)); done
    while ((d < 0)); do k Up; d=$((d+1)); done
    CUR=$want; k Enter
}

launch() { # cols rows [env...]
    local cols=$1 rows=$2; shift 2
    tmux kill-session -t $S 2>/dev/null; : >"$LOG"; rm -f "$CONF"; CUR=0
    tmux -f /dev/null new-session -d -s $S -x "$cols" -y "$rows" \
        "env TERM=xterm-256color LANG=en_US.UTF-8 VOID_INSTALL_DRYRUN=1 VOID_INSTALL_LOG=$LOG VOID_INSTALL_CONF=$CONF VOID_INSTALL_NOFONT=1 $* PATH=$PATH LD_LIBRARY_PATH=${LD_LIBRARY_PATH:-} '$INSTALLER' --dry-run; sleep 120"
}
have() { grep -q -- "$1" "$LOG" && ok "$2" || bad "$2   (missing in log: $1)"; }
lacks() { grep -q -- "$1" "$LOG" && bad "$2   (unexpected in log: $1)" || ok "$2"; }

fill_user() { # name password admin(y/n)
    goto "User account"
    step "Create your everyday" "$1" Enter
    step "full name" Enter
    step "Choose a password" "$2" Enter
    step "again to confirm" "$2" Enter
    if [ "$3" = y ]; then step "Administrator" Enter; else step "Administrator" Left Enter; fi
}
root_pw()   { goto "Root account"; step "Root (super-user)" Enter; step "Choose a root password" "$1" Enter; step "again to confirm" "$1" Enter; }
root_lock() { goto "Root account"; step "Root (super-user)" Down Enter; }

# ---------------------------------------------------------------------------
echo "== 1. UEFI, erase disk, XFCE, admin user, saved config"
launch 110 32
step "Welcome" Enter
goto "Time zone";      step "region" Enter; step "city" Down Enter
goto "Disk";           step "Disk setup" Enter; step "Choose a disk" Enter; step "File system" Enter
                       step "Swap space" Down Down Enter
                       wf "Main menu" || true; snap | grep -q "Separate home" && k Enter
fill_user hunter pw1234 y
wf "Main menu"; snap | grep -q "Root account *<not set>" && ok "root has no password yet -> flagged as not set" || bad "root flagged as not set"
root_pw rootpw1
goto "Desktop";        step "Desktop" Enter
goto "Extra software"; step "Extra software" "vlc  git" Enter
snap | grep -q "Extra software *vlc git" && ok "extra packages normalised" || bad "extra packages normalised"
goto "Save settings";  step "Saved" Enter
[ -f "$CONF" ] && ok "config file written" || bad "config file written"
grep -q "pw1234" "$CONF" 2>/dev/null && bad "config must not contain passwords" || ok "config contains no passwords"
grep -q '^USERNAME=hunter' "$CONF" 2>/dev/null && ok "config has username" || bad "config has username"
goto "INSTALL";        step "Ready to install" Left Enter
wf "Done!" && ok "reached the Done screen"
have "sgdisk -n 1:0:+1GiB -t 1:ef00" "UEFI: EFI system partition created"
have "mkfs.vfat -F32" "EFI partition formatted"
have "mkfs.ext4" "root formatted ext4"
have "xbps-install -r /mnt -SyU base-system NetworkManager" "NetworkManager in package list"
have "xfce4" "XFCE packages requested"
have " vlc " "extra package requested"
lacks " iwd " "iwd not installed"
have "grub-install --target=x86_64-efi" "UEFI grub-install"
have "useradd -m -G wheel" "admin user gets wheel"
lacks "passwd -l root" "root is NOT locked by default (password set instead)"
lacks "rootpw1" "root password never written to the log"
have "/etc/sv/NetworkManager" "NetworkManager service enabled"
lacks "/etc/sv/iwd" "iwd service not enabled"
lacks "/etc/sv/wpa_supplicant" "wpa_supplicant service not enabled (NM starts it)"
have "/etc/sv/lightdm" "display manager enabled"
lacks "/etc/sv/dhcpcd" "dhcpcd not enabled"
lacks "pw1234" "password never written to the log"
tmux kill-session -t $S 2>/dev/null

# ---------------------------------------------------------------------------
echo "== 2. BIOS, btrfs, minimal, non-admin user + root password, 80x24 terminal"
launch 80 24 VOID_INSTALL_BOOTMODE=bios
step "Welcome" Enter
goto "Disk";           step "Disk setup" Enter; step "Choose a disk" Enter; step "File system" Down Enter
                       step "Swap space" Enter
fill_user alice pw5678 n
root_pw rootpw
goto "Desktop";        step "Desktop" Down Down Down Down Enter
goto "INSTALL";        step "Ready to install" Left Enter
wf "Done!" && ok "reached the Done screen at 80x24"
have "sgdisk -n 1:0:+1MiB -t 1:ef02" "BIOS: bios_grub partition created"
have "mkfs.btrfs" "root formatted btrfs"
have "grub-install --target=i386-pc" "BIOS grub-install"
lacks "xfce4" "minimal profile has no desktop"
lacks "grub-x86_64-efi" "BIOS install does not pull EFI grub"
lacks "useradd -m -G wheel" "non-admin user is not in wheel"
lacks "passwd -l root" "root not locked when a root password is set"
lacks "rootpw" "root password never written to the log"
tmux kill-session -t $S 2>/dev/null

# ---------------------------------------------------------------------------
echo "== 3. Safety: Install refuses when settings are missing; final prompt defaults to No"
launch 110 32
step "Welcome" Enter
goto "INSTALL";        step "Not ready yet" Enter
wf "Main menu" && ok "incomplete install blocked with an explanation"
tmux kill-session -t $S 2>/dev/null

echo "== 4. Server profile: htop, sshd, docker enabled; no desktop"
launch 110 32
step "Welcome" Enter
goto "Disk";           step "Disk setup" Enter; step "Choose a disk" Enter; step "File system" Enter
                       step "Swap space" Enter
fill_user admin pw9999 y
root_lock
goto "Desktop";        step "Desktop" Down Down Down Down Enter
snap | grep -q "Desktop *Server" && ok "server selected" || bad "server selected"
goto "INSTALL";        step "Ready to install" Left Enter
wf "Done!" && ok "reached the Done screen"
have " htop " "htop installed"
have " docker " "docker installed"
have "/etc/sv/sshd" "sshd enabled"
have "/etc/sv/docker" "docker enabled"
have "/etc/sv/containerd" "containerd enabled"
have "passwd -l root" "root locked when the option is chosen"
lacks "xfce4\\|lightdm\\|pipewire" "no desktop packages"
tmux kill-session -t $S 2>/dev/null
rm -f "$LOG" "$CONF"

echo
echo "passed: $pass   failed: $failn"
[ "$failn" -eq 0 ]
