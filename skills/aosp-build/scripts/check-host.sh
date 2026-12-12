#!/usr/bin/env bash
# Read-only check of an AOSP build machine and of the test device, if one is on adb.
# It installs and changes nothing. Usage: bash check-host.sh [tree-dir]
# On Windows, run it in WSL: wsl.exe -d <distro> -- bash -s -- '$HOME/aosp' < check-host.sh
# From a workstation: ssh <build-host> 'bash -s -- <tree-dir>' < check-host.sh
set -u
tree=${1:-$PWD}
missing_pkgs=()
ok() { printf 'OK       %s\n' "$*"; }
warn() { printf 'WARN     %s\n' "$*"; }
miss() { printf 'MISSING  %s\n' "$*"; }

echo "== Build host"
if [ "$(uname -s)" != Linux ]; then
  warn "$(uname -s) is not a build host. AOSP builds only on Linux x86_64."
  if command -v wsl.exe >/dev/null; then
    # wsl.exe prints UTF-16
    distros=$(wsl.exe -l -q 2>/dev/null | tr -d '\0\r' | grep -v '^$' | paste -sd ' ')
    if [ -n "$distros" ]; then
      ok "WSL distros: $distros. Build there. Check it: wsl.exe -d <distro> -- bash -s -- '\$HOME/aosp' < check-host.sh"
    else
      miss "WSL: no Linux distro. For the user to run in an admin PowerShell: wsl --install -d Ubuntu-24.04"
    fi
  else
    warn "no WSL here: use a Linux build machine over SSH"
  fi
