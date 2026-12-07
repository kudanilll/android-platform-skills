---
name: aosp-device-bringup
description: "Use when building AOSP or an AOSP-based ROM for a phone that AOSP does not support (any non-Pixel device), when looking for its device, vendor or kernel trees on GitHub or from the OEM, when the user gives links to device trees, when collecting device information or proprietary blobs from a connected phone or its stock firmware, when booting a new port for the first time (bootloop, stuck boot animation, no adb, black screen), or when porting LineageOS device trees to pure AOSP (lineage_<device>.mk, lineage.dependencies, TARGET_KERNEL_SOURCE, hardware/qcom-caf, extract-files.py, proprietary-files.txt)."
---

# AOSP Device Bring-up

## Overview

AOSP ships trees only for Pixels and virtual devices. Any other phone needs three trees:

| Tree   | Path                      | Holds                                                        |
| ------ | ------------------------- | ------------------------------------------------------------ |
| Device | `device/<oem>/<codename>` | Product and board makefiles, fstab, overlays, init, sepolicy |
| Vendor | `vendor/<oem>/<codename>` | The phone's proprietary blobs and the makefiles for them     |
| Kernel | `kernel/<oem>/<soc>`      | Kernel source, or a prebuilt kernel kept in the device tree  |

Phones often share a common tree per SoC (`device/<oem>/<soc>-common`, `vendor/<oem>/<soc>-common`).

The trees can come from three places. Real bring-ups usually combine them:

| Source                                            | When                                                                                                    |
| ------------------------------------------------- | ------------------------------------------------------------------------------------------------------- |
| **1. Search GitHub**                              | Trees for this phone or its platform already exist. Saves weeks.                                        |
| **2. The connected phone** and its stock firmware | No trees exist, or the blobs must match the phone's firmware. Also checks trees from the other sources. |
| **3. Links from the user**                        | The user already has trees they trust, or their own forks                                               |

**Ask the user which source to use before Step 2,** unless they already said. Offer all three, with source 1 first when they have no preference. Whatever they pick, if the phone is connected, run Step 1 anyway: its facts check the trees in Step 3.

Sync, lunch and build follow the `aosp-build` skill.

**Safety.** Everything in this skill reads from the phone. Unlocking the bootloader, flashing, wiping, and rebooting into the bootloader, recovery or EDL are the user's decision: ask first every time. Unlocking the bootloader wipes the phone. Proprietary blobs may not be redistributable, so ask before pushing a vendor tree to a public repository.

## Step 1: Identify the phone

Run the collector where adb sees the phone. On Windows that is Git Bash or PowerShell with Windows adb, or WSL after `usbipd attach`.

```bash
bash scripts/device-info.sh [out-dir]    # in this skill's folder; read-only, works on user builds
```

It saves `getprop`, kernel version, fstab, VINTF manifests, the vendor file list, init scripts, features and services into `out-dir`, and prints a summary. Files that need root are skipped and listed. Without a phone, get the codename, OEM and platform from the user. The facts that decide the bring-up:

| Fact                                               | Decides                                                                 |
| -------------------------------------------------- | ----------------------------------------------------------------------- |
| Codename (`ro.product.vendor.device`)              | Tree names and the lunch product                                        |
| Platform (`ro.board.platform`)                     | `TARGET_BOARD_PLATFORM`, the common tree, the Qualcomm or MediaTek HALs |
| Vendor fingerprint (`ro.vendor.build.fingerprint`) | The firmware build that the blobs must come from                        |
| Kernel version (`uname -r`)                        | Legacy kernel (4.x, built from the OEM source) or GKI (5.10 and later)  |
| `ro.product.first_api_level`                       | `PRODUCT_SHIPPING_API_LEVEL`                                            |
| Dynamic partitions, A/B, virtual A/B               | `BOARD_SUPER_PARTITION_*`, `AB_OTA_UPDATER`, `AB_OTA_PARTITIONS`        |
| Build type, bootloader lock                        | Whether `adb root` works, and whether the phone can be flashed at all   |

**When the summary warns about a custom ROM** (the fingerprint names an older Android than the phone runs), the ROM spoofs its fingerprints, and often the bootloader state too, to pass Play Integrity. Don't take the firmware version from them. That ROM was built from trees that exist: search for the codename the phone reports (`merlinx` rather than `merlin`, for example) and for the ROM's own GitHub organization, and read the firmware its vendor tree names. The user can also tell you which ROM it is. A codename that differs between system and vendor (the summary warns about this too) means searching under both names.

## Step 2: Get the trees

### Source 1: Search GitHub

```bash
bash scripts/find-trees.sh [--search] <oem> <codename> [platform]    # e.g. xiaomi sweet sm6150; needs gh, logged in
```

It first checks a list of known organizations, `assets/known-orgs.tsv`: thirteen ROM organizations (LineageOS, TheMuppets, crDroid, CalyxOS, Infinity X and more) and over seventy that maintain one platform (such as `mt6768-dev` and `xiaomi-sm6150`). Only when no tree there carries the codename does it search all of GitHub; `--search` forces the search. It also lists the OEM's own sources. For each repository it prints the last push and the newest branches. It only reads. Read [references/github-sources.md](references/github-sources.md) to pick from its output: what each organization and OEM publishes, codenames that differ from the phone's (`merlin` is `merlinx` in LineageOS), how branch names map to Android versions, and the local manifest.

### Source 2: The connected phone and its stock firmware

