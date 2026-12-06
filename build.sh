#!/usr/bin/env bash
# Build a KernelSU kernel for the Huawei P Smart 2018 (FIG-LX1 "figo").
# Base: LineageOS hi6250 kernel @ 97a757c (lineage-16.0). Nothing here touches a phone.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
KDIR="${KDIR:-$HOME/kernel_hi6250}"
TC="${TC:-$HOME/gcc-aarch64/bin/aarch64-linux-android-}"   # AArch64 kernel toolchain prefix

# 1. Base kernel source, pinned to the exact revision this was verified against
REV=97a757c4464e687a83ccc2de122b5cd960aa0e3a    # lineage-16.0
if [ ! -d "$KDIR" ]; then
  mkdir -p "$KDIR"; git -C "$KDIR" init -q
  git -C "$KDIR" remote add origin https://github.com/LineageOS/android_kernel_huawei_hi6250
  git -C "$KDIR" fetch -q --depth 1 origin "$REV"
  git -C "$KDIR" checkout -q FETCH_HEAD
fi
cd "$KDIR"

# 2. KernelSU v0.9.5 (supports non-GKI 4.9), added as a symlink
[ -d KernelSU ] || git clone --depth 1 -b v0.9.5 https://github.com/tiann/KernelSU
ln -sf ../KernelSU/kernel drivers/kernelsu

# 3. Wire it into the build (idempotent)
grep -q 'drivers/kernelsu/Kconfig' drivers/Kconfig || \
  git apply "$HERE/kernelsu-integration.patch"
grep -q 'drivers/kernelsu/Kconfig' drivers/Kconfig
grep -q 'obj-$(CONFIG_KSU) += kernelsu/' drivers/Makefile

# 4. Match the stock version string so later modules load (vermagic)
echo "-g97a757c" > .scmversion

# 5. Config + build
make O=out ARCH=arm64 CROSS_COMPILE="$TC" HOSTCFLAGS=-fcommon merge_hi6250_defconfig
grep -E 'CONFIG_KSU=y|CONFIG_KPROBES=y' out/.config
make O=out ARCH=arm64 CROSS_COMPILE="$TC" HOSTCFLAGS=-fcommon -j"$(nproc)" Image.gz

echo "Built: $KDIR/out/arch/arm64/boot/Image.gz"
echo "Now repack it into the boot image with magiskboot and dd it (see README step 3)."
