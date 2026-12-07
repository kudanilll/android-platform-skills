# From first build to a working phone

Read before the first flash, and again whenever a boot fails. "It built" and "it booted once" are both far from done.

## Contents

- Before the first flash
- One change per flash
- Milestones, in order
- Where to look first when it fails
- Stop and ask the user
- Values never to copy from another phone
- Done means

## Before the first flash

- **A way back to stock, tested.** The stock fastboot package for the phone's exact firmware (Xiaomi: the fastboot ROM with its `flash_all` script), and the user knows how to run it. Without it, stop.
- **A log path.** Build `userdebug`, so `adb root` and full logcat work. Check that the kernel config has pstore and ramoops (`device-info.sh` saved `kernel-config.gz`: `CONFIG_PSTORE_RAM=y`). After a crash and reboot, the last kernel log is in `/sys/fs/pstore/`.
- **Test before flashing when you can.** `fastboot boot boot.img` boots an image once without writing it, if the bootloader allows it. Many MediaTek bootloaders don't.
- **Write down the stock values** this phone needs (see "Values never to copy") from the device-info output and the stock images, before the trees overwrite your memory of them.

## One change per flash

```text
observe -> find the layer that fails -> one hypothesis -> smallest change
  -> build -> flash only the images that changed -> check -> keep, revert, or rethink
```

- Change one thing per attempt, so the result says what caused it.
- Write each attempt down: what you changed, which images you flashed, what you expected, what happened.
- Workarounds that get a build or boot through are temporary: `BUILD_BROKEN_*` flags, permissive SELinux, disabled verity or verification in vbmeta, skipped VINTF checks. Label them and list them; none of them is a fix.
- If the same attempt gives the same result twice, stop flashing and rethink the hypothesis or how you are observing.

## Milestones, in order

Reach each one before the next. Get a log path early, and get the display before touch: seeing the screen makes every later step easier to check.

| #   | Milestone                     | Proof                                                                                                                                        |
| --- | ----------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| 1   | Build                         | `m nothing` passes, the lunch product exists, all images build and fit their partitions (`BOARD_*_PARTITION_SIZE`, the super partition size) |
| 2   | Bootloader accepts the images | No fastboot error, no instant reboot to the bootloader; boot image header version and vbmeta match what the bootloader expects               |
| 3   | Kernel runs                   | A kernel log in `/sys/fs/pstore/`, the USB device appearing on the PC, or a boot that now fails later than before                            |
| 4   | Init and adb                  | `adb devices` lists the phone; `adb shell dmesg` shows init's second stage; `adb shell getprop \| grep init.svc` lists services              |
| 5   | `/data` mounts and decrypts   | `getprop ro.crypto.state` is `encrypted`, and data survives a reboot                                                                         |
| 6   | Android starts                | `getprop sys.boot_completed` is `1`, and `pidof system_server` keeps the same PID for several minutes                                        |
| 7   | Display                       | A person sees the UI on the panel. A working `screencap` does not prove the panel works                                                      |
| 8   | Touch                         | Taps land where they should, in every rotation                                                                                               |
| 9   | Battery, charging, thermal    | Credible values in `dumpsys battery` and the thermal zones before any long test                                                              |
| 10  | Hardware                      | Wi-Fi, then audio, Bluetooth, camera, sensors, GPS, cellular. Each one: on, used, off, and after a reboot                                    |
| 11  | Power cycle                   | Sleep and wake, reboot, power off, charging while off, and ten boots in a row                                                                |
| 12  | Release                       | SELinux enforcing with no relevant denials, a clean build from a fresh sync, a `user` build, and OTA if it is in scope                       |

## Where to look first when it fails

Collect first: `adb logcat -b all -d`, `adb shell dmesg`, `adb shell getprop`, and the files in `/sys/fs/pstore/` after a crash reboot.

| Symptom                                         | Look first at                                                                             | Usually not        |
| ----------------------------------------------- | ----------------------------------------------------------------------------------------- | ------------------ |
| Bootloader rejects the image or reboots at once | Boot image header version, page size, DTB and DTBO, vbmeta, image size                    | SELinux            |
| Logo, then back to the bootloader or recovery   | pstore log, kernel cmdline, first-stage fstab and the partitions it mounts                | The framework      |
| Boots but no adb                                | USB configuration in init, `adbd` starting, a `user` build                                | The adbd binary    |
| Boot animation never ends                       | logcat: a crashing `system_server` or HAL service, `/data` mount or decryption            | Graphics           |
| adb works, screen black                         | Display HAL, panel driver, backlight, the display's VINTF entry                           | SurfaceFlinger     |
| `/data` fails to mount                          | fstab flags, metadata encryption, the KeyMint and Gatekeeper HALs                         | File permissions   |
| A HAL does not start                            | Its init service, its VINTF entry, libraries it needs (`readelf -d`), its SELinux context | One missing blob   |
| Works only with SELinux permissive              | The exact denials (`avc: denied`); write narrow rules for that domain                     | A broad allow rule |

## Stop and ask the user

Never do these on your own:

- Flash anything other than the Android images (`boot`, `vendor_boot`, `init_boot`, `dtbo`, `vbmeta`, `recovery`, `super` or its parts). Bootloader firmware (Qualcomm `xbl`, `abl`, `tz`; MediaTek `preloader`, `lk`, `tee`) and partition tables can brick the phone.
- Use EDL (Qualcomm) or SP Flash Tool and BROM mode (MediaTek).
- Write or erase partitions unique to this phone: `persist`, `modemst1`, `modemst2`, `fsg`, `efs` (Qualcomm), `nvram`, `nvdata`, `protect1`, `protect2` (MediaTek). They hold the IMEI and calibration, and no image restores them.
- Wipe `userdata` or `metadata`.
- Flash anything when the way back to stock is not tested.
- Flash firmware older than the phone's when anti-rollback is unknown. On Xiaomi, compare `fastboot getvar anti` with the firmware's value first.
- Change battery, charger, thermal, regulator or panel settings that could damage the hardware.
- Send logs, dumps or blobs anywhere outside the machine: they hold serial numbers and account data.

## Values never to copy from another phone

Trees from a similar phone are a starting point. These must come from this phone's stock images or device-info output:

- Codename, fingerprint, `PRODUCT_SHIPPING_API_LEVEL`, security patch level
- Partition names, sizes and groups, A/B layout, fstab flags, encryption options, AVB settings
- Boot image header version, kernel cmdline, page size, DTB and DTBO, kernel config and modules
- Display size, density and panel settings; touchscreen configuration
- Battery, charger and thermal configuration; audio, camera and sensor configuration
- Firmware files for Wi-Fi, Bluetooth, modem, GPU, touchscreen and others

## Done means

All of these, checked on the phone:

- A fresh sync plus the device repositories builds clean.
- Every milestone in the table, with SELinux enforcing.
- Every temporary workaround removed, or written down as a known limitation.
- The way back to stock still works.
- What works, what doesn't, and the firmware the blobs need are written down for the next person.