- Blobs come from the stock firmware of the exact build in `ro.vendor.build.fingerprint`, or a dump at `https://dumps.tadiphone.dev`. `adb pull` on a user build misses files without saying so.
- With no trees for this phone, start from the trees of a phone with the same platform (source 1), not from an empty folder.

Read [references/from-phone.md](references/from-phone.md) for extracting blobs, the kernel, the boot image layout and partition sizes.

### Source 3: Links from the user

1. Check each one: `gh api repos/<owner>/<repo>` for the last push and archived state, `git ls-remote --heads <url>` for the branches. Ask which branch if more than one fits.
2. Find what is missing. Read the device tree's dependency file (`lineage.dependencies`, `crdroid.dependencies` and so on) and its `BoardConfig*.mk` includes. Ask the user for the missing trees, or offer to find them with source 1.
3. Hold the set to the checklist in "Choosing a set".

### Choosing a set

A set of trees is worth using only if all of these hold. Tell the user about every point a set fails.

- It has a branch for your Android version. LineageOS `lineage-24.0` is Android 17; other ROMs name branches differently (see `references/github-sources.md`).
- It is not archived, and it was pushed in the last few months.
- It is complete: device tree, common tree, vendor tree with blobs in it, and kernel, **all from the same ROM and branch**. Mixing trees from different ROMs breaks in ways that are hard to trace.
- The ROM ships builds for this phone (its official device list). That is the best evidence the trees boot.
- A personal fork is worth more only when it is newer and complete. Read its commit log first.

Add the set with a local manifest (example in [references/github-sources.md](references/github-sources.md)), then `repo sync`.

## Step 3: Check that the trees match the phone

- **Firmware version.** The top of `proprietary-files.txt`, or the vendor tree's README, names the firmware the blobs came from (for example `MIUI V14.0.9.0.TKFMIXM`). Compare it with the phone's vendor fingerprint. If they differ, either the user flashes that firmware, or you extract the blobs again from the phone's firmware.
- **Platform and partitions.** `TARGET_BOARD_PLATFORM`, dynamic partitions and A/B in `BoardConfig*.mk` against the device-info summary.
- **Kernel.** `VERSION` and `PATCHLEVEL` at the top of the kernel tree's `Makefile` against `uname -r`.

## Step 4: Port LineageOS-based trees to pure AOSP

Trees from LineageOS, crDroid, Evolution X, DerpFest or PixelOS don't build on pure AOSP as they are. **Read [references/porting-lineage.md](references/porting-lineage.md) before changing them.** In short:

- Write your own product makefile that inherits the AOSP products, instead of `lineage_<codename>.mk`.
- `TARGET_KERNEL_SOURCE` does nothing in AOSP: ship the kernel as a prebuilt.
- `hardware/qcom-caf`, `device/qcom/sepolicy_vndr` and `tools/extract-utils` are not in AOSP: add them to the local manifest.
- Iterate with `m nothing`. Fix VINTF errors; don't turn the check off.

## Step 5: Boot it, one milestone at a time

**Read [references/boot-milestones.md](references/boot-milestones.md) before the first flash.** It has the twelve milestones from a passing build to a phone ready for release, each with the proof that it is reached, where to look first when a boot fails, and the actions that need the user.

- Before the first flash: a tested way back to stock, a `userdebug` build, and a kernel log path (pstore).
- One change per flash, written down. Build and boot workarounds (permissive SELinux, disabled verification, `BUILD_BROKEN_*`) are temporary, never the fix.
- A build that passes, or one boot, is not done. Report the last milestone proven, and what proves it.

## Common mistakes

| Mistake                                                                 | Instead                                                                       |
| ----------------------------------------------------------------------- | ----------------------------------------------------------------------------- |
| Guessing the LineageOS branch for an Android version                    | Compare `BUILD_ID` prefixes (`CP…` = Android 17 = `lineage-24.0`)             |
| Keeping `TARGET_KERNEL_SOURCE` on pure AOSP                             | Prebuilt kernel, or port `kernel.mk`                                          |
| One TheMuppets repository for all devices of an OEM                     | One per device and one per common tree: `proprietary_vendor_<oem>_<codename>` |
| Device tree from one ROM, vendor or kernel tree from another            | One ROM and one branch for the whole set                                      |
| Blobs from a different firmware build than the phone runs               | Match `ro.vendor.build.fingerprint`, or extract again                         |
| Blobs from `adb pull` on a user build                                   | The stock firmware package or a dump                                          |
| Disabling VINTF checks to get past a build error                        | Fix the manifest or the matrix                                                |
| Calling the port done because it built or booted once                   | Report the last milestone proven, from `references/boot-milestones.md`        |
| Several changes in one flash                                            | One change per flash, so the result says what caused it                       |
| Copying partition sizes, cmdline or panel settings from a similar phone | Take them from this phone's stock images and device-info output               |
| Rebooting to the bootloader, unlocking or flashing without asking       | Ask the user every time; unlocking wipes the phone                            |

## Sources

- `assets/known-orgs.tsv`: the organizations `find-trees.sh` checks, collected and checked on 2026-12-07
- [LineageOS devices](https://wiki.lineageos.org/devices/) and [LineageOS on GitHub](https://github.com/LineageOS)
- [TheMuppets](https://github.com/TheMuppets) (blobs for LineageOS trees)
- [extract-utils](https://github.com/LineageOS/android_tools_extract-utils)
- [AndroidDumps](https://dumps.tadiphone.dev) (stock firmware dumps)
- `build/make/target/product/aosp_arm64.mk` and `build/make/core/Makefile` (`INSTALLED_KERNEL_TARGET`) in the AOSP tree
