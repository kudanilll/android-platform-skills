# Flashing while debugging

## Two fastboot modes

| Mode                                   | How to get there                                        | `getvar is-userspace` | Flashes                                                                                                         |
| -------------------------------------- | ------------------------------------------------------- | --------------------- | --------------------------------------------------------------------------------------------------------------- |
| Bootloader fastboot                    | Key combination at power-on, or `adb reboot bootloader` | `no`                  | Physical partitions: `boot`, `vendor_boot`, `init_boot`, `dtbo`, `vbmeta`, `recovery`, and the bootloader's own |
| fastbootd (userspace, inside recovery) | `fastboot reboot fastboot`                              | `yes`                 | Logical partitions inside `super`: `system`, `system_ext`, `product`, `vendor`, `odm`                           |

`fastboot getvar is-logical:<partition>` tells which kind a partition is; `fastboot getvar super-partition-name` names the super partition. `fastboot flashall` and `fastboot update` switch modes by themselves.

## How dangerous each command is

| Level                                | Commands                                                                                                                                                                                                                                    | Rule                                      |
| ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------- |
| Reads only                           | `fastboot devices`, `getvar`, `fastboot boot <image>` (boots once, writes nothing)                                                                                                                                                          | Fine                                      |
| Replaces Android images              | `flash boot`, `vendor_boot`, `init_boot`, `dtbo`, `recovery`, `vbmeta`, logical partitions, `flashall` without `-w`                                                                                                                         | Ask. Keep the stock images to flash back  |
| Wipes the user's data                | `-w`, `erase userdata`, `erase metadata`, `flashall -w`                                                                                                                                                                                     | Ask, and say the data is gone for good    |
| Can brick the phone or lose its IMEI | Bootloader firmware (Qualcomm `xbl`, `abl`, `tz`; MediaTek `preloader`, `lk`, `tee`), partition tables, `persist`, `modemst*`, `fsg`, `efs`, `nvram`, `nvdata`, `protect*`, EDL or BROM tools, `fastboot flashing lock` with a custom image | Don't. Explain the risk; the user decides |

## Temporary debugging switches

- `fastboot --disable-verity --disable-verification flash vbmeta vbmeta.img` lets modified images boot. It is a test, not a fix: write it down and flash a normal vbmeta afterwards.
- `androidboot.selinux=permissive` (honored only on userdebug and eng builds) and `androidboot.init_fatal_panic=true` on the kernel command line are the same: for one test, then removed.

## A/B phones

- `fastboot getvar current-slot` shows the active slot. Flashing goes to the active slot unless you pass `--slot`.
- If the other slot still holds a build that booted, `fastboot --set-active=<a|b>` is the quickest way back. Check what that slot holds before relying on it.

## Before any write

- Know the way back: the stock firmware package for the phone's exact build, tested.
- Know which device you are writing to: `fastboot devices` lists one, or pass `-s <serial>`.
- Flash only the images the change touched, one change at a time.
