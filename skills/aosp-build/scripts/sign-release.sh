#!/usr/bin/env bash
# Sign an unsigned target-files zip with release keys, then make the release files.
#
# Usage: bash sign-release.sh <keydir> <unsigned target_files.zip> <outdir> [previous signed target_files.zip]
#
# Needs the otatools in PATH: out/host/linux-x86/bin after `m otatools`, or bin/ of an unzipped otatools.zip.
# Env:
#   OTA_KEY=<absolute key path, no extension>  sign the OTA zips with this key instead of <keydir>/releasekey
#                                         (the first release after test-keys: see references/release-signing.md)
#   EXTRA_ARGS='...'                      more sign_target_files_apks flags, such as --allow_gsi_debug_sepolicy
#   DRY_RUN=1                             print the commands, run nothing
#
# Writes to <outdir>: signed-target_files.zip, ota-full.zip, ota-incremental.zip (with a previous build),
# img.zip, signatures.txt.
set -euo pipefail

[ $# -eq 3 ] || [ $# -eq 4 ] || { sed -n '2,15p' "$0"; exit 2; }
keys=$1 tf=$2 out=$3 prev=${4:-}
dry=${DRY_RUN:-0}
for f in "$tf" ${prev:+"$prev"}; do [ -f "$f" ] || { echo "no such file: $f" >&2; exit 1; }; done
if [ -n "$prev" ] && [ "$prev" -ef "$out/signed-target_files.zip" ]; then
  # signing writes that file before the incremental OTA reads the previous build from it
  echo "the previous build is $out/signed-target_files.zip, which this run overwrites: move it or use another outdir" >&2
  exit 1
fi
if [ "$dry" != 1 ]; then
  for t in sign_target_files_apks ota_from_target_files img_from_target_files check_target_files_signatures; do
    command -v "$t" >/dev/null || { echo "$t not in PATH: run 'm otatools' and add out/host/linux-x86/bin" >&2; exit 1; }
  done
fi

run() { if [ "$dry" = 1 ]; then printf '%q ' "$@"; echo; else "$@"; fi; }
meta() { unzip -p "$tf" "META/$1"; }
missing=()
need() { for f; do [ -e "$keys/$f" ] || missing+=("$f"); done; }

# -o: the new build trusts only releasekey for OTAs. -d: maps testkey, devkey, platform, shared,
# media, networkstack and sdk_sandbox in the dev-key directory to the keys in <keydir>.
args=(-o -d "$keys")
need releasekey.pk8 releasekey.x509.pem
devdir=$(dirname "$(meta misc_info.txt | sed -n 's/^default_system_dev_certificate=//p')")
[ "$devdir" = . ] && devdir=build/make/target/product/security

# APK keys. Without a mapping, an APK keeps its in-tree key, and in-tree private keys are public.
for cert in $(meta apkcerts.txt | sed -nE 's/.*certificate="([^"]*)\.x509\.pem".*/\1/p' | sort -u); do
  name=${cert##*/}
  if [ "${cert%/*}" = "$devdir" ]; then
    case $name in
      testkey | devkey) ;;
      platform | shared | media | networkstack | sdk_sandbox) need "$name.pk8" ;;
      *) need "$name.pk8" && args+=(-k "$cert=$keys/$name") ;; # bluetooth, nfc...: -d skips them
    esac
  else
    args+=(-k "$cert=$keys/releasekey") # a module's own key, such as an APK inside an APEX
  fi
done

# APEX keys: container key <apex>.pk8/.x509.pem and payload key <apex>.pem.
for apex in $(meta apexkeys.txt | grep -v 'private_key="PRESIGNED"' |
  sed -nE 's/^name="([^"]+)\.apex".*/\1/p' | sort -u); do
  need "$apex.pk8" "$apex.pem"
  args+=(-e "$apex.apex=$keys/$apex" --extra_apex_payload_key "$apex.apex=$keys/$apex.pem")
done

# AVB: re-sign vbmeta and every chained partition (each has avb_<partition>_key_path).
# --avb_extra_custom_image_key sets the key for any partition name, so one form covers all.
for p in $(meta misc_info.txt | sed -nE 's/^avb_(.+)_key_path=.*/\1/p'); do
  need avb.pem
  args+=(--avb_extra_custom_image_key "$p=$keys/avb.pem" --avb_extra_custom_image_algorithm "$p=SHA256_RSA4096")
done

if [ ${#missing[@]} -gt 0 ]; then
  echo "missing in $keys: $(printf '%s\n' "${missing[@]}" | sort -u | tr '\n' ' ')" >&2
  echo "run make-keys.sh with this target-files zip first" >&2
  exit 1
fi

presigned=$(meta apkcerts.txt | grep 'certificate="PRESIGNED"' | sed -E 's/^name="([^"]+)".*/\1/' | tr '\n' ' ' || true)
[ -z "$presigned" ] || echo "PRESIGNED, keep their signature: $presigned" >&2

run mkdir -p "$out"
signed=$out/signed-target_files.zip
# shellcheck disable=SC2086 # EXTRA_ARGS is a list of flags
run sign_target_files_apks "${args[@]}" ${EXTRA_ARGS:-} "$tf" "$signed"

ota_key=${OTA_KEY:-$keys/releasekey}
run ota_from_target_files -k "$ota_key" "$signed" "$out/ota-full.zip"
# -k matters here: without it, an incremental OTA is signed with the previous build's key.
[ -z "$prev" ] || run ota_from_target_files -k "$ota_key" -i "$prev" "$signed" "$out/ota-incremental.zip"
run img_from_target_files "$signed" "$out/img.zip"
[ "$dry" = 1 ] && exit 0

fail() { echo "FAIL: $*" >&2; exit 1; }
# Exits 1 on problems, such as a shared UID whose packages have different certificates (a bootloop).
check_target_files_signatures "$signed" >"$out/signatures.txt" ||
  fail "check_target_files_signatures found problems: see the end of $out/signatures.txt"
tags=$(unzip -p "$signed" SYSTEM/build.prop | grep -E '^ro(\.system)?\.build\.tags=' || true)
echo "build tags: $(echo "$tags" | tr '\n' ' ')"
[ -n "$tags" ] && ! grep -qv '=release-keys$' <<<"$tags" || fail "build tags are not release-keys"
unzip -p "$signed" SYSTEM/etc/security/otacerts.zip >"$out/otacerts.zip"
unzip -p "$out/otacerts.zip" | grep -qF "$(sed -n 2p "$keys/releasekey.x509.pem")" ||
  fail "otacerts.zip does not hold releasekey: the build would not accept your OTAs"
rm "$out/otacerts.zip"
echo "done: $out. Read $out/signatures.txt: every certificate must be yours or a PRESIGNED vendor one." \
  "A test key shows as build/... (when run from the tree root) or with O=Android in its subject."
