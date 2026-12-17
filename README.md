# Void Linux – friendly installer edition

A Void Linux live ISO whose installer works like **archinstall**: one main menu where
every setting is visible, you fill in what you need, then press **INSTALL**. It uses a
classic full-screen blue/grey text UI (`dialog`) with a medium-size console font instead
of archinstall's small, black-and-white, top-left Textual UI.

```
 ┌──────────────────────────── Main menu ─────────────────────────────┐
 │ Network          Connected (Wi-Fi: HomeNet)                        │
 │ Keyboard layout  us                                                │
 │ Language         en_US.UTF-8                                       │
 │ Time zone        Europe/Amsterdam                                  │
 │ Disk             Erase /dev/nvme0n1 -> ext4, 4G swap               │
 │ User account     hunter (administrator)                            │
 │ Root account     locked (use sudo)                                 │
 │ Computer name    void                                              │
 │ Desktop          XFCE                                              │
 │ Extra software   none                                              │
 │ Download server  repo-default.voidlinux.org/current                │
 │ Bootloader       GRUB (UEFI, 64-bit), automatic                    │
 │ Save settings    write your choices to a file for later            │
 │ INSTALL          Ready - start the installation                    │
 │ Exit             leave the installer                               │
 └────────────────────────────────────────────────────────────────────┘
```

## What differs from stock Void

| | Official live ISO | This ISO |
|---|---|---|
| Installer | `void-installer` (cfdisk + manual mountpoints) | `void-install`: guided, auto-partitioning, plain-language summary & errors |
| Networking | dhcpcd + wpa_supplicant by hand | **NetworkManager + nmtui** preconfigured; no hand-written configs |
| Live → installed | network must be set up again | live NetworkManager connections are copied to the new system |
| Desktops | choose a different ISO per desktop | XFCE, KDE Plasma, GNOME, LXQt, **Server** or Minimal from one menu |
| Console | tiny default font | Terminus font sized from your screen resolution |

Everything else is untouched Void: xbps, runit, the normal repositories, glibc.

### Networking details

Wi-Fi uses NetworkManager's default backend, **wpa_supplicant**, which Void's `NetworkManager`
package depends on. NetworkManager starts it on demand over D-Bus, so there is no separate
`wpa_supplicant` or `dhcpcd` service to enable (the installer makes sure neither is enabled,
since they would fight NetworkManager). Nothing is ignored or force-removed, so `xbps`
stays fully consistent.

## Building the ISO

Needs a Void Linux machine, root, and internet (it uses upstream
[void-mklive](https://github.com/void-linux/void-mklive), pinned to a known commit).

```sh
sudo ./build.sh                 # -> void-friendly-x86_64-YYYYMMDD.iso
sudo ./build.sh -o my.iso
```

Try it safely first: `tests/boot-qemu.sh my.iso uefi` (or `bios`), then write it to USB
with `dd` or similar. On boot the installer starts by itself on the first console.

### Server profile

No desktop. Installs `htop`, `openssh` (**sshd enabled**), `docker` + `docker-compose`
(**docker and containerd enabled**); your user is added to the `docker` group (note: that
is root-equivalent on a server). Graphics, audio and Bluetooth extras are skipped.

## Using the installer

Left the installer by accident? Type **`installer`** (aliases: `void-install`, `void-installer`) at
any prompt; it re-runs itself with sudo. This is also printed on the login screen and when it exits.

Work the main menu top to bottom (Network first – the install downloads Void):

1. **Network** – opens `nmtui`: *Activate a connection*, pick Wi-Fi, type the password.
   Ethernet connects automatically. There is a built-in connection test.
2. **Disk** – *Erase a whole disk* (recommended: EFI/BIOS-aware GPT layout, ext4/btrfs/xfs,
   optional swap and separate `/home`), or *manual* (opens `cfdisk`, then you assign root,
   EFI, swap, home from a list).
3. **User account**, **Desktop**, and anything else you want to change.
4. **INSTALL** shows a full summary, spelling out what will be erased, and defaults to **No**.

The installer then partitions, formats, installs packages with `xbps-install`, configures
users/locale/time zone/services, builds a generic initramfs and installs GRUB. If a step
fails you get a plain-language explanation plus the last log lines; the full log is
`/var/log/void-install.log` (copied to the new system as well).

What gets configured for you: NetworkManager + dbus + chrony enabled, display manager
and polkit for desktop profiles, PipeWire audio, Bluetooth (if hardware present), user in
`wheel audio video cdrom optical floppy network [bluetooth]`, `sudo` for administrators
(root locked by default), CPU/GPU firmware and Mesa Vulkan/VA-API drivers where detected,
an X11 keyboard layout matching your console keymap.

Save/reuse settings: *Save settings* writes `/root/void-install.conf` (never passwords);
`void-install --config FILE` loads it. `void-install --dry-run` walks through everything
without touching anything.

## Not (yet) supported – be aware

* **Network install only.** Unlike `void-installer`'s "local" source, packages are always
  downloaded, so an internet connection is required (like archinstall). An offline
  copy-from-ISO mode isn't implemented.
* No disk encryption (LUKS/LVM), no "install alongside Windows" resizer, no Secure Boot
  signing, no musl, x86_64 only. Manual mode keeps existing partitions/other OSes and
  enables `os-prober` for GRUB.
* NVIDIA proprietary drivers live in the *nonfree* repo and are not installed; the open
  `nouveau` driver is used. Enable `void-repo-nonfree` after install if you need them.

## Testing status – read this

Tested here **without root**, so the parts that need root were **not** run end to end:

| Check | How | Result |
|---|---|---|
| `tests/unit.sh` | pure logic: partition naming, layouts, account rules, profiles, config parsing | see below |
| `tests/ui-smoke.sh` | real UI in tmux, dry-run, UEFI+BIOS, 110x32 and 80x24; asserts on screens *and* the exact commands logged | see below |
| `tests/check-packages.sh` | every package exists in the live Void repo and all 6 profiles resolve | 6/6 ok |
| **Not run:** partitioning, mkfs, chroot configuration, GRUB, `build.sh`, booting the ISO | need root / a VM | **untested** |

Please do the first real install in a VM (`tests/boot-qemu.sh`), look at
`/var/log/void-install.log` if anything fails, and report what you see.

## Licence and publishing

Code in this repo: **BSD-2-Clause** (`LICENSE`). The ISO bundles software under many other
licences; see **`LEGAL.md`** for what to publish with it (package manifest `*.packages.tsv`,
checksum, source-availability note) and the trademark note. *Unofficial: not affiliated with
the Void Linux project.* Publish the ISO as a release asset, not in git.

## Layout

```
build.sh                         builds the ISO via void-mklive (+ manifest and checksum)
tools/postsetup.sh               writes the package/licence manifest during the build
LICENSE, LEGAL.md                BSD-2-Clause licence; redistribution & trademark notes
iso-overlay/                     copied into the live root
  usr/bin/void-install           the installer (bash + dialog); `installer` and `void-installer` are symlinks
  usr/share/void-install/dialogrc  blue/grey colour theme
  etc/skel/.bash_profile         auto-starts the installer on tty1
  etc/issue, etc/motd            live banner
tests/                           unit.sh, ui-smoke.sh, check-packages.sh, boot-qemu.sh
```
