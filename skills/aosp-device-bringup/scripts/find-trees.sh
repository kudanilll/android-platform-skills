#!/usr/bin/env bash
# Find the device, vendor and kernel trees of one phone, and the OEM's own sources.
# Checks the organizations in assets/known-orgs.tsv first, and searches all of GitHub only when
# no tree carries the codename (or with --search). Read-only. Needs the GitHub CLI, logged in.
# Usage: bash find-trees.sh [--search] <oem> <codename> [platform]    e.g. find-trees.sh xiaomi sweet sm6150
set -u
search=; [ "${1:-}" = --search ] && { search=1; shift; }
usage="usage: find-trees.sh [--search] <oem> <codename> [platform]"
oem=$(printf '%s' "${1:?$usage}" | tr 'A-Z' 'a-z')
dev=$(printf '%s' "${2:?$usage}" | tr 'A-Z' 'a-z')
plat=$(printf '%s' "${3:-}" | tr 'A-Z' 'a-z')
case $oem in redmi | poco) oem=xiaomi ;; esac # tree names use the company, not the brand
list="$(dirname "$0")/../assets/known-orgs.tsv"
[ -r "$list" ] || { echo "missing $list" >&2; exit 1; }
command -v gh >/dev/null || { echo "gh (GitHub CLI) not found" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "gh is not logged in: gh auth login" >&2; exit 1; }

names="android_device_${oem}_${dev} device_${oem}_${dev} proprietary_vendor_${oem}_${dev} vendor_${oem}_${dev}
  android_vendor_${oem}_${dev} android_kernel_${oem}_${dev} kernel_${oem}_${dev}"
[ -n "$plat" ] && names="$names android_device_${oem}_${plat}-common device_${oem}_${plat}-common
  proprietary_vendor_${oem}_${plat}-common vendor_${oem}_${plat}-common android_kernel_${oem}_${plat} kernel_${oem}_${plat}"

# ROM organizations (oems "*") always; platform organizations when they list this OEM and the codename or platform
orgs=$(awk -F'\t' -v oem="$oem" -v d="$dev" -v p="$plat" '
  /^#/ || NF < 3 { next }
  $2 == "*" { print $1; next }
  index("," $2 ",", "," oem ",") {
    n = " " $3 " "
    if (index(n, " " d " ") || (p != "" && (index(n, " " p " ") || index(n, " " p "-common ")))) print $1
  }' "$list")

probe() { # probe <owner/repo>: one line if the repository exists; renamed ones redirect, so dedupe after
  local o # newer gh prints the error body to stdout on a 404, so keep the output only on success
  o=$(gh api "repos/$1" --jq '"\(.full_name)  pushed \(.pushed_at[0:10])  default \(.default_branch)\(if .archived then "  ARCHIVED" else "" end)"' 2>/dev/null) && echo "$o"
}
branches() { # branches <line from probe>: the line plus the repository's newest branches
  local b
  b=$(gh api "repos/${1%%  *}/branches?per_page=100" --paginate --jq '.[].name' 2>/dev/null) || b=
  echo "$1  branches: $(echo "$b" | sort -V | tail -5 | paste -sd ' ')"
}
export -f probe branches

echo "== Known organizations (assets/known-orgs.tsv): $(echo $orgs)"
found=$(for o in $orgs; do for r in $names; do echo "$o/$r"; done; done |
  xargs -P 8 -I{} bash -c 'probe "$1"' _ {} | sort -u)
[ -n "$found" ] && echo "$found" | xargs -P 8 -d '\n' -I{} bash -c 'branches "$1"' _ {} | sort -f
case $found in *"_${dev}  pushed"*) ;; *)
  search=1
  echo "No known tree named after '$dev'. LineageOS renames a codename another phone already uses (Redmi Note 9: merlin -> merlinx),"
  echo "so look for a similar name below, and check https://wiki.lineageos.org/devices/ for the model. Searching all of GitHub." ;;
esac

if [ -n "$search" ]; then
  # Small organizations named after the platform or phone that the list does not have yet
  echo
  echo "== Organizations named after ${plat:+$plat or }$dev, not in the list (newest first)"
  for q in $dev $plat ${oem}-$dev ${plat:+${oem}-$plat}; do # GitHub matches name prefixes, so also try xiaomi-sm6150
    gh api "search/users?q=${q}+in:login+type:org&per_page=30" --jq '.items[].login' 2>/dev/null
  done | sort -u | grep -vxF -f <(printf '%s\n' $orgs) | while read -r o; do
    gh api "orgs/$o/repos?sort=pushed&per_page=100" --jq ".[] | select(.archived | not)
      | select(.name | test(\"(device|vendor|kernel)_.*(${dev}|${plat:-$dev})\"; \"i\"))
      | \"$o/\(.name)  pushed \(.pushed_at[0:10])\"" 2>/dev/null
  done | grep -i "_${oem}_" | grep -viE "twrp|recovery|orangefox|shrp|pbrp" | sort -k3,3r | head -30

  echo
  echo "== Other repositories on GitHub (newest first; archived and recovery-only trees left out)"
  for q in "${oem}_${dev}" ${plat:+"${oem}_${plat}"}; do
    gh search repos "$q" --sort updated --limit 40 --json fullName,updatedAt,isArchived \
      --jq '.[] | select(.isArchived | not) | "\(.fullName)  updated \(.updatedAt[0:10])"' 2>/dev/null
  done | grep -E '/[^ ]*(device|vendor|kernel)_' | grep -viE 'twrp|recovery|orangefox|shrp|pbrp' |
    sort -u -k3,3r -k1,1 | head -40
else
  echo
  echo "Found in known organizations. For more choices, rerun with --search."
fi

echo
echo "== From the OEM"
case $oem in
  xiaomi)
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
