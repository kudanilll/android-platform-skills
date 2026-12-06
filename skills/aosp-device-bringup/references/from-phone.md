# Collecting a bring-up from the phone and its firmware

Read with source 2 of the aosp-device-bringup skill, after `scripts/device-info.sh` has run.

Device facts come from `scripts/device-info.sh` (Step 1). Blobs need more than `adb pull`:

- **The stock firmware package is the best blob source.** Use the exact build in `ro.vendor.build.fingerprint`: the OEM's fastboot package or full OTA zip. A dump may already exist at `https://dumps.tadiphone.dev` (search by codename).
- **`adb pull /vendor` on a user build misses files** that SELinux or permissions hide, and the gaps are silent. Use it only to compare.
- **LineageOS `extract-utils`** extracts the files listed in `proprietary-files.txt` from a zip, `payload.bin`, super image or dump directory: `./extract-files.py <firmware.zip or dump-dir>` in the device tree. Its adb mode runs `adb root`, so it only works on a userdebug or eng build. Pure AOSP has no `extract-utils`. Add `LineageOS/android_tools_extract-utils` at `tools/extract-utils` and `LineageOS/android_prebuilts_extract-tools` at `prebuilts/extract-tools` to the local manifest.
- **No trees for this phone:** don't start from an empty folder. Run source 1 for a phone with the same platform and kernel line, copy its trees, then change what `device-info.sh` shows is different. Build `proprietary-files.txt` from `vendor-files.txt` and that phone's list.
- **Kernel:** the OEM's source release (source 1 lists it), with the defconfig named in the stock kernel's `/proc/config.gz` if it was readable.
- **Boot image layout** (header version, kernel cmdline, page size, offsets, DTB and DTBO): unpack the stock `boot.img` and `vendor_boot.img` with `unpack_bootimg --boot_img boot.img` (`m unpack_bootimg` builds it).
- **Partition sizes** come from `fastboot getvar all`. That needs a reboot into the bootloader, so ask the user first.
