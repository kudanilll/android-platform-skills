---
name: aosp-sepolicy
description: "Use when writing or fixing SELinux policy for an AOSP device or ROM: avc: denied lines, a service init cannot start ('has incorrect label or no domain transition'), 'Unable to set property' or 'Access denied finding property', sepolicy build errors (neverallow check failed, unknown type, Multiple same specifications, permissive domains not allowed in user builds, property namespace errors), labeling files, sysfs nodes, properties and services (file_contexts, genfs_contexts, property_contexts, service_contexts, hwservice_contexts), BOARD_VENDOR_SEPOLICY_DIRS, or sepolicy left behind when porting LineageOS trees (device/lineage/sepolicy, sepolicy_vndr)."
---

# AOSP SELinux Policy

## Overview

A denial says what was blocked, not what to allow. Most device denials are fixed by a label: the object carries a default type (`sysfs`, `vendor_file`, `device`, `default_prop`) and needs its own. Write an allow rule only for an access that is meant to happen, as narrow as the denial, on a type that belongs to this device.

**Never in a build that ships:** `permissive <domain>;` (user builds fail on it), `SELINUX_IGNORE_NEVERALLOWS := true` (it skips every neverallow check, and the AOSP 17 build accepts it on user builds too: `build/soong/policy.go` and `sepolicy_neverallow.go` check no variant. It fixes nothing else: `unknown type` and duplicate contexts still fail), `BUILD_BROKEN_VENDOR_PROPERTY_NAMESPACE`, or allow rules copied from `audit2allow`. They are for finding the next denial on a userdebug build, then they come out.

**On the phone, ask first** before anything that writes: `setenforce`, `chcon`, `restorecon`, writing to sysfs or proc to test a node, `adb remount`, pushing policy, flashing, rebooting. Reading (`ls -Z`, `ps -AZ`, `getprop -Z`, logcat, dmesg) is fine.

Logs come from the `aosp-device-debugging` skill (`collect-logs.sh`); builds follow `aosp-build`. Without them: `adb logcat -b all -d | grep 'avc: *denied'`.

## Step 1: Group the denials

```bash
bash scripts/denials.sh [-n 30] [logcat-all.txt | dmesg.txt]    # in this skill's folder; read-only. No file: reads the phone over adb
```