else
  . /etc/os-release 2>/dev/null && ok "OS: ${PRETTY_NAME:-unknown}"
  [ "$(uname -m)" = x86_64 ] && ok "arch: x86_64" || warn "arch: $(uname -m) (AOSP build hosts are x86_64)"
  wsl=; grep -qi microsoft /proc/version && wsl=1 && ok "running in WSL"

  cpus=$(nproc)
  ram=$(awk '/MemTotal/ {printf "%d", $2/1048576}' /proc/meminfo)
  ok "CPUs: $cpus"
  if [ "$ram" -ge 64 ]; then ok "RAM: ${ram} GB"
  elif [ -n "$wsl" ]; then warn "RAM: ${ram} GB for WSL (64 GB recommended). WSL gets half the PC's RAM by default; raise memory= and swap= under [wsl2] in %UserProfile%\\.wslconfig, then wsl --shutdown"
  else warn "RAM: ${ram} GB (64 GB recommended; build with fewer jobs, m -j<N>)"; fi

  case "$tree" in /mnt/[a-z]/*)
    warn "$tree is on a Windows drive: keep the tree in the WSL filesystem (~/aosp). Windows drives are slow and case-insensitive, which breaks the build" ;;
  esac
  dir=$tree; while [ ! -d "$dir" ]; do dir=$(dirname "$dir"); done
  free=$(df -BG --output=avail "$dir" | tail -1 | tr -dc 0-9)
  if [ -f "$tree/build/envsetup.sh" ]; then
    ok "AOSP tree: $tree ($free GB free)"
    [ "$free" -ge 150 ] || warn "under 150 GB free; a full build may run out of disk"
    rev=$(grep -o '<default[^>]*revision="[^"]*"' "$tree/.repo/manifests/default.xml" 2>/dev/null | sed 's/.*revision="//; s/"$//')
    [ -n "$rev" ] && ok "manifest branch: $rev"
  else
    [ "$free" -ge 400 ] && ok "disk: $free GB free at $dir" || warn "disk: $free GB free at $dir (a tree and its build need about 400 GB)"
  fi
  [ -n "${TARGET_PRODUCT:-}" ] && ok "lunch: $TARGET_PRODUCT-${TARGET_RELEASE:-?}-${TARGET_BUILD_VARIANT:-?}"

  # git-core is a transitional package on newer Ubuntu, so check git itself
  command -v git >/dev/null && ok "git" || { miss git; missing_pkgs+=(git); }
  if command -v dpkg-query >/dev/null; then
    for p in gnupg flex bison build-essential zip curl zlib1g-dev libc6-dev-i386 x11proto-core-dev \
      libx11-dev lib32z1-dev libgl1-mesa-dev libxml2-utils xsltproc unzip fontconfig python3; do
      dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q 'ok installed' || missing_pkgs+=("$p")
    done
    [ ${#missing_pkgs[@]} -eq 0 ] && ok "build packages" || miss "packages: ${missing_pkgs[*]}"
  else
    warn "not Debian or Ubuntu: check the build packages by hand"
  fi
  if command -v repo >/dev/null; then ok "repo"
  # a non-login shell (ssh host cmd, wsl.exe -- bash) may not have the user's bin directories on PATH
  elif [ -x ~/.local/bin/repo ] || [ -x ~/bin/repo ]; then
    r=~/.local/bin/repo; [ -x "$r" ] || r=~/bin/repo
    warn "repo in $r, not on this shell's PATH: add its directory to PATH in ~/.bashrc"
  else miss "repo"; missing_pkgs+=(repo); fi
  [ -n "$(git config --global user.email 2>/dev/null)" ] && ok "git user.email set" || miss "git config --global user.name / user.email"
  gpgp=$(git config --global gpg.program 2>/dev/null)
  case "$gpgp" in *.exe | /mnt/[a-z]/*)
    # repo init verifies the launcher's tag with gpg.program, and a Windows gpg can't read WSL's /tmp
    warn "git gpg.program is $gpgp, a Windows gpg: repo init fails with \"gpg: can't open\". Run it with GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=gpg.program GIT_CONFIG_VALUE_0=/usr/bin/gpg" ;;
  esac
  command -v tmux >/dev/null || command -v screen >/dev/null && ok "tmux or screen" || warn "no tmux or screen: a dropped SSH session kills a running sync or build"

  echo "== Cuttlefish (only for aosp_cf_* targets)"
  [ -e /dev/kvm ] && ok "/dev/kvm" || warn "no /dev/kvm: Cuttlefish cannot run (a cloud VM needs nested virtualization)"
  id -nG | grep -qw kvm && ok "user in kvm group" || warn "user not in kvm group"
  command -v cvd >/dev/null && ok "cvd" || warn "cvd not installed (cuttlefish-base, cuttlefish-user)"
fi

echo "== Test device"
if ! command -v adb >/dev/null; then
  warn "adb not on PATH (lunch puts the tree's adb on PATH)"
else
  n=$(adb devices | awk 'NR>1 && $2=="device"' | wc -l)
  if [ "$n" -eq 0 ] && [ -n "${wsl:-}" ]; then
    warn "no device on adb in WSL: a USB phone must be attached from Windows with usbipd (usbipd list; usbipd attach --wsl --busid <id>)"
  elif [ "$n" -eq 0 ]; then
    warn "no device on adb here (if the phone is plugged into another machine, check it there)"
  elif [ "$n" -gt 1 ]; then
    warn "$n devices on adb: set ANDROID_SERIAL before pushing or flashing"
  else
    prop() { adb shell getprop "$1" | tr -d '\r'; }
    ok "device: $(prop ro.product.device), build $(prop ro.build.flavor), $(prop ro.build.id)"
    [ "$(prop ro.build.type)" = user ] && warn "user build: adb root, remount and sync will not work"
    [ "$(prop ro.boot.flash.locked)" = 1 ] && warn "bootloader locked: flashing is not possible"
  fi
fi

if [ ${#missing_pkgs[@]} -gt 0 ]; then
  echo "== To install (suggest it; run it only if the user asks you to)"
  echo "sudo apt-get update && sudo apt-get install ${missing_pkgs[*]}"
fi
