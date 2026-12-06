# Rooting the Huawei P Smart 2018 (FIG-LX1) with KernelSU

On-device root for apps (no PC needed) on a Huawei P Smart 2018 running LineageOS 16
(Android 9). I couldn't root it the usual way with Magisk, so I compiled KernelSU into
the kernel and wrote it to the `kernel` partition with `dd` from inside Android. This is
a guide on what I did and how you can do it yourself.

Checked on my phone on 2026-12-06: the running kernel reports `CONFIG_KSU=y`, and an app
on the KernelSU allowlist (Termux) returns `uid=0` from `su`.

## Device and end state

What the phone runs **after** all the steps, and what this guide was verified on. You
start from stock Huawei EMUI 9 and finish here.

| | |
|---|---|
| Model | Huawei P Smart 2018, FIG-LX1/FIG-L31, Kirin 659 (hi6250) |
| OS | LineageOS 16.0 (`16.0-20210205-NIGHTLY-figo`), Android 9 |
| Kernel | `4.9.148-lineage-g97a757c` (4.9, non-GKI) |
| Bootloader | unlocked (`ro.boot.verifiedbootstate = orange`) |
| Root | KernelSU v0.9.5 |

Prerequisites: an unlocked bootloader and a Linux machine with the LineageOS `figo`
kernel source and an AArch64 toolchain.

## The whole path (overview)

Stock EMUI → unlocked bootloader → LineageOS → KernelSU root. Steps 1 and 2 are
standard and summarised; the KernelSU part (step 3) is detailed below, each sub-step
linked.

1. **Unlock the bootloader.** Huawei stopped issuing unlock codes, so I used **PotatoNV
   over the testpoint**: short the testpoint pad on the mainboard to boot into the Kirin
   bootrom (USB download mode), run PotatoNV on a PC to read the unlock code, then
   `fastboot oem unlock <code>`.
