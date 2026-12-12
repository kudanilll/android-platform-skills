# Legacy (non-GKI) kernels

## Contents

- Source and toolchain
- Configure and build
- KASAN and other debug builds
- DTB and DTBO
- Modules

## Source and toolchain

A legacy kernel (4.4 to 4.19, and 5.4 on phones that launched before GKI) is one tree with the SoC and board drivers inside. Build that tree as a whole.

- **Which tree:** the one the device tree was ported with. LineageOS device trees name it in `BoardConfig.mk` (`TARGET_KERNEL_SOURCE`), with the defconfigs in `TARGET_KERNEL_CONFIG`; the repository and branch are in the ROM's manifest. Clone that branch. `TARGET_KERNEL_CONFIG` is often split between a common tree and the device tree (merlin: `vendor/mt6768_defconfig` in `mt6768-common`, then `+= vendor/merlin.config` in `merlinx`): collect every line.
- **Build it the way the ROM did, on the ROM branch that last shipped the device.** That is the only combination known to compile and boot. Check the branch in LineageOS's `hudson` repository (`lineage-build-targets`): a device can be listed on an older branch only, and the newer branch's kernel makefile may no longer handle its kernel. LineageOS (`vendor/lineage/build/tasks/kernel.mk`, `config/BoardConfigKernel.mk`) uses:
  - the platform's clang (`LLVM_AOSP_PREBUILTS_VERSION`), unless the device sets `TARGET_KERNEL_CLANG_VERSION` or `TARGET_KERNEL_CLANG_PATH`. A path under `prebuilts/clang/kernel/` is a LineageOS-only repository that an AOSP checkout lacks: merlin's `clang-r416183b` is `LineageOS/android_prebuilts_clang_kernel_linux-x86_clang-r416183b` (`snippets/lineage.xml` gives its path, `prebuilts/clang/kernel/linux-x86/clang-r416183b`, and its branch, `lineage-20.0`, which later LineageOS releases still use). Clone that branch
  - `LLVM=1 LLVM_IAS=1 CC=clang LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu-`
  - **`CROSS_COMPILE` only when the kernel's `Makefile` needs it.** lineage-23.2 passes it for kernels older than 5.10; lineage-24.0 passes it for none. Read the top `Makefile` (or `scripts/Makefile.clang`): with `CLANG_TARGET_FLAGS_arm64` in it, clang gets `--target` from `ARCH` and no GCC tools are needed (LineageOS's 4.19 mt6768 kernel has it). An older 4.x `Makefile` adds `--target` only when `CROSS_COMPILE` is set, and without it clang builds for the host. Then, on Ubuntu: `apt install binutils-aarch64-linux-gnu binutils-arm-linux-gnueabi`, and `CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnueabi-` (the second one for the 32-bit vDSO)
  - make, flex, bison and m4 from `prebuilts/build-tools`, lz4 and pahole from `prebuilts/kernel-build-tools`, host flags pointing at those prebuilts, and `TARGET_BOARD_PLATFORM=<platform>`, which some Qualcomm trees read. On a plain Ubuntu VM, the distribution's `bc bison flex libssl-dev libelf-dev cpio` do the same job
  - `DTC_EXT=<host dtc>` when the device builds a DTBO image. It matters only if the tree's `scripts/Makefile.lib` reads it; others (merlin's) build their own `scripts/dtc`
- **The platform's clang version** is `ClangDefaultVersion` in `build/soong/cc/config/global.go` (`clang-r596125` in Android 17 QPR2). Its path is `prebuilts/clang/host/linux-x86/<version>`.
- **Other trees:** read the compiler that built the running kernel in `kernel-facts.sh` (`built with:`). An OEM release states its compiler in its README or build script. If a newer clang fails on old code, try the version the kernel was built with before patching warnings.

## Configure and build

