#!/usr/bin/env bash
# Read what decides how to build a phone's kernel: GKI or not, the GKI branch, the compiler the running
# kernel was built with, its build options, and where its modules live and whether they match it.
# Read-only. Saves the kernel config next to the summary. Run it on the stock firmware when you can.
# Usage: bash kernel-facts.sh [out-dir]    (set ANDROID_SERIAL when more than one device is connected)
set -u
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' # Git Bash on Windows: keep adb arguments as they are
out=${1:-kernel-facts-$(date +%Y%m%d-%H%M%S)}
mkdir -p "$out"
sh_() { adb exec-out "$@" 2>/dev/null | tr -d '\r'; }
[ -n "$(sh_ echo ok)" ] || { echo "no device on adb (check the cable and USB debugging)" >&2; exit 1; }

release=$(sh_ uname -r)
adb exec-out cat /proc/config.gz > "$out/config.gz" 2>/dev/null
if [ -s "$out/config.gz" ] && gzip -t "$out/config.gz" 2>/dev/null; then
  gzip -dc "$out/config.gz" > "$out/kernel.config"
  cfg() { local v; v=$(grep -E "^($1)=" "$out/kernel.config" | paste -sd ' '); echo "${v:-none set}"; }
else
  rm -f "$out/config.gz"
  cfg() { echo "(no /proc/config.gz)"; }
fi

{
  echo "device:        $(sh_ getprop ro.product.vendor.device)  ($(sh_ getprop ro.soc.manufacturer) $(sh_ getprop ro.soc.model))"
  echo "kernel:        $release"
  # GKI releases look like 5.15.123-android13-4-...: KMI 5.15-android13-4, source branch common-android13-5.15
  if [[ $release =~ ^([0-9]+\.[0-9]+)\.[0-9]+-(android[0-9]+)-([0-9]+) ]]; then
    echo "GKI:           yes. KMI ${BASH_REMATCH[1]}-${BASH_REMATCH[2]}-${BASH_REMATCH[3]}; source branch common-${BASH_REMATCH[2]}-${BASH_REMATCH[1]}"
  else
    echo "GKI:           no (no -android<N>- in the release). Build the OEM's or the ROM's kernel tree as a whole"
  fi
  echo "built with:    $(sh_ cat /proc/version | sed 's/^Linux version [^ ]* //')"
  echo "compiler cfg:  $(cfg 'CONFIG_CC_VERSION_TEXT')"
  echo "modules:       $(cfg 'CONFIG_MODULES|CONFIG_MODVERSIONS|CONFIG_MODULE_SIG|CONFIG_MODULE_SIG_FORCE|CONFIG_MODULE_SIG_PROTECT')"
  echo "LTO and CFI:   $(cfg 'CONFIG_LTO_CLANG|CONFIG_LTO_CLANG_FULL|CONFIG_LTO_CLANG_THIN|CONFIG_CFI_CLANG')"
  echo "debug:         $(cfg 'CONFIG_KASAN|CONFIG_KASAN_GENERIC|CONFIG_KASAN_SW_TAGS|CONFIG_KASAN_HW_TAGS|CONFIG_SLUB_DEBUG|CONFIG_PSTORE_RAM|CONFIG_IKCONFIG_PROC')"
  echo "CPU MTE:       $(sh_ cat /proc/cpuinfo | grep -qw mte && echo yes || echo "no (KASAN HW_TAGS, the GKI default mode, stays off on this CPU)")"
  echo "loaded:        $(sh_ cat /proc/modules | wc -l) modules"
  echo "module dirs (count of .ko, modules.load, vermagic of the first module):"
  for d in /vendor_dlkm/lib/modules /vendor/lib/modules /system_dlkm/lib/modules /odm/lib/modules /lib/modules; do
    n=$(sh_ "ls $d/*.ko 2>/dev/null" | wc -l)
    [ "$n" -gt 0 ] || continue
    first=$(sh_ "ls $d/*.ko 2>/dev/null" | head -1)
    vm=$(sh_ modinfo -F vermagic "$first" | head -1)
    # with CONFIG_MODVERSIONS the loader skips the release in vermagic and checks symbol CRCs instead;
    # without /proc/config.gz, the module's own vermagic says whether it was built with them
    if [ "${vm%% *}" = "$release" ]; then match="matches the kernel"
    elif grep -q '^CONFIG_MODVERSIONS=y' "$out/kernel.config" 2>/dev/null || [[ " $vm " == *" modversions "* ]]; then
      match="release differs; MODVERSIONS on, so symbol CRCs decide: check dmesg"
    else match="DIFFERS from the kernel: will not load"; fi
    echo "  $d: $n, $(sh_ "[ -f $d/modules.load ] && echo modules.load || echo no modules.load"), vermagic ${vm%% *} ($match)"
  done
  echo "dtbo index:    $( (sh_ cat /proc/cmdline; sh_ cat /proc/bootconfig) | grep -oE 'androidboot.dtbo_idx[ =\"]+[0-9,]+' | head -1)"
  echo "board model:   $(sh_ cat /proc/device-tree/model | tr -d '\0')"
} | tee "$out/summary.txt"
echo
echo "Saved to $out/ (kernel.config is the running kernel's configuration)"
