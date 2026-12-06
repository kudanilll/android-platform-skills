#!/usr/bin/env bash
# Collect what a device bring-up needs from the phone on adb. Read-only: it does not
# reboot, root, unlock or flash. Works on user builds; some files need root and are skipped.
# Usage: bash device-info.sh [out-dir]   (set ANDROID_SERIAL when more than one device is on adb)
set -u
command -v adb >/dev/null || { echo "adb not found on PATH" >&2; exit 1; }
n=$(adb devices | awk 'NR>1 && $2=="device"' | wc -l)
if [ "$n" -eq 0 ]; then echo "no device on adb (check USB debugging, or usbipd in WSL)" >&2; exit 1; fi
if [ "$n" -gt 1 ] && [ -z "${ANDROID_SERIAL:-}" ]; then echo "$n devices on adb: set ANDROID_SERIAL" >&2; exit 1; fi

# adb joins its arguments with spaces and the phone's shell parses the result, so a
# compound command is passed as one quoted string, not through sh -c.
sh_() { adb exec-out "$@" 2>/dev/null; }
prop() { sh_ getprop "$1" | tr -d '\r'; }
codename=$(prop ro.product.vendor.device); [ -n "$codename" ] || codename=$(prop ro.product.device)
out=${1:-device-info-$codename-$(date +%Y%m%d)}
mkdir -p "$out"
skipped=()
save() { # save <file> <command...>: keep the output only if the command gave some
  local f=$1; shift
  sh_ "$@" > "$out/$f"
  [ -s "$out/$f" ] || { rm -f "$out/$f"; skipped+=("$f"); }
}

save getprop.txt getprop
save uname.txt uname -a
save proc-version.txt cat /proc/version
save cmdline.txt cat /proc/cmdline
save cpuinfo.txt cat /proc/cpuinfo
save meminfo.txt cat /proc/meminfo
save kernel-config.gz cat /proc/config.gz
save fstab.txt 'for f in /vendor/etc/fstab.* /odm/etc/fstab.*; do [ -r "$f" ] && echo "## $f" && cat "$f"; done'
save vintf-manifest.xml 'cat /vendor/etc/vintf/manifest.xml; for f in /vendor/etc/vintf/manifest/*.xml /odm/etc/vintf/manifest*.xml; do [ -r "$f" ] && echo "<!-- $f -->" && cat "$f"; done'
save vendor-build.prop cat /vendor/build.prop
save odm-build.prop cat /odm/etc/build.prop
save vendor-files.txt 'find /vendor /odm -type f 2>/dev/null | sort'
save vendor-init-rc.txt 'for f in /vendor/etc/init/hw/*.rc /vendor/etc/init/*.rc; do [ -r "$f" ] && echo "## $f" && cat "$f"; done'
save partitions.txt 'ls -l /dev/block/by-name/ 2>/dev/null || ls -l /dev/block/bootdevice/by-name/'
save features.txt pm list features
save services.txt service list
save hals.txt lshal
save display.txt 'wm size; wm density'

{
  echo "codename:            $codename ($(prop ro.product.vendor.brand) $(prop ro.product.vendor.model))"
  echo "platform / hardware: $(prop ro.board.platform) / $(prop ro.hardware)"
  echo "Android / SDK:       $(prop ro.build.version.release) / $(prop ro.build.version.sdk), $(prop ro.build.type) build"
  echo "first API level:     $(prop ro.product.first_api_level)  (PRODUCT_SHIPPING_API_LEVEL)"
  echo "vendor API level:    $(prop ro.vendor.api_level)"
  echo "fingerprint:         $(prop ro.build.fingerprint)"
  echo "vendor fingerprint:  $(prop ro.vendor.build.fingerprint)  (blobs must come from this build)"
  echo "kernel:              $(sh_ uname -r | tr -d '\r')"
  echo "ABIs:                $(prop ro.product.cpu.abilist)"
  echo "dynamic partitions:  $(prop ro.boot.dynamic_partitions)  virtual A/B: $(prop ro.virtual_ab.enabled)  A/B slot: $(prop ro.boot.slot_suffix)"
  echo "treble / VNDK:       $(prop ro.treble.enabled) / $(prop ro.vndk.version)"
  echo "bootloader locked:   $(prop ro.boot.flash.locked)  verified boot: $(prop ro.boot.verifiedbootstate)"
} | tee "$out/summary.txt"
echo
echo "Saved to $out/"
[ ${#skipped[@]} -eq 0 ] || echo "Not readable without root, skipped: ${skipped[*]}"
