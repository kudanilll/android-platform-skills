#!/usr/bin/env bash
# Collect the evidence for a device problem: logs, crash files, boot reason and service state.
# Read-only: it does not reboot, root, remount, flash, setenforce or clear anything.
# With a root shell (adb root on userdebug or eng builds, or a rooted phone) it also gets dmesg, tombstones, ANR traces and pstore.
# Works in fastboot too: then it saves fastboot getvar all, which only reads.
# The output holds serial numbers, account names and app data: keep it on this machine.
# Usage: bash collect-logs.sh [out-dir]   (set ANDROID_SERIAL when more than one device is connected)
set -u
# Git Bash on Windows rewrites arguments like /data/tombstones into Windows paths before adb.exe sees them
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'
out=${1:-device-logs-$(date +%Y%m%d-%H%M%S)}
mkdir -p "$out"

n=$(adb devices 2>/dev/null | awk 'NR>1 && $2=="device"' | wc -l)
if [ "$n" -eq 0 ]; then
  if command -v fastboot >/dev/null && [ -n "$(fastboot devices 2>/dev/null)" ]; then
    fastboot getvar all > "$out/fastboot-getvar.txt" 2>&1
    echo "In fastboot: saved $out/fastboot-getvar.txt. Boot to Android or recovery for logs."
    grep -iE 'unlocked|current-slot|is-userspace|product|secure|anti' "$out/fastboot-getvar.txt" | sed 's/^(bootloader) /  /'
    exit 0
  fi
  echo "no device on adb or fastboot (check the cable, USB debugging, or usbipd in WSL)" >&2; exit 1
fi
if [ "$n" -gt 1 ] && [ -z "${ANDROID_SERIAL:-}" ]; then echo "$n devices on adb: set ANDROID_SERIAL" >&2; exit 1; fi

sh_() { adb exec-out "$@" 2>/dev/null; }
prop() { sh_ getprop "$1" | tr -d '\r'; }
root=; [ "$(sh_ id -u | tr -d '\r')" = 0 ] && root=1
skipped=()
save() { # save <file> <command...>: keep the output only if the command gave some
  local f=$1; shift
  sh_ "$@" > "$out/$f"
  [ -s "$out/$f" ] || { rm -f "$out/$f"; skipped+=("$f"); }
}
pull_dir() { # pull_dir <device-dir> <local-name>: copy a directory's files when the shell can read them
  # through the shell, not adb pull: a root shell (adb root, or su) can read what adb pull cannot
  local f
  mkdir -p "$out/$2"
  for f in $(sh_ "ls $1 2>/dev/null" | tr -d '\r'); do sh_ "cat $1/$f" > "$out/$2/$f"; done
  find "$out/$2" -type f -empty -delete
  rmdir "$out/$2" 2>/dev/null && skipped+=("$2/")
}

save getprop.txt getprop
save logcat-all.txt logcat -b all -d -v threadtime
save logcat-crash.txt logcat -b crash -d -v threadtime
save dmesg.txt dmesg
[ -f "$out/dmesg.txt" ] && sed -i 's/\[[0-9;]*m//g' "$out/dmesg.txt" # some dmesg builds add colors
save ps.txt ps -A -o PID,PPID,USER,STIME,NAME
save services.txt service list
save hidl-services.txt lshal
save selinux.txt getenforce
save logcat-last-boot.txt logcat -L -b all -d -v threadtime # from pstore; -d only reads
pull_dir /data/tombstones tombstones
pull_dir /data/anr anr
pull_dir /sys/fs/pstore pstore
# .enc.z: kernel dumps the kernel could not decompress; they are zlib streams
for f in "$out"/pstore/*.enc.z; do
  [ -f "$f" ] && { python3 -c 1 2>/dev/null && py=python3 || py=python; } &&
    $py -c 'import sys,zlib; sys.stdout.buffer.write(zlib.decompress(sys.stdin.buffer.read()))' < "$f" > "${f%.enc.z}.txt" 2>/dev/null ||
    rm -f "${f%.enc.z}.txt"
done

count() { grep -cE "$1" "$out/logcat-all.txt" 2>/dev/null; } # logcat-all already holds the crash buffer
{
  echo "device:          $(prop ro.product.device), $(prop ro.build.type) build $(prop ro.build.id)"
  echo "boot completed:  $(prop sys.boot_completed)   uptime: $(sh_ cat /proc/uptime | cut -d' ' -f1 | cut -d. -f1) s"
  echo "boot reason:     $(prop sys.boot.reason)  (last: $(prop sys.boot.reason.last), bootloader: $(prop ro.boot.bootreason))"
  echo "SELinux:         $(sh_ getenforce | tr -d '\r')"
  echo "root shell:      $([ -n "$root" ] && echo yes || echo no)"
  taint=$(sh_ cat /proc/sys/kernel/tainted | tr -d '\r')
  echo "kernel taint:    $taint$([ -n "$taint" ] && [ $((taint & 128)) -ne 0 ] && echo '  (D: the kernel oopsed in this boot)')$([ -n "$taint" ] && [ $((taint & 512)) -ne 0 ] && echo '  (W: a kernel WARNING in this boot)')"
  echo "pstore:          $(ls "$out"/pstore 2>/dev/null | grep -v '[.]txt$' | paste -sd ' ')$(ls "$out"/pstore/*.txt >/dev/null 2>&1 && echo '  (.enc.z decompressed to .txt)')"
  echo "native crashes:  $(count 'Fatal signal [0-9]+')    Java crashes: $(count 'FATAL EXCEPTION')    ANRs: $(count 'ANR in ')"
  echo "SELinux denials: $(count 'avc: +denied') in logcat, kernel audit serial $(grep -oE 'audit\([0-9.]+:[0-9]+' "$out/dmesg.txt" 2>/dev/null | tail -1 | cut -d: -f2) (the kernel rate-limits)    link errors: $(count 'CANNOT LINK EXECUTABLE| [WEF] [^:]*: .*dlopen failed')"
  echo "services not running (init.svc.*):"
  sh_ getprop | tr -d '\r' | grep -E '^\[init\.svc\.' | grep -vE '\[(running|stopped)\]$' | sed 's/^/  /'
  echo "crashed processes (count, name):"
  grep -hoE 'AndroidRuntime: Process: [^,]+|DEBUG *: pid: .*>>> [^ ]+|ANR in [^ ]+' "$out/logcat-all.txt" 2>/dev/null |
    sed -E 's/.*(Process: |>>> |ANR in )//' | sort | uniq -c | sort -rn | head -10 | sed 's/^/  /'
  echo "first link errors and service exits:"
  grep -m5 -hE 'CANNOT LINK EXECUTABLE| [WEF] [^:]*: .*dlopen failed|Service .* (crashed|exited)' "$out"/logcat-all.txt 2>/dev/null | cut -c1-200 | sed 's/^/  /'
} | tee "$out/summary.txt"
echo
echo "Saved to $out/"
[ ${#skipped[@]} -eq 0 ] || echo "Empty or not readable, skipped: ${skipped[*]}"
if [ -z "$root" ]; then
  [ "$(prop ro.debuggable)" = 1 ] && how="adb root" || how="a root shell (only if the phone is rooted with Magisk or KernelSU, and the user grants it to adb shell)"
  echo "For dmesg, tombstones, ANR traces and pstore: $how, then run this again."
fi
