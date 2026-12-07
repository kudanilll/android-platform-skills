# GKI kernels

## Contents

- Branch and KMI
- Sync and build
- KASAN and other debug builds
- Vendor modules
- Wiring the outputs into AOSP
- What must stay the same

## Branch and KMI

- A GKI release reads `w.x.y-android<N>-<k>-...`. Its KMI is `w.x-android<N>-<k>` and its source branch is `common-android<N>-w.x`. Here `android<N>` is the Android release the kernel branch was made for, not the Android version the phone runs. `<k>` is the KMI generation, which changes only when a security fix has to break the KMI.
- Vendor modules are built against one KMI. A kernel from another branch or generation won't load them. Stay on the phone's branch.
- Branches:
  - `common-android13-5.15` is the tip.
  - `common-android13-5.15-YYYY-MM` matches one monthly GKI release.
  - `-lts` follows the upstream LTS releases.
  - List all of them with `git ls-remote https://android.googlesource.com/kernel/manifest 'refs/heads/common-android*'`.
- Branches up to `common-android17-6.18` exist (and `common-android18-7.3` and `common-android-mainline`).

## Sync and build

```bash
repo init -u https://android.googlesource.com/kernel/manifest -b common-android13-5.15
repo sync -c -j8
tools/bazel run //common:kernel_aarch64_dist -- --destdir=out/dist    # Kleaf: Image, Image.lz4, vmlinux, System.map, GKI modules, system_dlkm
```

- **The toolchain comes from the manifest** (`prebuilts/clang`). The version is `CLANG_VERSION` in `common/build.config.constants`, for example `r450784e` for `android13-5.15`. Don't use the platform's clang or the host's.
- **Kleaf or build.sh:**
  - Kleaf (`tools/bazel`) is the build for Android 13 branches and newer.
  - `build/build.sh` is not supported on `android14` branches and newer.
  - Older branches use `BUILD_CONFIG=common/build.config.gki.aarch64 build/build.sh`, which writes to `out/<branch>/dist`.
- **Build commands:**
  - `tools/bazel build //common:kernel_aarch64` builds `vmlinux` and the in-tree modules only.
  - `--config=local` keeps intermediate files in `out/cache/` for faster rebuilds.
  - `tools/bazel run //common:kernel_aarch64_config -- menuconfig` changes the defconfig.
- **Kleaf versions differ.** Each kernel branch's manifest pins its own `kernel/build` revision, so flags differ between branches. List the ones your checkout has with `grep -rn 'flag_alias' build/kernel/kleaf/` (newer checkouts keep them in `kleaf/bazelrc/flags.bazelrc`, the 2022 one in `kleaf/common.bazelrc`).

## KASAN and other debug builds

`gki_defconfig` for arm64 already sets `CONFIG_KASAN=y` with `CONFIG_KASAN_HW_TAGS=y`. That mode uses the CPU's Memory Tagging Extension. On a CPU without MTE (`kernel-facts.sh` prints `CPU MTE: no`), KASAN stays off and reports nothing. `--kasan` keeps the defconfig's mode: Kleaf's `kasan_any_mode` adds `CONFIG_KASAN=y` and inline instrumentation and leaves the mode alone. So on most phones, ask for generic or software-tag KASAN explicitly.

| Kernel branch             | `kernel/build` pinned                        | How to get a KASAN that works without MTE                                                                                                                                                                                                                                            |
| ------------------------- | -------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `android15-6.6` and newer | `main-kernel-build-2024`, `main-kernel-202x` | `tools/bazel run --kasan_generic //common:kernel_aarch64_dist` (outline, `KASAN_GENERIC`, HW and SW tags off), or `--kasan_sw_tags`                                                                                                                                                  |
| `android14-*`             | `main-kernel-build-2023`                     | `--kasan_sw_tags`, or `--kasan` with `--defconfig_fragment=//path:kasan_generic_defconfig`: a file with `CONFIG_KASAN_GENERIC=y` and `# CONFIG_KASAN_HW_TAGS is not set`, exported with `exports_files` in that package's `BUILD.bazel`. Only the last `--defconfig_fragment` counts |
| `android13-*`             | `master-kernel-build-2022`                   | Kleaf has only `--kasan`. Use `build/build.sh` with a config of your own (below)                                                                                                                                                                                                     |

- Any KASAN build forces `--lto=none`. Passing another `--lto` fails the build, and so does `--config=fast` (it asks for thin LTO); use `--config=local` instead.
- `--kasan` also turns on KCOV and panic on warning, sets `FRAME_WARN` to 0, and turns off KASLR and the shadow call stack.
- **Modes:**
  - Generic KASAN sets aside an eighth of memory for shadow and slows the phone down most.
  - SW_TAGS works on any arm64 CPU and costs less, but misses some bugs.
- `--kasan` changes the KMI that modules are built against, so every module must come from the same KASAN build: the GKI ones in `system_dlkm` and all vendor modules. That needs the vendor source (next section).
- **Android 13 branches, generic KASAN with build.sh.** `build.config.gki_kasan.aarch64` only sources `build.config.gki_kasan`, which defines `update_kasan_config` and builds no `system_dlkm`. Write `common/build.config.gki_kasan_generic.aarch64` that sources the same three files, adds the `system_dlkm` lines from `build.config.gki.aarch64` (`BUILD_SYSTEM_DLKM=1`, `MODULES_LIST=${ROOT_DIR}/${KERNEL_DIR}/android/gki_system_dlkm_modules`, `MODULES_ORDER=android/gki_aarch64_modules`), and then redefines `update_kasan_config` with the same `scripts/config` call plus `-d KASAN_HW_TAGS -e KASAN_GENERIC`, followed by `olddefconfig`. Build with `BUILD_CONFIG=common/build.config.gki_kasan_generic.aarch64 OUT_DIR=out/kasan DIST_DIR=out/kasan/dist build/build.sh`.
- AOSP's KASAN configs turn on `KASAN_PANIC_ON_WARN` and `PANIC_ON_WARN_DEFAULT_ENABLE`: the first report, or any `WARN()` in a vendor driver, panics the phone. To keep it running and collect every report, turn both off in your config and add `kasan_multi_shot` to the cmdline.
- Check that the mode applied: `grep KASAN out/dist/.config` if the dist has it. Otherwise read the build's `.config`, or after boot `adb shell zcat /proc/config.gz | grep KASAN` and `dmesg | grep KernelAddressSanitizer`.

