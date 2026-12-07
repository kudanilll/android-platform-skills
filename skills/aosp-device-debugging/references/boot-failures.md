# Boot failures

## Contents

- Boot reason
- No adb: where the log is
- Bootloader rejects the image
- Kernel
- First-stage init: the phone lands in fastboot
- Init services
- The framework and Rescue Party

## Boot reason

| Property               | Set by                                                                                                                                                    | Trust it                                             |
| ---------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------- |
| `ro.boot.bootreason`   | The bootloader, through `androidboot.bootreason` on the kernel command line (bootconfig on phones that launched with Android 12 and kernel 5.10 or later) | Early, but many bootloaders report little (`reboot`) |
| `sys.boot.reason`      | `bootstat`, refined from the bootloader's reason and pstore                                                                                               | Only after `/data` is mounted                        |
| `sys.boot.reason.last` | `bootstat`: the reason for the boot before                                                                                                                | After `/data` is mounted                             |

Canonical values include `kernel_panic`, `watchdog`, `reboot,<why>` and `shutdown,<why>`. `kernel_panic` or `watchdog` points at the kernel; `reboot,<service>` style values point at userspace.

## No adb: where the log is

- **pstore** keeps logs across a reboot when the kernel has `CONFIG_PSTORE_RAM` and the device tree reserves ramoops memory. On the next boot that reaches a root shell (Android, or a recovery with adb), read `/sys/fs/pstore/`:
  - `console-ramoops-0`: the kernel log of the previous boot
  - `dmesg-ramoops-<n>`: the end of the kernel log at an oops or panic (`Oops#<n> Part1` is the newest part; if it holds only register dumps, the reason line was cut off and an earlier part, when there is one, has it). A `.enc.z` suffix means the kernel could not decompress the record; it is a zlib stream: `python3 -c 'import sys,zlib; sys.stdout.buffer.write(zlib.decompress(sys.stdin.buffer.read()))' < dmesg-ramoops-0.enc.z > dmesg-ramoops-0.txt`. `collect-logs.sh` does this when Python is installed.
  - `pmsg-ramoops-0`: Android's log of the previous boot, read with `adb logcat -L -b all -d`. On `user` builds liblog writes only the security log there, so it can be nearly empty or hold an old recovery session. Don't run `logcat -c -L`: it clears pstore.
- **Which boot a pstore record comes from.** `dmesg-ramoops` records stay until a later oops overwrites them or someone deletes them, so they can be many boots old. Check before blaming the last boot:
  - `/proc/sys/kernel/tainted` includes 128 (`D`) only when the kernel oopsed in the current boot.
  - Records whose `---[ end trace <id> ]---` ids count up from one base, with rising `Oops#` numbers, come from one boot.
  - A file time of `1970-01-01` plus a few seconds is the time since boot when the record was written, before the clock was set; it does not date the boot.
  - If nothing names the boot, propose to the user: save copies, then delete the records in `/sys/fs/pstore/` (a write, so ask), so the next record can only come from the boot that follows.
  - `getprop persist.sys.boot.reason.history` and `adb shell dumpsys dropbox` (`SYSTEM_BOOT`, `SYSTEM_LAST_KMSG`, `SYSTEM_TOMBSTONE`) list recent boots and their reasons.
- **Catch the short window.** If the phone reaches adb before it reboots, start capturing before it boots: `adb wait-for-device logcat -b all -v threadtime > boot.log`.
- **Boot without flashing.** `fastboot boot <image>` boots an image once, if the bootloader allows it (many MediaTek bootloaders don't). Booting your image with the stock kernel, or the reverse, splits kernel problems from userspace ones.
- **Recovery.** A `userdebug` AOSP recovery starts adbd: boot into it, then read pstore.
- **Serial console (UART)** shows everything, but needs test points on the board. It's the user's call.

## Bootloader rejects the image

The fastboot error, or a logo that never changes, means the bootloader did not start the kernel. Compare your image with the stock one:

- `unpack_bootimg --boot_img boot.img` (`m unpack_bootimg`): header version, page size, kernel command line, DTB, ramdisk.
- `avbtool info_image --image vbmeta.img` (`m avbtool`): what vbmeta describes and its flags.
- The image size against the partition size in `fastboot getvar all`.
- A locked bootloader refuses unsigned images; check `unlocked` in `getvar all`.

## Kernel

- A panic or watchdog lands in `console-ramoops-0` or `dmesg-ramoops-*` on the next boot, and often in `sys.boot.reason`.
- Read the first oops of the boot: later ones often follow from it. The `Call trace` names the function that faulted and its callers.
- Oopses in the allocator (`__kmalloc`, `kmem_cache_alloc`) from several unrelated callers mean memory was corrupted earlier; the callers are victims, not the cause. Debug options such as `CONFIG_SLUB_DEBUG` or KASAN on a test kernel find the writer.
- Common causes: wrong DTB or DTBO for the board, a storage or USB driver missing from the kernel, a kernel command line the kernel needs and the boot image lacks.
- No pstore at all: the kernel may die before ramoops is set up. Boot the stock kernel with your ramdisk to confirm, then compare configs (`device-info.sh` from `aosp-device-bringup` saves the stock `/proc/config.gz`).

## First-stage init: the phone lands in fastboot

First-stage init mounts the partitions marked `first_stage_mount` in the fstab of the boot or vendor_boot ramdisk, loads the kernel modules listed for it, and loads the SELinux policy. When init hits a fatal error it reboots into the bootloader by default (`androidboot.init_fatal_reboot_target` changes the target), so the phone shows fastboot with no message.

To get the error into a log, add `androidboot.init_fatal_panic=true` to the kernel command line or bootconfig: init then panics the kernel instead of rebooting, and the message lands in pstore. Remove it afterwards. Look for the `init:` lines before the panic: a partition that failed to mount, a missing module, a policy that failed to load.

## Init services

- `getprop | grep init.svc.` shows each service: `running`, `stopped` or `restarting`. A service that keeps restarting shows up in logcat or dmesg as `init: Service '<name>' (pid <n>) exited with status <n>` or `killed by signal <n>`.
- A service marked `critical` in its `.rc` file that exits more than four times in four minutes, or before boot completes, reboots the phone into the bootloader. That is the other reason a phone lands in fastboot by itself.
- `init: ... has incorrect label or no domain transition ... to another SELinux domain defined` means the service's binary has no SELinux domain. This stops it even in permissive mode; label the binary in `file_contexts` and give it a domain.
- `ro.boottime.<service>` and `ro.boottime.init.*` show when each step of the boot happened.

## The framework and Rescue Party

- `system_server` crashes show as `*** FATAL EXCEPTION IN SYSTEM PROCESS` in logcat. A hung `system_server` gets killed by its watchdog: `WATCHDOG KILLING SYSTEM PROCESS`.
- **Rescue Party** steps in when `system_server` restarts more than five times in five minutes, or a persistent system app crashes more than five times in 30 seconds. Each level resets more; the last one reboots into recovery and asks the user to factory reset.
- The factory reset prompt is a symptom. Don't wipe: read the previous boot's log (`adb logcat -L -b all` from recovery or the next boot) and find the crash. Wiping destroys the evidence and the user's data.