2. **Install LineageOS 16.** Follow the [official LineageOS figo guide](https://wiki.lineageos.org/devices/figo/install).
   The build running here is `16.0-20210205-NIGHTLY-figo`.
3. **Root with KernelSU** (details below):
   [why this way](#why-kernelsu-and-dd-what-i-ran-into) →
   [bootstrap root](#1-bootstrap-root-only-needed-to-flash-the-first-time) →
   [build the kernel](#2-build-the-kernelsu-kernel) →
   [repack + flash](#3-repack-into-the-boot-image-and-flash) →
   [grant apps](#4-grant-apps-root) →
   [verify](#5-verify)

### Testpoint (figo mainboard)

![figo testpoint location](docs/testpoint.jpg)

The **red circle** marks the test point (a small gold pad). The **red arrow** points to
the metal shield next to it, which is one of the grounded spots you can short it to: with
the phone off and unplugged, bridge the circled pad to that metal, then connect USB to
drop the Kirin into bootrom (USB download) mode for PotatoNV.

## Why KernelSU and dd (what I ran into)

- **Magisk:** on this phone Magisk has to go into the recovery ramdisk (there's no boot
  ramdisk to patch), which means booting to recovery on every reboot. I didn't get
  working root that way (the app installed but `/data/adb/magisk` was never created), so
  I used KernelSU, which compiles into the kernel and skips the ramdisk entirely.
- **fastboot:** fastboot flashing didn't work for me on this phone, so instead of
  flashing from the bootloader I wrote the `kernel` partition from inside Android with
  `dd` (step 3).

## 1. Bootstrap root (only needed to flash the first time)

LineageOS ships ADB root:

1. Settings > Developer options > **Root access** = "ADB and apps" (ADB is enough).
2. `adb root` → adbd now runs as uid 0.

That is enough privilege to `dd` the new kernel. It is not the goal; app root comes
from KernelSU below.

## 2. Build the KernelSU kernel

```bash
cd ~/kernel_hi6250      # LineageOS figo kernel source

# KernelSU v0.9.5 supports non-GKI 4.9 kernels. The driver goes in as a symlink:
git clone --branch v0.9.5 https://github.com/tiann/KernelSU ~/KernelSU
ln -sf ../KernelSU/kernel drivers/kernelsu
# (KernelSU's setup adds the Kconfig/Makefile "source" lines; confirm they're there.)

# Match the stock version string, or modules built later won't load (vermagic):
echo "-g97a757c" > .scmversion

TC=$HOME/gcc-aarch64/bin/aarch64-linux-android-

# Config: must end with CONFIG_KSU=y and CONFIG_KPROBES=y
make O=out ARCH=arm64 CROSS_COMPILE=$TC HOSTCFLAGS=-fcommon merge_hi6250_defconfig
grep -E 'CONFIG_KSU=y|CONFIG_KPROBES=y' out/.config

# Build the kernel image
make O=out ARCH=arm64 CROSS_COMPILE=$TC HOSTCFLAGS=-fcommon -j"$(nproc)" Image.gz
# -> out/arch/arm64/boot/Image.gz
```

Build gotcha: **`HOSTCFLAGS=-fcommon` is required.** With gcc 10+ on the host, the
bundled `scripts/dtc` fails to link with `multiple definition of 'yylloc'` (gcc 10
defaults to `-fno-common`; the 4.9 dtc predates that).

The `kernelsu/Kconfig` and `kernelsu/` lines in `drivers/Kconfig` and `drivers/Makefile`
are the only kernel-source changes; they are in [`kernelsu-integration.patch`](kernelsu-integration.patch),
and [`build.sh`](build.sh) runs the whole thing.

## 3. Repack into the boot image and flash

The `kernel` partition holds an Android boot image (`ANDROID!` header), not a raw
kernel. Replace the kernel inside a copy of the current boot image so the header and
ramdisk are preserved. `magiskboot` does this.

First back up the current partition and pull it off the phone. On this device the
`kernel` partition is **`/dev/block/bootdevice/by-name/kernel`** (`mmcblk0p31`):

```bash
adb root
adb shell 'dd if=/dev/block/bootdevice/by-name/kernel of=/data/local/tmp/kernel_backup.img bs=4M'
adb pull /data/local/tmp/kernel_backup.img .
```

Swap the kernel and repack:

```bash
magiskboot unpack kernel_backup.img          # -> kernel, ramdisk.cpio, ...
cp out/arch/arm64/boot/Image.gz kernel       # replace with the KernelSU kernel
magiskboot repack kernel_backup.img kernel_ksu.img
```

Flash and verify the write, then reboot:

```bash
adb push kernel_ksu.img /data/local/tmp/
adb shell 'dd if=/data/local/tmp/kernel_ksu.img of=/dev/block/bootdevice/by-name/kernel bs=4M'
adb shell 'md5sum /data/local/tmp/kernel_ksu.img /dev/block/bootdevice/by-name/kernel'  # must match
adb reboot
```

### Revert

```bash
adb shell 'dd if=/data/local/tmp/kernel_backup.img of=/dev/block/bootdevice/by-name/kernel bs=4M'
adb reboot
```

## 4. Grant apps root

1. Install the matching manager, **KernelSU v0.9.5** (`me.weishu.kernelsu`).
2. Open it; it should report KernelSU as working.
3. Enable the SuperUser toggle per app (e.g. Termux).

The grant is stored in `/data/adb/ksu/.allowlist` and survives reboot. KernelSU is in
the kernel, so root is permanent; there's nothing to re-arm per boot. Scripts placed in
`/data/adb/service.d/*.sh` run as root at boot.

## 5. Verify

```bash
# running kernel has KernelSU compiled in
adb shell 'zcat /proc/config.gz | grep -E "CONFIG_KSU=y|CONFIG_KPROBES=y"'
adb shell 'uname -a'           # 4.9.148-lineage-g97a757c ...

# from a granted app (on-device, no PC):
#   $ su -c id
#   uid=0(root) gid=0(root) ... context=u:r:su:s0

# a non-allowlisted caller (plain adb shell, uid 2000) has no su. This is expected:
adb unroot && adb shell 'id; su -c id 2>&1'   # uid=2000, "su: not found"
```

## What's in this repo

| Path | What |
|---|---|
| `README.md` | this guide |
| `build.sh` | clones the base kernel + KernelSU and builds `Image.gz` with the exact flags |
| `kernelsu-integration.patch` | the two `drivers/` lines that wire KernelSU in |
| `extras/su.c`, `extras/local-root.rc` | a minimal setuid-`su` + permissive-boot alternative to KernelSU (optional, not needed if you use KernelSU) |

## You also need (external, not redistributed here)

- Base kernel: [LineageOS `android_kernel_huawei_hi6250`](https://github.com/LineageOS/android_kernel_huawei_hi6250) (revision `97a757c`, `lineage-16.0`)
- [KernelSU](https://github.com/tiann/KernelSU) v0.9.5 (kernel side + the manager APK, from its releases)
- [Magisk](https://github.com/topjohnwu/Magisk/releases) for `magiskboot` (used only to repack the boot image)
- An AArch64 kernel toolchain (I used `aarch64-linux-android-` gcc 4.9)

## Verification status

| Claim | How it was checked |
|---|---|
| Running kernel has `CONFIG_KSU=y` + `CONFIG_KPROBES=y` | live `/proc/config.gz` |
| App (Termux) gets uid 0 via KernelSU | `/data/adb/ksu/.allowlist` + live `su -c id` |
| Magisk is not the root path | `/data/adb/magisk` absent |
| Boot images are `ANDROID!` format; partition = `mmcblk0p31` | checked on device |
| `HOSTCFLAGS=-fcommon` fixes the `dtc` link error | reproduced on the build host |
| Full `Image.gz` build reproduces the kernel | rebuild in progress at time of writing |
