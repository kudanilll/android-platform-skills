---
name: aosp-kernel
description: "Use when building a phone's kernel for an AOSP ROM or putting one into the build: GKI or legacy (non-GKI 4.x) kernels, repo init of kernel/manifest common-android<N>-<x.y> branches, Kleaf (tools/bazel run //common:kernel_aarch64_dist), build/build.sh and BUILD_CONFIG, TARGET_KERNEL_SOURCE or TARGET_KERNEL_CONFIG that pure AOSP ignores, a KASAN or debug kernel, Image, DTB, dtbo.img and modules into boot, vendor_boot and vendor_dlkm (BOARD_VENDOR_KERNEL_MODULES, BOARD_PREBUILT_DTBOIMAGE), modules that won't load (disagrees about version, Unknown symbol, vermagic), or KMI and GKI versions."
---

# AOSP Kernel

## Overview

Pure AOSP doesn't build kernels. `build/make` packs the file at `$(PRODUCT_OUT)/kernel` into `boot.img`, and the device tree copies a prebuilt there. `TARGET_KERNEL_SOURCE`, `TARGET_KERNEL_CONFIG` and `TARGET_KERNEL_CLANG_*` belong to LineageOS (`vendor/lineage/build/tasks/kernel.mk`), as do `BOARD_KERNEL_IMAGE_NAME` and `BOARD_KERNEL_SEPARATED_DTBO`, and AOSP ignores them without a warning. `TARGET_PREBUILT_KERNEL` is a name device makefiles read, not a build system variable. So:

1. Build the kernel outside the platform tree.
2. Copy the outputs into a prebuilt directory.
3. Point the device tree at that directory.

The running kernel decides how to build it. Read it before choosing a source, a branch or a toolchain.

**On the phone, ask first** before `fastboot flash`, `fastboot boot`, `adb reboot` or anything that writes. Reading (`uname`, `/proc/config.gz`, `modinfo`, `dmesg`) is fine. Never flash a partition the bootloader lives in.

## Step 1: Read the running kernel

```bash
bash scripts/kernel-facts.sh [out-dir]    # in this skill's folder; read-only, about 3 s
```

The script prints a summary and saves `kernel.config` (from `/proc/config.gz`) next to it. Use the stock firmware when you can: it shows what the vendor blobs expect. The summary covers:

- GKI or not, and the KMI and branch
- the compiler that built the running kernel
- module signing, LTO and CFI
- KASAN mode, and whether the CPU has MTE
- each module directory: how many `.ko` files it has and whether their `vermagic` matches the kernel (with `CONFIG_MODVERSIONS` only the symbol CRCs must match, so a newer kernel of the same branch can load them)
- the DTBO index the bootloader chose

| `uname -r` looks like             | Path                                                                                                                                                                            |
| --------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `5.15.123-android13-4-...`        | GKI. The source is `common-android13-5.15`; the vendor modules come from the SoC vendor's tree. [references/gki.md](references/gki.md)                                          |
| `4.19.x-...`, `4.14.x-...`, other | Legacy. Build the tree the running kernel came from as a whole: the ROM's tree that the device tree named, else the OEM's release. [references/legacy.md](references/legacy.md) |

**Pick the source the blobs were matched to.** The vendor HALs talk to kernel drivers (camera, display, sensors) through interfaces only that tree provides. Choose, in this order:

1. The ROM tree that the device tree was ported from. Find it in `TARGET_KERNEL_SOURCE` and the ROM's manifest.
2. The OEM's release for the same firmware.
3. A third-party custom kernel, only if the user asks for it.

A kernel from another base can boot and still break a HAL.

## Step 2: Build

Follow the reference for your path. Both build a normal kernel and, when asked, a debug one. Give the debug kernel its own output directory and its own `LOCALVERSION`, such as `-kasan`, so `uname -r` shows which one runs. That doesn't stop modules from mixing: with `CONFIG_MODVERSIONS` the loader skips the release in `vermagic` and checks symbol CRCs instead. Keep the two builds' outputs in separate directories.

## Step 3: Put it into the AOSP build

Make a prebuilt directory, for example `device/<oem>/<device>-kernel/`, with a `kasan/` subdirectory for the debug kernel. Then wire it in.

```make
# device.mk (product makefile): AOSP reference devices do this (hikey960, cuttlefish)
DEVICE_KERNEL_DIR ?= device/<oem>/<device>-kernel
PRODUCT_COPY_FILES += $(DEVICE_KERNEL_DIR)/Image.gz:kernel

# BoardConfig.mk: keep the header version, page size, offsets, cmdline and partition sizes you have
DEVICE_KERNEL_DIR ?= device/<oem>/<device>-kernel                # set in both files; don't rely on one seeing the other
BOARD_INCLUDE_DTB_IN_BOOTIMG := true                         # header 2: dtb in boot; 3 and 4: in vendor_boot
BOARD_PREBUILT_DTBIMAGE_DIR := $(DEVICE_KERNEL_DIR)/dtbs     # every *.dtb, sorted and concatenated
BOARD_PREBUILT_DTBOIMAGE := $(DEVICE_KERNEL_DIR)/dtbo.img
BOARD_VENDOR_KERNEL_MODULES := $(wildcard $(DEVICE_KERNEL_DIR)/modules/*.ko)
```