It groups denials by source type, target type and class, counts them, and gives each group a draft rule and a hint: `LABEL`, `OWNER/MODE`, `PROPERTY`, `APP` or `ALLOW`. Thousands of denials are usually a few groups. Use logcat with all buffers (logd copies the kernel's audit lines there); use dmesg for a boot that never reached logd. Counts in logcat are a floor, because the kernel rate-limits audit messages.

Find the object before deciding: `adb shell ls -Z <path>`, `adb shell ps -AZ | grep <process>`, `adb shell getprop -Z <property>`. A denial that names only a file (`name=`) gives `dev=` and `ino=`: `adb shell find /sys -xdev -inum <ino>`. Inode numbers of sysfs and proc hold only for the boot that logged them.

**Rule out what isn't the ROM.** Root modules (Magisk or KernelSU, in `/data/adb/modules`), tuning apps and custom kernels change modes, properties and files at runtime, and their denials look like the ROM's. On a rooted phone, check whether the denial goes away with them disabled before writing policy for it.

## Step 2: Choose the fix

| The denial                                                                             | Fix                                                                                                                                                                                                                                                                                                                                                                            |
| -------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Target is a default type: `sysfs`, `proc`, `device`, `vendor_file`, `system_data_file` | Label the object: a type from AOSP if one fits (`sysfs_wakeup`, `gpu_device`, `sysfs_leds`...), else a new device type. AOSP domains often already allow the AOSP type, and the denial ends with the label alone                                                                                                                                                               |
| Target is `unlabeled`                                                                  | Nothing labels it. Label the file system or file; never allow `unlabeled`. A harmless `getattr` on a pseudo file system can be a `dontaudit` once the feature works: `dontaudit mtk_hal_camera unlabeled:filesystem getattr;` (AOSP labels no `dmabuf` file system, so `fstatfs` on a dma-buf shows up like this)                                                              |
| `capability { dac_override }` or `dac_read_search`                                     | File permissions keep the process out. Read the file's mode (`ls -l`, `stat`) and the process's uid (`ps -AZ`, `/proc/<pid>/status`). If something changed the mode after boot (its `stat` change time is after boot; grep the `.rc` files and `/data/adb`), fix that. Otherwise set the owner and mode with `chown`/`chmod` in the `.rc`, or the service's `user` and `group` |
| `property_service { set }`, or a read of `default_prop` / `vendor_default_prop`        | Label the property in `property_contexts`, then `set_prop()` or `get_prop()`. A vendor property goes in vendor policy; a ROM's own property (`persist.myrom.*`) in the ROM's system_ext policy. No allow rule can let anything but init set `default_prop` (a neverallow)                                                                                                      |
| init: `has incorrect label or no domain transition`                                    | The binary needs an exec type in `file_contexts` and a domain with `init_daemon_domain()`. Permissive mode doesn't help                                                                                                                                                                                                                                                        |
| Source is an app domain (`untrusted_app*`, `isolated_app*`)                            | Usually by design. Don't widen app domains; fix the app or the service it should call                                                                                                                                                                                                                                                                                          |
| Anything else                                                                          | If the access is intended: one allow rule with the denied permissions, using macros (`r_dir_file`, `rw_file_perms`, `binder_call`). Check it against the neverallows                                                                                                                                                                                                           |

The patterns for each case, with the exact lines: [references/patterns.md](references/patterns.md).

## Step 3: Put it in the right place

- **Vendor processes and files** (`/vendor`, vendor HALs, sysfs and device nodes): the device's vendor policy, the directory in `BOARD_VENDOR_SEPOLICY_DIRS` (older trees: `BOARD_SEPOLICY_DIRS`). `/odm`: `BOARD_ODM_SEPOLICY_DIRS`. Processes on `system_ext` or `product`: `SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS` and `PRODUCT_PRIVATE_SEPOLICY_DIRS`; their `PUBLIC` variants export types to vendor policy.
- **Vendor policy sees only public platform types** (`system/sepolicy/public`, plus what `system_ext` and `product` export). A platform type that exists only in `system/sepolicy/private` is `unknown type` to vendor policy.
- **One home per entry.** The same path in two directories' `file_contexts` fails the build (`Multiple same specifications`). Board-specific nodes (a sensor at one i2c address) go in the device tree, platform-wide ones in the common tree. `grep -rn` the tree before adding.
- **Vendor property names** start with `vendor.`, `persist.vendor.`, `ro.vendor.` (or `odm.` versions), and their types with `vendor_`. The build checks the names for phones whose `PRODUCT_SHIPPING_API_LEVEL` is 29 or higher, and the type names from 30.
- **The ROM's own properties** (`ro.myrom.*`, `persist.myrom.*`, set by the ROM's build files or its system apps) are platform properties: the ROM's system_ext or product private policy, `system_*_prop` types, never `vendor.` names ([references/patterns.md](references/patterns.md), "A ROM property").

## Step 4: Build and check

```bash
m selinux_policy        # every policy, the neverallow checks and the contexts checks; minutes, not hours
```

| Build error                                     | Meaning                                                                                                                                      |
| ----------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| `neverallow check failed`                       | The rule breaks a platform rule. Change the design (a label, a service, a different domain); don't drop the neverallow                       |
| `unknown type <t>`                              | `<t>` is defined nowhere the build sees: a dropped dependency (LineageOS, `sepolicy_vndr`), or a private platform type used by vendor policy |
| `Multiple same specifications`                  | The same path or name in two contexts files                                                                                                  |
| `permissive domains not allowed in user builds` | A `permissive` line is still in the policy                                                                                                   |
| `check_prop_prefix` / property namespace error  | A vendor property or its type is not in the vendor namespace                                                                                 |
| `duplicate declaration of type/attribute`       | The type is declared twice: two copies of one `.te`, or a type AOSP now defines itself                                                       |

