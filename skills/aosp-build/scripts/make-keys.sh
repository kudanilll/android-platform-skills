#!/usr/bin/env bash
# Create release keys for every key that a target-files zip uses.
# Never overwrites a key: run it again after an Android upgrade to add the new APEX keys.
#
# Usage: bash make-keys.sh <keydir> <target_files.zip> '<subject>'
#   keydir:  must exist (mkdir -m 700 <keydir> for a new set); it may already hold keys, such as from make_key
#   subject: such as '/C=ID/O=MyROM/CN=MyROM release'
#
# Writes, in <keydir>:
#   <name>.pk8 + <name>.x509.pem   APK and APEX container keys (sign_target_files_apks reads these)
#   <name>.pem                     the same private key in PEM form; APEX payload and AVB keys use it
#   avb.pem                        AVB key for vbmeta and chained partitions
# The keys have no password. Keep <keydir> off the build tree and out of git.
set -euo pipefail

[ $# -eq 3 ] || { sed -n '2,13p' "$0"; exit 2; }
dir=$1 tf=$2 subj=$3
[ -f "$tf" ] || { echo "no such file: $tf" >&2; exit 1; }
umask 077
# a mistyped path would quietly get a whole new set of keys
[ -d "$dir" ] || { echo "no such directory: $dir (for a new key set: mkdir -m 700 $dir)" >&2; exit 1; }

meta() { unzip -p "$tf" "META/$1"; }

new() { # <name> <bits>
  [ -e "$dir/$1.pk8" ] && return 0 # .pk8 is written last, so a failed run is redone
  local log
  log=$(openssl genrsa -out "$dir/$1.pem" "$2" 2>&1) || { echo "$log" >&2; echo "openssl genrsa failed for $1" >&2; exit 1; }
  openssl req -new -x509 -sha256 -days 10000 -key "$dir/$1.pem" -out "$dir/$1.x509.pem" -subj "$subj"
  openssl pkcs8 -topk8 -nocrypt -inform PEM -outform DER -in "$dir/$1.pem" -out "$dir/$1.pk8"
  echo "new: $1"
}

# Keys that -d maps, the OTA key (releasekey), and any other key from the same directory.
devdir=$(dirname "$(meta misc_info.txt | sed -n 's/^default_system_dev_certificate=//p')")
[ "$devdir" = . ] && devdir=build/make/target/product/security
others=$(meta apkcerts.txt | grep -oE "certificate=\"$devdir/[^\"/]+\.x509\.pem\"" |
  sed -E 's|.*/([^/]+)\.x509\.pem"|\1|' | grep -vxE 'testkey|devkey' | sort -u || true)
for k in releasekey platform shared media networkstack sdk_sandbox $others; do
  new "$k" 2048
done

# One RSA 4096 key per APEX, for both the container and the payload.
# AOSP signs APEX payloads with SHA256_RSA4096, and re-signing keeps the algorithm.
for apex in $(meta apexkeys.txt | grep -v 'private_key="PRESIGNED"' |
  sed -nE 's/^name="([^"]+)\.apex".*/\1/p' | sort -u); do
  new "$apex" 4096
done

new avb 4096
echo "$(ls "$dir" | grep -c '\.pk8$') keys in $dir. Back them up encrypted, offline, now."