- Use the image name the old kernel used (`Image.gz`, `Image.lz4`, `Image.gz-dtb`). A bootloader that expects an appended DTB needs `Image.gz-dtb`.
- For GKI module variables (`vendor_boot` and `vendor_dlkm` lists, `system_dlkm`), see [references/gki.md](references/gki.md).
- Build the debug kernel with `DEVICE_KERNEL_DIR=device/<oem>/<device>-kernel/kasan m bootimage` when only `boot.img` changes (a legacy kernel whose drivers are built in). A full `m` would also put it into `recovery.img` and the other images. A GKI debug kernel needs its modules too: name those images ([references/gki.md](references/gki.md)). Run `m bootimage` again without the variable afterwards, to put the normal `boot.img` back in `out/`.
- Remove what pointed at the old kernel:
  - the LineageOS `TARGET_KERNEL_*` lines
  - kernel modules in `proprietary-files.txt`, because modules built for another kernel fail on its symbol CRCs or its `vermagic`
- Check the image you built against the image the phone runs now. `unpack_bootimg --boot_img out/target/product/<device>/boot.img` (`system/tools/mkbootimg`) prints the header version, the cmdline, the page size and the dtb size; they must match.
- **Never raise `BOARD_BOOTIMAGE_PARTITION_SIZE` past the real partition.** If a debug kernel is too big, make it smaller: outline instead of inline KASAN, or fewer debug options.

## Step 4: Test with a way back

1. **Back up first:**
   - the phone's `boot`, `dtbo`, `vbmeta` and the partitions it has of `init_boot` (launched with Android 13 or later), `vendor_boot` (header 3 or 4) and `recovery` (no recovery-as-boot), from the build it runs now (the ROM's `out/` or its OTA package)
   - the stock firmware images
2. **Kernel-only changes:** try `fastboot boot out/target/product/<device>/boot.img` first. It boots once from RAM, with the phone's current dtbo, `vendor_boot` and modules, and writes nothing. It is wrong for changes that need new modules or a new dtbo. On phones with `init_boot`, `boot.img` holds only the kernel. Some bootloaders refuse `fastboot boot`; then flash `boot` after the backup, and roll back with the saved image.
3. **Changes that need new modules, a new dtbo or a new `vendor_boot`:** flash the images of one build together, after the user agrees:
   - `boot`, `dtbo`, `vbmeta`, and `init_boot` and `vendor_boot` where they exist, in the bootloader. With a separate `recovery` partition, the build puts the new kernel there too; flash it only after `boot` is proven
   - `vendor_dlkm` and `system_dlkm` in fastbootd (`fastboot reboot fastboot`)
   - see `aosp-device-debugging`, references/flashing.md
4. **Roll back:** flash the saved images.
5. **Check:** run `bash scripts/kernel-facts.sh` again and compare with the stock summary. The version and build time should be new, every module directory should match the kernel, and the module count should be what it was. Also run `adb shell dmesg | grep -E 'disagrees about version|Unknown symbol|module verification failed|BUG: KASAN'`.
6. **After a panic:** read pstore with `aosp-device-debugging`.

## Common mistakes

| Mistake                                                         | Instead                                                                                                                                          |
| --------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ |
| Keeping `TARGET_KERNEL_SOURCE` in a pure AOSP tree              | AOSP ignores it; build the kernel and wire in the prebuilt                                                                                       |
| `--kasan` on GKI expecting generic KASAN                        | GKI's defconfig picks `KASAN_HW_TAGS`, which needs MTE. Ask for generic or SW_TAGS mode ([references/gki.md](references/gki.md))                 |
| Choosing a compiler or flags by hand                            | Use what the tree is known to build with: `common/build.config.constants` for GKI, the ROM's kernel makefile for legacy trees                    |
| Mixing modules or images from two builds                        | `Image`, `vendor_boot`, `vendor_dlkm`, `system_dlkm` and `dtbo` from one build, flashed together                                                 |
| Flashing the `boot*.img` from the kernel build's dist directory | Flash the `boot.img` the AOSP build makes, with the device's header, cmdline and AVB                                                             |
| Moving modules between `vendor_boot` and `vendor_dlkm`          | Keep each module where the stock build had it, and keep the load order. Storage, clock and regulator modules must load before `super` is mounted |
| Raising the boot partition size so a KASAN kernel fits          | Make the kernel smaller; the partition size is fixed on the phone                                                                                |

## Sources

- [Build kernels](https://source.android.com/docs/setup/build/building-kernels), [Android common kernels](https://source.android.com/docs/core/architecture/kernel/android-common), [GKI release builds](https://source.android.com/docs/core/architecture/kernel/gki-release-builds), [Kernel module interface versioning](https://source.android.com/docs/core/architecture/kernel/gki-versioning), [Boot image header](https://source.android.com/docs/core/architecture/bootloader/boot-image-header), [DTB and DTBO](https://source.android.com/docs/core/architecture/dto/partitions)
- Kleaf docs in `build/kernel/kleaf/docs/` (`kasan.md`, `kernel_config.md`, `cheatsheet.md`), and `grep -rn flag_alias build/kernel/kleaf/` for the flags your checkout has
- In the AOSP tree: `build/make/core/Makefile` (`INSTALLED_KERNEL_TARGET`, `BOARD_PREBUILT_DTBIMAGE_DIR`, the module variables), `device/linaro/hikey` and `device/google/cuttlefish` (a prebuilt kernel wired in)
- LineageOS `vendor/lineage`: `build/tasks/kernel.mk` and `config/BoardConfigKernel.mk`, the flags a LineageOS kernel tree is built with