On the phone, the policy loads once at boot from `/vendor/etc/selinux/` (`precompiled_sepolicy`, used only when its hashes match the system, system_ext and product policy) and `/system/etc/selinux/`. Rules, `genfs_contexts` and `property_contexts` changes are in `vendor/etc/selinux/`: push that whole directory on a userdebug build (the hashes must match), or flash the vendor image, then reboot. A new `file_contexts` label for a file in the vendor image is written into the image at build time, so it needs the vendor image flashed (fastbootd, see `aosp-device-debugging`). Ask the user before pushing or flashing. Confirm with `ls -Z`, `ps -AZ`, `getprop -Z`, the service running, and `bash scripts/denials.sh` showing the group gone.

**Testing in permissive.** `adb root` then `adb shell setenforce 0` (userdebug or eng), or `androidboot.selinux=permissive` on the kernel command line, shows every denial of a flow at once. Init honors the kernel command line only on userdebug and eng builds, and `adb root` works only there; a rooted user build can still `setenforce 0` through `su`. `permissive <domain>;` does the same for one domain. Ask before using them, and remove them afterwards.

## Porting LineageOS sepolicy to pure AOSP

- `device/lineage/sepolicy` defines types for LineageOS HALs and features (`hal_lineage_*`, livedisplay, touch). Remove them together with the HALs, the `manifest.xml` entries and the `.rc` lines that use them; they don't exist in AOSP.
- LineageOS Qualcomm trees include Qualcomm's own policy from CodeLinaro: `include device/qcom/sepolicy_vndr/SEPolicy.mk` with `TARGET_SEPOLICY_DIR` naming the platform (`msmsteppe` for SM6150), plus `device/qcom/sepolicy` for the system side. LineageOS's manifest (`snippets/lineage.xml` in `LineageOS/android`) lists the repository, path and branch for each platform. Keep them in the local manifest rather than rewriting their types one by one; without them every Qualcomm vendor type is `unknown type`.
- Then rebuild with `m selinux_policy` and work through the errors top down.

## Common mistakes

| Mistake                                                    | Instead                                                                               |
| ---------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| Pasting `audit2allow` output                               | Group with `denials.sh`, label first, then the narrowest rule                         |
| `allow x sysfs:file ...` or `allow x vendor_file:file ...` | Label the node or file; the rule would open every unlabeled object of that kind       |
| Allowing `dac_override`                                    | Fix the owner and mode in the `.rc`                                                   |
| `SELINUX_IGNORE_NEVERALLOWS` to get a build                | Read the neverallow and change the design                                             |
| Shipping `permissive` domains or a permissive kernel line  | Permissive is for finding denials on userdebug; enforcing in every build users get    |
| Hard-coding a numbered sysfs path (`wakeup111`, `input2`)  | `genfscon` matches by prefix: label the stable parent path, and check it across boots |
| Writing to the phone to test a theory                      | Read first; ask before `setenforce`, `chcon`, sysfs writes, remount or flashing       |

## Sources

- [SELinux concepts](https://source.android.com/docs/security/features/selinux/concepts), [Write SELinux policy](https://source.android.com/docs/security/features/selinux/device-policy), [Customize SELinux](https://source.android.com/docs/security/features/selinux/customize), [Build SELinux policy](https://source.android.com/docs/security/features/selinux/build), [Policy compatibility](https://source.android.com/docs/security/features/selinux/compatibility), [Validate SELinux](https://source.android.com/docs/security/features/selinux/validate)
- In the AOSP tree: `system/sepolicy/README.md`, `public/te_macros`, `private/genfs_contexts`, `build/soong/policy.go` and `selinux_contexts.go` (permissive and property namespace checks), `system/core/init/selinux.cpp` (precompiled policy, `androidboot.selinux` only on debuggable builds)
