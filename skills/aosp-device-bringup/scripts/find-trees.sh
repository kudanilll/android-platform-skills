#!/usr/bin/env bash
# Search GitHub for the device, vendor and kernel trees of one phone, and the OEM's own sources.
# Read-only. Needs the GitHub CLI, logged in (gh auth status).
# Usage: bash find-trees.sh <oem> <codename> [platform]    e.g. find-trees.sh xiaomi sweet sm6150
set -u
usage="usage: find-trees.sh <oem> <codename> [platform]"
oem=$(printf '%s' "${1:?$usage}" | tr 'A-Z' 'a-z')
dev=$(printf '%s' "${2:?$usage}" | tr 'A-Z' 'a-z')
plat=$(printf '%s' "${3:-}" | tr 'A-Z' 'a-z')
command -v gh >/dev/null || { echo "gh (GitHub CLI) not found" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "gh is not logged in: gh auth login" >&2; exit 1; }

# ROM organizations that keep device trees and were active when this list was made
orgs="LineageOS TheMuppets crdroidandroid PixelOS-Devices Evolution-X-Devices AOSPA DerpFest-Devices"
names="android_device_${oem}_${dev} device_${oem}_${dev} proprietary_vendor_${oem}_${dev} vendor_${oem}_${dev} android_vendor_${oem}_${dev}"
[ -n "$plat" ] && names="$names android_device_${oem}_${plat}-common device_${oem}_${plat}-common
  proprietary_vendor_${oem}_${plat}-common vendor_${oem}_${plat}-common android_kernel_${oem}_${plat} kernel_${oem}_${plat}"

seen=" "
show() { # show <owner/repo>: one line per repository that exists, with its newest branches
  local info full
  info=$(gh api "repos/$1" --jq '"\(.full_name)  pushed \(.pushed_at[0:10])\(if .archived then "  ARCHIVED" else "" end)"' 2>/dev/null) || return 0
  full=${info%%  *}
  case $seen in *" $full "*) return 0 ;; esac # renamed repositories redirect, so two names can hit one repository
  seen="$seen$full "
  printf '%s\n    branches: %s\n' "$info" \
    "$(gh api "repos/$full/branches?per_page=100" --paginate --jq '.[].name' 2>/dev/null | sort -V | tail -5 | paste -sd ' ')"
}

echo "== ROM organizations"
for o in $orgs; do for r in $names; do show "$o/$r"; done; done

echo
echo "== Other repositories on GitHub (newest first; archived and recovery-only trees left out)"
for q in "${oem}_${dev}" ${plat:+"${oem}_${plat}"}; do
  gh search repos "$q" --sort updated --limit 40 --json fullName,updatedAt,isArchived \
    --jq '.[] | select(.isArchived | not) | "\(.fullName)  updated \(.updatedAt[0:10])"' 2>/dev/null
done | grep -E '/[^ ]*(device|vendor|kernel)_' | grep -viE 'twrp|recovery|orangefox|shrp|pbrp' |
  sort -u -k3,3r -k1,1 | head -40

echo
echo "== From the OEM"
case $oem in
  xiaomi | redmi | poco)
    echo "Kernel source, one branch per codename and Android release (MiCode/Xiaomi_Kernel_OpenSource):"
    gh api "repos/MiCode/Xiaomi_Kernel_OpenSource/branches?per_page=100" --paginate --jq '.[].name' 2>/dev/null |
      grep -iE "^${dev}([-_]|$)" | sed 's/^/    /'
    echo "Newer phones also have MiCode/kernel_devicetree and MiCode/vendor_qcom_opensource_* repositories." ;;
  sony) echo "Sony Open Devices: AOSP device trees and kernels at github.com/sonyxperiadev (start from its local_manifests)." ;;
  oneplus) echo "Kernel source: github.com/OnePlusOSS"; gh search repos "$plat" --owner OnePlusOSS --limit 10 --json fullName --jq '.[].fullName' 2>/dev/null | sed 's/^/    /' ;;
  motorola) echo "Kernel source: github.com/MotorolaMobilityLLC (search the repositories for the platform)." ;;
  nothing) echo "Kernel source: github.com/NothingOSS" ;;
  realme | oppo) echo "Kernel source: github.com/realme-kernel-opensource" ;;
  samsung) echo "Kernel and platform source: https://opensource.samsung.com (search the model number, SM-...; needs a browser)." ;;
  google) echo "Pixel device trees are in AOSP itself: device/google/* on android.googlesource.com." ;;
  *) echo "No known source list for '$oem'. Search the OEM's site for its kernel source release (the GPL requires one)." ;;
esac
echo "OEMs other than Google and Sony publish only the kernel, not device or vendor trees."