```bash
CLANG=$AOSP/prebuilts/clang/host/linux-x86/clang-r596125   # or the clang the device names (TARGET_KERNEL_CLANG_VERSION or _PATH)
export PATH=$CLANG/bin:$PATH
K="O=out ARCH=arm64 LLVM=1 LLVM_IAS=1 CC=clang LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu-"
K="$K CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnueabi-"   # only if the Makefile has no CLANG_TARGET_FLAGS
K="$K DTC_EXT=$AOSP/out/host/linux-x86/bin/dtc"                            # only if scripts/Makefile.lib reads DTC_EXT: m dtc in the AOSP tree first

make $K <base_defconfig> <fragment>.config...                             # TARGET_KERNEL_CONFIG, same order
make $K -j"$(nproc)"                                                       # Image.gz and the dtbs from the defconfig
```

- LineageOS treats the first entry of `TARGET_KERNEL_CONFIG` as the base defconfig and merges the fragments in order. Kbuild does the same when the targets are listed together (`make <defconfig> <fragment>.config`, supported since 4.x), and it resolves dependencies with the real compiler.
- Outputs are in `out/arch/arm64/boot/`: `Image`, `Image.gz`, `Image.gz-dtb` when the tree appends DTBs, and `dts/**/*.dtb` and `*.dtbo`.
- Compare the result with the running kernel's config: `diff <(sort out/.config) <(sort kernel-facts-*/kernel.config)`. If you meant to build the same kernel, the important options should match. Read options from `out/.config`, never from the defconfig: Kconfig `select` turns on options the defconfig doesn't name (MediaTek's `ANDROID_DEFAULT_SETTING` selects `MODVERSIONS`, among others).

## KASAN and other debug builds

```bash
make O=out-kasan ... <same defconfigs>
scripts/config --file out-kasan/.config -e KASAN -e KASAN_OUTLINE -d KASAN_INLINE \
  -d LTO_CLANG -d CFI_CLANG -d SHADOW_CALL_STACK -d RANDOMIZE_BASE \
  -e SLUB_DEBUG -e IKCONFIG -e IKCONFIG_PROC --set-val FRAME_WARN 0 --set-str LOCALVERSION -kasan
make O=out-kasan ... olddefconfig && grep -E '^CONFIG_(KASAN|LTO_CLANG|CFI_CLANG)' out-kasan/.config
make O=out-kasan ... -j"$(nproc)"
```

- The options turned off are the ones AOSP's own KASAN build turns off (`build.config.gki_kasan`).
- **Modes:** upstream 4.19 and older have only generic KASAN; `KASAN_SW_TAGS` came in 4.20 and `KASAN_HW_TAGS` (MTE CPUs only) in 5.11. Android trees often backport SW_TAGS: check `lib/Kconfig.kasan`. Where the choice exists, add `-e KASAN_GENERIC`.
- **Inline or outline:** outline instrumentation makes a smaller image; inline runs faster. Start with outline when the boot partition is tight.
- `olddefconfig` drops an option silently when its dependencies are missing. The `grep` must show `CONFIG_KASAN=y` and no LTO or CFI lines set to `y`.
- **On the phone:**
  - Add `kasan_multi_shot` to the cmdline to see every report, not only the first. Put it in the debug kernel's config, so both boot images keep the same `BOARD_KERNEL_CMDLINE`:
    - With `CONFIG_CMDLINE_EXTEND=y`: `--set-str CMDLINE "<current value> kasan_multi_shot"`.
    - With `CONFIG_CMDLINE_FROM_BOOTLOADER` (the arm64 default, and merlin's), `CONFIG_CMDLINE` is used only when the bootloader passes nothing, and it always passes something. Switch the debug kernel to extend, with only the new option: `-d CMDLINE_FROM_BOOTLOADER -e CMDLINE_EXTEND --set-str CMDLINE kasan_multi_shot`. Don't keep the old `CONFIG_CMDLINE` value: it may hold `root=` or `console=` options that the bootloader's cmdline would then get on top.
  - Generic KASAN sets aside an eighth of memory for shadow and slows everything. A watchdog can bite during boot (a bark in pstore). Turn it off for the debug kernel only, through the watchdog driver's module parameter (for example `watchdog_v2.enable=0` on Qualcomm msm-4.x) or its device-tree timeout. MediaTek's `drivers/watchdog/mtk_wdt.c` (merlin) has no off switch: its `timeout` parameter is capped at the hardware's 31 seconds, which is already the default.
  - Decode reports with `scripts/decode_stacktrace.sh out-kasan/vmlinux <kernel source> < kasan.log` (needs `CONFIG_DEBUG_INFO`; with KASLR off the addresses are stable). It calls `${CROSS_COMPILE}addr2line`: in a build without GCC tools, prefix it with `CROSS_COMPILE=llvm-` to use `llvm-addr2line` from the same clang.
  - **A debug kernel never needs flashing:** `fastboot boot` the KASAN `boot.img` each session, and a reboot returns to the flashed kernel. Build it with `m bootimage`, because a full `m` would also put it into `recovery.img`.
  - **The phone's modules don't load into it.** They were built for the normal kernel: without `CONFIG_MODVERSIONS` the `-kasan` version fails the vermagic check (`version magic ... should be ...`); with it, turning off `CFI_CLANG` removes `cfi_check` from `struct module`, so `module_layout` fails (`disagrees about version of symbol`). Don't force them in: the layout really differs. So `fastboot boot` works only for what is built in (`=y`). List what the phone loads (`adb shell lsmod`, `ls /vendor/lib/modules`); if the driver under test or one needed to boot is a module, build it as built-in for the debug kernel, or ship the modules from the KASAN build in a debug build of the vendor images.
- **`SLUB_DEBUG` alone** (with `slub_debug=FZPU` on the cmdline) catches many heap corruptions at much lower cost. Try it before KASAN when an oops points at the allocator.

## DTB and DTBO

- **Where the DTB goes:** with boot header 2, the DTB sits in `boot.img`. List the DTBs in `BOARD_PREBUILT_DTBIMAGE_DIR`: the build concatenates every `*.dtb` there, sorted by name. With header 0 or 1, the DTB is appended to the kernel (`Image.gz-dtb`).
- **The bootloader picks entries by board ID.** Ship the same set of DTBs the stock image had, not every DTB the defconfig built.
- **DTBO:** build it the way the ROM did:
  - the tree's own `dtbo.img` make target, if it has one, or
  - `mkdtboimg.py create dtbo.img --page_size=<BOARD_KERNEL_PAGESIZE> <the .dtbo files>`, with the tool from `system/libufdt/utils/src/mkdtboimg.py`
  - LineageOS's options for this: `BOARD_DTBO_CFG` and `TARGET_MERGE_DTBOS_WILDCARD`
- **Compare with stock:** `mkdtboimg.py dump dtbo.img` against a dump of the stock `dtbo` image. The bootloader chooses entries by index (`androidboot.dtbo_idx` in `kernel-facts.sh`), so the entry count and order must match.

## Modules

- **Many legacy kernels build no modules** (`CONFIG_MODULES` off, or everything built in). `kernel-facts.sh` shows the count loaded and any `.ko` files on the phone.
- **If the tree builds modules:** run `make $K INSTALL_MOD_PATH=$PWD/out/mod INSTALL_MOD_STRIP=1 modules_install`, then copy the `.ko` files into the prebuilt directory's `modules/`.
- **Remove old modules.** Delete the `.ko` files that came from blobs or from another kernel. Without `CONFIG_MODVERSIONS`, a module whose `vermagic` differs from the kernel is refused (`version magic`). With it, the loader skips the release string and compares symbol CRCs instead (`disagrees about version of symbol`), so a module from another build of the same tree can load or fail depending on what changed.
- **Out-of-tree modules** (for example Qualcomm WLAN `qcacld-3.0` or audio in `techpack`) are built by the ROM's kernel makefile (`TARGET_KERNEL_EXT_MODULES` in LineageOS). Build them against the same `out/`: `make $K M=<module dir> modules`.