## Vendor modules

- GKI builds only the core kernel, its modules and `system_dlkm`. The SoC and board drivers in `vendor_boot` and `vendor_dlkm` come from the SoC vendor's tree, published by the phone maker for each firmware: for example Qualcomm's `kernel_platform`, or MediaTek's kernel plus `vendor/mediatek/kernel_modules`.
- **Without that source:** keep the stock vendor modules and build only changes that keep the KMI: the same branch and generation, and no KASAN. With `CONFIG_MODVERSIONS`, a module loads only if the symbol CRCs it was built with match.
- **With that source:** build it with its own script or Kleaf targets, pointed at the same `common/` and the same flags (`--kasan...`, `--lto=none`). Collect the modules and their `*.modules.load` lists from its dist directory.
- **Signing:** modules in `system_dlkm` are signed with a key the build generates, and `CONFIG_MODULE_SIG_PROTECT` keeps unsigned modules from using protected symbols. Ship `system_dlkm` from the build that made the `Image`.

## Wiring the outputs into AOSP

```make
KERNEL_DIR := device/<oem>/<device>-kernel
PRODUCT_COPY_FILES += $(KERNEL_DIR)/Image.lz4:kernel

BOARD_VENDOR_RAMDISK_KERNEL_MODULES := $(addprefix $(KERNEL_DIR)/,$(shell cat $(KERNEL_DIR)/vendor_boot.modules.load))
BOARD_VENDOR_RAMDISK_KERNEL_MODULES_LOAD := $(shell cat $(KERNEL_DIR)/vendor_boot.modules.load)
BOARD_VENDOR_KERNEL_MODULES := $(addprefix $(KERNEL_DIR)/,$(shell cat $(KERNEL_DIR)/vendor_dlkm.modules.load))
BOARD_VENDOR_KERNEL_MODULES_LOAD := $(shell cat $(KERNEL_DIR)/vendor_dlkm.modules.load)
BOARD_USES_VENDOR_DLKMIMAGE := true
BOARD_PREBUILT_SYSTEM_DLKMIMAGE := $(KERNEL_DIR)/system_dlkm.img    # or BOARD_SYSTEM_KERNEL_MODULES and _LOAD
```

- Keep the module lists and their order from the stock build:
  - `vendor_dlkm`: `/vendor_dlkm/lib/modules/modules.load` and `modules.blocklist` on the phone.
  - First stage: unpack the stock `vendor_boot` (`unpack_bootimg --boot_img vendor_boot.img --out vb`, then `lz4 -dc vb/vendor_ramdisk00 | cpio -idm` in an empty directory, or `gzip -dc`) and read `lib/modules/modules.load`, `modules.load.recovery` and `modules.blocklist`.
  - The matching variables: `BOARD_VENDOR_RAMDISK_RECOVERY_KERNEL_MODULES_LOAD`, `BOARD_VENDOR_KERNEL_MODULES_BLOCKLIST_FILE` and `BOARD_VENDOR_RAMDISK_KERNEL_MODULES_BLOCKLIST_FILE`.
- Qualcomm mixed builds (`kernel_platform`) configure the vendor side from a second `.config` (`msm-kernel`). Give it the same KASAN lines, then check that both `vmlinux.symvers` files list the same CRCs.
- `BOARD_DO_NOT_STRIP_VENDOR_MODULES := true` keeps debug symbols in the modules. A KASAN report then names source lines, but the images get bigger.
- Build with `m`, or name the images: `m bootimage vendorbootimage vendor_dlkmimage system_dlkmimage vbmetaimage`.

## What must stay the same

- **The KMI branch and generation.** Don't change exported structures or `gki_defconfig` in a kernel meant for daily use.
- **Boot settings:**
  - `BOARD_BOOT_HEADER_VERSION`
  - the page size
  - `BOARD_KERNEL_CMDLINE` and `BOARD_BOOTCONFIG` (`androidboot.*`)
  - the partition sizes, `BOARD_INIT_BOOT_IMAGE_PARTITION_SIZE` included: on phones that launched with Android 13 or later the generic ramdisk lives in `init_boot`, and `boot` holds only the kernel
  - the AVB keys and chained partitions
- **The DTB and DTBO.** Change them only together with the kernel tree they came from.
- **The kernel requirements of the Android release:**
  - `check_vintf` compares the kernel version and configs with the framework compatibility matrix (`hardware/interfaces/compatibility_matrices/compatibility_matrix.<level>.xml`).
  - The matrix that applies is the one for the device's target FCM level, not the newest. Its kernel configs come from `kernel/configs/<release letter>/android-<w.x>/`; a 5.15 kernel on a phone that launched with Android 13 is checked against `t/android-5.15`, even when the ROM is Android 17.
  - A tip-of-branch kernel meets the sublevel. An old dated branch may not.
