---
name: aosp-device-debugging
description: "Use when an AOSP or AOSP-based build misbehaves on a phone: bootloops, a phone that reboots into fastboot or recovery by itself, a stuck boot animation, no adb, kernel panics and oopses (pstore, ramoops), native crashes and tombstones, Java crashes, ANRs, system_server restarts, a HAL or service that keeps restarting ('CANNOT LINK EXECUTABLE', init.svc restarting), SELinux denials (avc: denied), when flashing with fastboot or fastbootd while debugging, or when asked what is wrong with a phone that seems to work."
---

# AOSP Device Debugging

## Overview

Find the first thing that failed, from evidence, before changing anything. A log full of errors usually comes from one early failure; fixing the last error in the log fixes nothing.

**Read-only by default.** Reading logs, properties, `dumpsys`, `service list` and `fastboot getvar` is fine. Each of these changes the phone and needs the user's yes every time:

- flashing anything, `fastboot -w`, erasing partitions, `fastboot flashing lock`
- `setenforce 0`, flashing vbmeta with verity or verification disabled, `adb remount`, `adb disable-verity`
- stopping, killing or restarting services, `setprop`, rebooting into the bootloader, recovery or EDL
- tools that use BROM or EDL (mtkclient, SP Flash Tool, QFIL): they can write bootloader firmware and erase the IMEI

Logs, tombstones and bug reports hold serial numbers, account names and app data. Keep them on the machine; ask before sending them anywhere. With more than one device on adb, set `ANDROID_SERIAL` or use `adb -s <serial>` on every command.

Rebuilding follows the `aosp-build` skill. For a new port, `aosp-device-bringup` has the boot milestones.

## Step 1: Collect the evidence

```bash
bash scripts/collect-logs.sh [out-dir]    # in this skill's folder; read-only
```

It saves logcat (all buffers, the crash buffer and the previous boot's from pstore), dmesg, properties, processes, services, the SELinux mode, tombstones, ANR traces and pstore (decompressed), and prints a summary: boot reason, kernel taint, crash and denial counts, crashed processes, services that are not running. Without a root shell it skips what needs root: on `userdebug` and `eng` builds run `adb root` and run it again; on a user build rooted with Magisk or KernelSU, the adb shell needs root, which the user grants on the phone. In fastboot it saves `fastboot getvar all`, which only reads.

If the phone reboots before you can collect, see "No adb" in [references/boot-failures.md](references/boot-failures.md).

## Step 2: Find the stage where it stops

| What the user sees                                      | Stage                                              | First evidence                                                      | Read                                            |
| ------------------------------------------------------- | -------------------------------------------------- | ------------------------------------------------------------------- | ----------------------------------------------- |
| fastboot refuses the image, or the logo never goes away | Bootloader                                         | The fastboot error, `fastboot getvar all`, the boot image header    | [boot-failures.md](references/boot-failures.md) |
| Logo, then reboot, and no USB device appears            | Kernel                                             | pstore on the next boot that reaches a shell; `ro.boot.bootreason`  | [boot-failures.md](references/boot-failures.md) |
| The phone ends up in fastboot by itself                 | First-stage init, or a critical service crash loop | pstore, `init:` lines in the kernel log                             | [boot-failures.md](references/boot-failures.md) |
| Boot animation forever                                  | Init services or the framework                     | `init.svc.*`, `Service ... exited`, `system_server` crashes         | [boot-failures.md](references/boot-failures.md) |
| Recovery asks to factory reset                          | Rescue Party after repeated crashes                | `logcat -L` from the previous boot, `logcat -b crash`               | [boot-failures.md](references/boot-failures.md) |
| It boots, but an app, HAL or feature fails              | Running system                                     | Tombstones, `FATAL EXCEPTION`, `ANR in`, `avc: denied`, link errors | [crashes.md](references/crashes.md)             |
| It works, and the user asks what is wrong               | Running system: a health check                     | `summary.txt`, then group and rank                                  | [crashes.md](references/crashes.md)             |

## Step 3: One hypothesis, one change

- State a hypothesis the evidence could prove wrong, then change one thing and check the same evidence again.
- After two attempts without new evidence, change the method (another log source, a debug build, `androidboot.init_fatal_panic`), or ask the user for what is missing.
- Report what you saw (file and line), what you infer from it, what you checked, and what is still unknown. A cause found by reading source is a hypothesis until the phone confirms it.

## Flashing while debugging

Read [references/flashing.md](references/flashing.md) before any fastboot write: bootloader fastboot and fastbootd, which partitions each one flashes, the danger of each command, and the temporary vbmeta flags.

## Common mistakes

| Mistake                                                            | Instead                                                                                        |
| ------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------- |
| Fixing the last error in the log                                   | Find the first failure; the later errors follow from it                                        |
| `setenforce 0` or a vbmeta with verification off as the first step | Collect evidence first. With the user's yes, use them to test one hypothesis, then undo them   |
| Reading `/data/tombstones` without root                            | `adb root` on userdebug; on user builds, `logcat -b crash` and `adb bugreport`                 |
| Symbolizing a tombstone with another build's symbols               | `stack` from the tree and lunch that built the image; the tombstone's fingerprint must match   |
| Pasting `audit2allow` output into the policy                       | Fix the label first, then write the narrowest rule ([crashes.md](references/crashes.md))       |
| Looking for an AIDL HAL in `lshal`                                 | `lshal` lists HIDL; AIDL services are in `service list`                                        |
| `logcat -c` while pstore holds the last boot                       | `logcat -L` first; `-c` together with `-L` clears pstore                                       |
| Blaming the last boot for a `dmesg-ramoops` record                 | Records stay for many boots; date them first ([boot-failures.md](references/boot-failures.md)) |
| Uploading logs or a bug report to get help                         | Ask the user; they hold private data                                                           |

## Sources

- [Debug native platform code](https://source.android.com/docs/core/tests/debug), [Diagnose native crashes](https://source.android.com/docs/core/tests/debug/native-crash), [Read bug reports](https://source.android.com/docs/core/tests/debug/read-bug-reports), [Use debuggers](https://source.android.com/docs/core/tests/debug/gdb)
- [Boot reason](https://source.android.com/docs/core/architecture/bootloader/boot-reason), [Rescue Party](https://source.android.com/docs/core/tests/debug/rescue-party), [Fastbootd](https://source.android.com/docs/core/architecture/bootloader/fastbootd), [Validate SELinux](https://source.android.com/docs/security/features/selinux/validate)
- `system/core/init/README.md`, `system/core/init/reboot_utils.cpp`, `system/core/bootstat/bootstat.cpp` and `system/logging/logcat/logcat.cpp` in the AOSP tree
