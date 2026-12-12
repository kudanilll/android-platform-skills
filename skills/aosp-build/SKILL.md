---
name: aosp-build
description: 'Use when syncing, configuring or building an AOSP tree or a ROM based on AOSP, or when testing a platform change on a device or in Cuttlefish, including from Windows through WSL. Covers repo init and sync, picking the branch, lunch targets and release configs (aosp_current, trunk_staging, cp4a and the like), m and mm, pushing rebuilt modules with adb sync, reading failed builds ("ninja: build stopped: subcommand failed", out/error.log), and signing release builds with your own keys (test-keys vs release-keys, sign_target_files_apks, APEX and AVB keys, full and incremental OTAs, moving users to new keys).'
---

# AOSP Build

## Overview

Branch names, release configs and lunch targets change with every Android release, and the values an agent remembers are often a release behind. **Look them up in the tree or on android.googlesource.com before you use them.** Each section below says how.

This skill covers the parts that change between releases or that are easy to get wrong. For everything else, such as build host packages, installing `repo`, or Git setup, use what you know and the [AOSP docs](https://source.android.com/docs/setup). Don't leave a step out because this skill does not mention it.

**Installing is the user's call.** By default, when something is missing, give the user the commands and stop. That covers `apt`, `sudo`, `repo`, WSL, Cuttlefish packages and `.wslconfig` changes. Install it yourself only when the user asks you to, such as "install it for me" or "install whatever is missing". Then list what you will run first, and check `sudo -n true`: if it fails, `sudo` would ask for a password you cannot type, so give the user the commands instead.

## Where commands run

AOSP only builds on Linux x86_64 (Ubuntu is the tested distro), with about 64 GB of RAM and 400 GB of disk. Say which machine each command is for.

| You run on | Build in                                                                                                         |
| ---------- | ---------------------------------------------------------------------------------------------------------------- |
| Linux      | This machine, or the build machine the user names                                                                |
| Windows    | **WSL 2 with Ubuntu**, if it is installed (`wsl.exe -l -v`). A remote Linux machine over SSH if the user has one |
| macOS      | A remote Linux machine over SSH                                                                                  |

On Windows, never build in Git Bash, PowerShell or a native Windows toolchain. If there is no WSL distro and no Linux machine, stop and give the user `wsl --install -d Ubuntu-24.04`. It needs an admin PowerShell, so the user runs it even when they asked you to install things.

When you build in WSL:

- Run Linux commands with `wsl.exe -d <distro> -- bash -lc '<command>'`. The distro's own shell expands `$HOME` and `~`.
- Keep the tree in the WSL filesystem, such as `~/aosp`. **Never under `/mnt/c` or `/mnt/e`**: Windows drives are slow and case-insensitive, and the build breaks there. Editors on Windows reach the tree at `\\wsl$\<distro>\home\<user>\aosp`. VS Code's WSL extension works best.
- WSL gets half the PC's RAM by default. For more, the user sets `memory=` and `swap=` under `[wsl2]` in `%UserProfile%\.wslconfig`, then runs `wsl --shutdown`.
- A USB phone is visible to Windows, not to WSL. The user attaches it to WSL with [usbipd-win](https://github.com/dorssel/usbipd-win): `usbipd list`, `usbipd bind --busid <id>` (admin, once), `usbipd attach --wsl --busid <id>`. For flashing, Windows `fastboot` with the images under `\\wsl$\…` is more reliable, because the phone reconnects in bootloader mode and drops out of WSL.

`build/envsetup.sh` at the tree root tells you that you are in the tree.

## Check the machine first

Before the first sync, build or flash on a machine, run the check script in this skill's folder. It only reads, and installs nothing.

```bash
bash scripts/check-host.sh <tree-dir>                                       # on the build machine
ssh <build-host> 'bash -s -- <tree-dir>' < scripts/check-host.sh            # remote Linux machine
wsl.exe -d <distro> -- bash -s -- '$HOME/aosp' < scripts/check-host.sh      # WSL, from Windows
```

On Windows without WSL, `bash scripts/check-host.sh` in Git Bash lists the WSL distros and checks the phone.

It reports:

- the OS, CPUs, RAM and free disk, and whether it runs in WSL
- the build packages from the AOSP docs, `repo`, the Git identity, and `tmux`
- KVM and `cvd`, for Cuttlefish
- the tree's manifest branch and the current lunch target, and a tree on a Windows drive
- the phone on adb: device, build flavor, whether it is a `user` build, and whether the bootloader is locked

Then report to the user, in this order:

1. Each `MISSING` and `WARN` line, and what it blocks.
2. The commands that fix them. The script prints the `apt-get install` line.
3. What you will do once they are fixed.

Then wait for the user to run them, or to ask you to, and run the script again before you go on.

If the phone is plugged into a different machine than the build, check it there too: run the script there (Git Bash works on Windows), or `adb devices`.

## Getting the source

AOSP no longer publishes `main`: its last update was in April 2025. Since 2026 Google pushes source to AOSP twice a year (Q2 and Q4). Use `android-latest-release`, which always points at the newest release:

```bash
repo init --partial-clone --no-use-superproject -b android-latest-release \
  -u https://android.googlesource.com/platform/manifest
repo sync -c -j"$(nproc)"
```

To pin one release, use its tag instead, such as `-b android-17.0.0_r2`.

Find out which release `android-latest-release` is today:

```bash
git ls-remote https://android.googlesource.com/platform/manifest | grep -E 'heads/android-latest-release$|tags/android-[0-9]+\.[0-9.]+_r[0-9]+$' | tail
# in a synced tree, the revision on <default> is the release branch, such as android17-qpr2-release:
grep '<default' .repo/manifests/default.xml
```

Run `repo sync` and full builds inside `tmux` or `screen` on the build machine, so a dropped SSH session does not kill them.

## lunch: product, release config, variant

```bash
source build/envsetup.sh            # once per shell
lunch <product>-<release_config>-<variant>
```

| Part             | Use                                                                                          |
| ---------------- | -------------------------------------------------------------------------------------------- |
| `product`        | A product from an `AndroidProducts.mk`, such as `aosp_cf_x86_64_only_phone` or your device's |
| `release_config` | `aosp_current` for what the release ships. See below                                         |
| `variant`        | `userdebug` for development, `user` for release builds, `eng` rarely                         |

**The release config decides which feature flags are on.** It is not a label.

- `aosp_current` is an alias for the release config that matches the tree, `cp4a` on `android17-qpr2-release`. Build with it, or with its target, to get the code the release ships. AOSP's own build docs use it: `lunch aosp_cf_x86_64_only_phone-aosp_current-userdebug`.
- `trunk_staging` turns on flags that are still in development. `COMMON_LUNCH_CHOICES` and the plain `lunch` menu list it, so it is easy to pick by accident. Use it only to try features that the release has not shipped yet.
- A ROM may define its own release config. Use the one that the ROM's docs or manifest name.

Look up the values instead of guessing:

```bash
lunch                                                  # menu of common targets
grep -A3 'name: "aosp_current"' build/release/release_config_map.textproto   # what aosp_current points to
ls build/release/release_configs/                      # all release configs
get_build_var TARGET_PRODUCT TARGET_RELEASE TARGET_BUILD_VARIANT   # what the current shell builds
```

**Use the same lunch target that built the image on the device.** That includes the release config. A module built with different flags than the rest of the image can crash or act strangely after you push it.

The device only records part of it: `adb shell getprop ro.build.flavor` gives `<product>-<variant>`, but no property holds the release config. Get that from the ROM's build script or docs, or from the shell history on the build machine (`history | grep lunch`). If none of those has it, ask the user. Keep the full lunch command in a build script so the next person does not have to guess.

## Building and testing a change fast

Do not rebuild and reflash the whole image to test a change to a few modules.

| Change                               | Build                                                                                       | Get it onto a userdebug device                                                       |
| ------------------------------------ | ------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------ |
| System server (`services/`)          | `m services`                                                                                | `adb root && adb remount && adb sync && adb reboot`                                  |
| An app (Settings, SystemUI…)         | `m Settings`                                                                                | `adb root && adb remount && adb sync`, then restart the app or reboot                |
| Native binary or library             | `m <module>`                                                                                | `adb sync`, then restart its service (`adb shell stop <svc>; adb shell start <svc>`) |
| Only Android.bp or product makefiles | `m nothing`: runs Soong and Kati, builds nothing, fails in minutes if a build file is wrong |                                                                                      |

- `m <module>` works from anywhere in the tree. `mm` builds the modules in the current directory and `mmm <dir>` the modules in `<dir>`.
- The first `adb remount` on a device disables verity and asks for a reboot. Run `adb remount` again after the reboot.
- `adb sync` copies only files in `$ANDROID_PRODUCT_OUT` that differ from the device, across all partitions. Add a partition name (`adb sync system_ext`) to limit it.
- Find a module's name: `allmod | grep -i <word>`. Find where it lives: `pathmod <module>`. Find what it builds: `outmod <module>`.
- Changes to boot, init, SELinux policy or vendor partitions that are mounted early usually need the image flashed instead.

## Testing in Cuttlefish

Cuttlefish is the virtual device for `aosp_cf_*` products. It needs KVM on the build machine (`ls /dev/kvm`). A cloud VM must have nested virtualization turned on.

Manage devices with `cvd`. The older `launch_cvd` and `stop_cvd` still exist, but `cvd` replaces them.

Install the host packages once, from Google's apt repository. As with any install, give the user these commands unless they asked you to run them:

```bash
sudo curl -fsSL https://us-apt.pkg.dev/doc/repo-signing-key.gpg -o /etc/apt/trusted.gpg.d/artifact-registry.asc
sudo chmod a+r /etc/apt/trusted.gpg.d/artifact-registry.asc
echo "deb https://us-apt.pkg.dev/projects/android-cuttlefish-artifacts android-cuttlefish main" \
  | sudo tee -a /etc/apt/sources.list.d/artifact-registry.list
sudo apt update && sudo apt install cuttlefish-base cuttlefish-user
sudo usermod -aG kvm,cvdnetwork,render $USER   # no reboot or new login needed
```

Build an `aosp_cf_*` target, then run these in the same shell, after `lunch`:

```bash
cvd create      # uses $ANDROID_HOST_OUT and $ANDROID_PRODUCT_OUT from lunch
cvd fleet       # running devices
cvd stop        # stop the device; `cvd rm` also deletes its files
```

Outside a lunched shell, give the paths: `cvd create --host_path=<host tools> --product_path=<images>`. After rebuilding, run `cvd rm`, then `cvd create` again to boot the new images. For a change to a few modules, `adb sync` works on Cuttlefish too.

`adb devices` lists the device (`adb connect localhost:6520` if it does not). The screen is served over WebRTC at `https://localhost:8443` on the build machine. From a workstation, forward the port first: `ssh -L 8443:localhost:8443 <build-host>`.

`cvd` changes faster than AOSP releases. If a flag is rejected, check `cvd help create` and the [android-cuttlefish README](https://github.com/google/android-cuttlefish).

## When a build fails

`ninja: build stopped: subcommand failed` only says that something failed. The cause is above it, and it is saved:

1. `out/error.log` has only the failed commands and their errors. Read the **first** `FAILED:` block. Later failures are usually fallout from it.
2. If `out/error.log` is empty, the failure happened in Soong or Kati, before ninja ran. Read `out/soong.log`.
3. `out/verbose.log.gz` has everything: `zcat out/verbose.log.gz | grep -n -A25 'FAILED:'`.

Then fix it and rebuild only what failed: `m <module>` from the `FAILED:` line, or `m nothing` for build file errors. Ninja resumes where it stopped, so the next full `m` is short.

| Symptom                                                                       | Usual cause and fix                                                                                  |
| ----------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| `error: Android.bp:…: unrecognized property` or `depends on undefined module` | A typo, or a property that this release renamed. Compare with a module of the same type in the tree. |
| API lint or `current.txt` mismatch after changing a public API                | Run `m update-api`, then review the API file diff and commit it                                      |
| `Killed`, or Java or Metalava out of memory                                   | Too many jobs for the RAM. Retry with `m -j<fewer>`, and check `dmesg`                               |
| Errors in files you did not change, after a `repo sync`                       | A half-synced tree. Run `repo sync` again, then `repo status` to find local edits blocking it        |
| `repo init` in WSL: `gpg: can't open '/tmp/.git_vtag_tmp…'`                   | git's `gpg.program` is a Windows `gpg.exe`. `check-host.sh` prints the override for the run          |

`m installclean` removes installed files when the image has stale ones. `m clobber` deletes `out/` and costs a full rebuild. Use it only after reading the error.

## Release builds: signing with your own keys

A normal build is signed with public test keys (`ro.build.tags=test-keys`). Before users install a build, or before any change of keys, read [references/release-signing.md](references/release-signing.md). It covers which keys a build needs, signing, OTAs, checks, moving users off test-keys, and AVB.

```bash
m target-files-package otatools otatools-package   # on the build machine, after lunch
bash scripts/make-keys.sh <keydir> <target_files.zip> '/C=ID/O=<rom>/CN=<rom> release'   # once
bash scripts/sign-release.sh <keydir> <target_files.zip> <outdir> [<previous signed target_files.zip>]
```

- `-d` alone leaves APEX, AVB, `bluetooth`, `nfc` and module keys as public test keys. `sign-release.sh` maps them all from the target-files `META/` files.
- Moving from test-keys keeps system app data, but the first release-keys OTA must be signed with the old key (`OTA_KEY=<absolute path>/testkey`). A `PRESIGNED` prebuilt in a shared UID can bootloop the device.
- Relocking the bootloader works only where it accepts a user key, such as `avb_custom_key` on Pixels.

## Common mistakes

| Mistake                                         | Instead                                                                        |
| ----------------------------------------------- | ------------------------------------------------------------------------------ |
| `repo init -b main` or `-b master`              | `-b android-latest-release`, or a release tag                                  |
| Two-part lunch target, such as `aosp_arm64-eng` | Three parts: `<product>-<release_config>-<variant>`                            |
| Picking `trunk_staging` for a build to ship     | `aosp_current` or the ROM's own release config                                 |
| Branch or tag names from memory                 | `git ls-remote` the manifest, or `grep '<default' .repo/manifests/default.xml` |
| Full build and reflash for a one-module change  | `m <module>` and `adb sync`                                                    |
| Running `envsetup.sh` or `m` outside Linux      | Run them in WSL or on the Linux build machine                                  |
| `launch_cvd` / `stop_cvd`                       | `cvd create` / `cvd stop`                                                      |
| Syncing before checking the machine             | Run `scripts/check-host.sh` first                                              |
| Installing without being asked                  | Suggest the commands; install only when the user asks                          |
| Building in Git Bash or PowerShell on Windows   | Build in WSL 2, with the tree in `~/aosp`                                      |
| A tree under `/mnt/c` or `/mnt/e` in WSL        | A tree in the WSL filesystem                                                   |
| `m clobber` as the first fix                    | Read the first `FAILED:` block in `out/error.log`                              |
| Publishing a `test-keys` build                  | Sign it: `scripts/sign-release.sh`                                             |
| `sign_target_files_apks -d` alone               | Also map APEX, AVB and the keys `-d` skips; `sign-release.sh` does it          |
| A data wipe "needed" to change keys             | System apps keep data. Sign the first OTA with the old key                     |

## Sources

- [Download the Android source](https://source.android.com/docs/setup/download)
- [Build Android](https://source.android.com/docs/setup/build/building)
- [Hardware requirements](https://source.android.com/docs/setup/start/requirements)
- [Sign builds for release](https://source.android.com/docs/core/ota/sign_builds)
- [google/android-cuttlefish](https://github.com/google/android-cuttlefish): host packages and `cvd`
- `build/release/release_config_map.textproto` and `build/make/core/build_id.mk` in the tree
- Build guides of ROMs close to AOSP, for ideas: [GrapheneOS](https://grapheneos.org/build) (Pixel vendor files with `adevtool`, signing releases with your own keys, kernels) and [CalyxOS](https://calyxos.org/docs/development/build/)
