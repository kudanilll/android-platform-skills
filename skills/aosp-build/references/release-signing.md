# Release signing

Read before the first build that users will install, and before any change of keys.

## Contents

- Why sign
- The flow
- Keys
- Sign and make the release files
- Check before publishing
- Moving users off test-keys
- AVB and relocking
- Keeping the keys

## Why sign

A normal build is signed with the test keys in `build/make/target/product/security/` and the keys checked in next to APEXes and modules. Their private halves are public on android.googlesource.com, so anyone can sign an app or an OTA that a test-keys build accepts as part of the system. `ro.build.tags=test-keys` shows it.

Release keys must be the user's own and private. Changing them later is painful (see "Moving users off test-keys"), so make them once and keep them.

## The flow

```text
build unsigned target-files -> make keys (once) -> sign_target_files_apks -> signed target-files
  -> ota_from_target_files (full, incremental) + img_from_target_files -> check -> publish
```

Sign after the build, from the target-files zip. Don't point the build at the keys (`PRODUCT_DEFAULT_DEV_CERTIFICATE`): that puts the keys on the build machine and still leaves the APEX and AVB keys as test keys.

On the build machine, with the release's `lunch` target:

```bash
m target-files-package otatools otatools-package
ls $OUT/obj/PACKAGING/target_files_intermediates/*-target_files*.zip   # the unsigned target-files
```

Use a `user` build for releases. `otatools` puts the signing tools in `out/host/linux-x86/bin`; `otatools-package` also zips them into `otatools.zip`. To sign on another machine, which keeps the keys off the build VM:

1. Copy the target-files zip, `otatools.zip` (`find out -name otatools.zip`), and this skill's `scripts/make-keys.sh` and `scripts/sign-release.sh`.
2. `unzip otatools.zip -d otatools` and `export PATH=$PWD/otatools/bin:$PATH`.
3. That machine needs Python 3, Java 21 or newer (host tools are compiled with `-target 21` or lower, also on releases that build with JDK 25: `getJavaVersion` in `build/soong/java/java.go`), `unzip` and `openssl`.
4. Take a new `otatools.zip` with every build, so the tools match it.

## Keys

| Key                                            | Signs                                                                  | -d maps it |
| ---------------------------------------------- | ---------------------------------------------------------------------- | ---------- |
| `releasekey`                                   | Apps on `testkey` or `devkey`, and the OTA packages                    | yes        |
| `platform`, `shared`, `media`                  | Core apps and their shared UIDs                                        | yes        |
| `networkstack`, `sdk_sandbox`                  | Mainline apps                                                          | yes        |
| `bluetooth`, `nfc`, others in the dev-key dir  | Their apps                                                             | **no**     |
| A module's own key (such as an APK in an APEX) | That APK. Map it to `releasekey`                                       | **no**     |
| One per APEX (`com.android.*.apex`), RSA 4096  | The APEX container and its payload. AOSP payloads use `SHA256_RSA4096` | **no**     |
| `avb`, RSA 4096                                | vbmeta and the chained partitions                                      | **no**     |

Any key without a mapping keeps its in-tree key, which is public. `-d` maps `testkey` and `devkey` to `releasekey`, and `platform`, `shared`, `media`, `networkstack` and `sdk_sandbox` to the same names (`BuildKeyMap()` in `sign_target_files_apks.py`; its help text lists fewer).

The list depends on the build, so read it from the target-files zip:

```bash
bash scripts/make-keys.sh <keydir> <unsigned target_files.zip> '/C=ID/O=<rom>/CN=<rom> release'
```

It reads `META/apkcerts.txt`, `META/apexkeys.txt` and `META/misc_info.txt` and makes every key that is missing. It never overwrites one. `<keydir>` must exist (`mkdir -m 700 <keydir>` for a new set): the script refuses a missing one, so a mistyped path can't quietly make a new set. Run it again when `sign-release.sh` stops with `missing in <keydir>`, typically after an Android upgrade adds an APEX, and back the keys up after it prints `new:`. The keys have no password. Keep `<keydir>` out of the source tree and out of git.

Notes:

- `development/tools/make_key` asks for a password and always exits 1, even when it worked (its `EXIT` trap ends in `exit 1`). It makes RSA 2048 (the default, or `rsa`) or EC P-256 (`ec`) keys, never RSA 4096, which APEX payloads need. `make-keys.sh` uses `openssl` instead.
- **Keys made earlier with `make_key` can stay.** Put them in `<keydir>` and run `make-keys.sh`: it adds only the missing keys (one per APEX, `avb`, and any other dev key the build uses). RSA 2048 and EC P-256 both work, for APKs and for the OTA key (recovery's `otautil/verifier.cpp` and `update_engine` verify both). Check a key's type with `openssl x509 -in <key>.x509.pem -noout -text | grep 'Public Key Algorithm'`, and whether it has a password with `openssl pkcs8 -inform DER -nocrypt -in <key>.pk8 -noout` (it fails on one that has).
- Password-protected keys: set `ANDROID_PW_FILE` to a file. The signing tools read the passwords from it and open `$EDITOR` to add missing ones; without either, they prompt. With 70+ APEX keys, most ROMs skip passwords and encrypt the whole key directory instead.

## Sign and make the release files

```bash
bash scripts/sign-release.sh <keydir> <unsigned target_files.zip> <outdir> [<previous signed target_files.zip>]
```

`DRY_RUN=1` prints the commands without running them. Read them before the first real run.

Give every release its own directory, such as `~/release/<version>/`, holding that build's target-files zip, its `otatools.zip` and the outdir. Pass the previous release's `out/signed-target_files.zip` as the last argument, and keep that file: the next incremental is made from it.

The script:

1. Builds the `sign_target_files_apks` flags from the `META/` files: `-o -d <keydir>`, `-k` for every APK key that `-d` skips, `-e` and `--extra_apex_payload_key` for every APEX, and an AVB key for vbmeta and each partition with an `avb_<partition>_key_path`. It stops and lists the missing keys before signing.
2. Lists the `PRESIGNED` APKs. They keep the vendor's signature.
3. Signs, then makes `ota-full.zip`, `ota-incremental.zip` (only with a previous build) and `img.zip` from the **signed** target-files.

Points that are easy to miss:

- `-o` replaces `otacerts.zip` with `releasekey`; recovery and, on A/B devices, `update_engine` both verify OTAs against it. (It no longer replaces a separate payload key: b/116660991 in `sign_target_files_apks.py`.) Without `-o`, the new build still accepts OTAs signed with the public test key.
- Always pass `-k` to `ota_from_target_files`. For an incremental OTA, the default key comes from the **source** build. The script does it.
- An incremental OTA is made from the signed target-files of the previous release. Keep `signed-target_files.zip` of every published build, outside the next run's outdir: the script would overwrite it there, so it refuses. It has no secrets.
- Signing a `userdebug` build can stop with `debug sepolicy shouldn't be included`. Release builds are `user`. If you do sign a `userdebug` build, pass `EXTRA_ARGS=--allow_gsi_debug_sepolicy`.

## Check before publishing

The script fails if the build tags are not `release-keys`, if `otacerts.zip` does not hold `releasekey`, or if `check_target_files_signatures` finds a problem, such as a shared UID whose packages have different certificates. Then check:

- `<outdir>/signatures.txt` lists the certificate of every APK. Each must be the user's key, or a vendor key on a `PRESIGNED` APK. A test key that was not replaced shows as a tree path such as `build/make/target/product/security/testkey` (when run from the tree root), or as `unknown cert …` with `O=Android` in its subject.
- `check_ota_package_signature <OTA key>.x509.pem <outdir>/ota-full.zip` confirms the key of each OTA zip.
- `check_target_files_signatures -c <previous signed target-files> <new signed target-files>` flags apps whose key changed between releases. After the first release-keys build, none may change.
- Install the full OTA on a device: `adb sideload ota-full.zip` from recovery, or an updater app (AOSP ships none). Test each incremental once on the exact build it starts from. Then `adb shell getprop ro.build.tags` prints `release-keys`.

## Moving users off test-keys

What PackageManager does (checked in `ReconcilePackageUtils.java`):

- A **system app** whose signature changed keeps its data. The log says `System package <name> signature changed; retaining data.`
- All packages of one **shared UID** (such as `android.uid.system`) must have the same signature. If a `PRESIGNED` prebuilt joins a shared UID with the old test platform key, it no longer matches:
  - `ro.product.first_api_level` above 29: system_server throws `Signature mismatch on system package` and the device bootloops.
  - 29 or lower: that one package fails to install.
- An app that is **not** a system app fails to update with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`.

What the updater does: a device checks an OTA against the keys of the build it is running (`/system/etc/security/otacerts.zip`). A test-keys build accepts only OTAs signed with the test key. So:

- **The first release-keys build:** sign its OTA with the old key, as an absolute path: `OTA_KEY=<tree>/build/make/target/product/security/testkey`. On another signing machine, `otatools.zip` already holds it (`find otatools -name testkey.pk8`); it is public. Its contents trust only `releasekey` from then on, because of `-o`.
  - Confirm which key the published builds used: `check_ota_package_signature <key>.x509.pem <an old published zip>`. A tree from LineageOS or another ROM may set `PRODUCT_DEFAULT_DEV_CERTIFICATE` to a different key.
  - Publish only the full OTA for this build. An incremental from a test-keys build re-signs nearly every APK, so it is almost as big.
- **Later builds:** the default, `releasekey`.
- **Builds already signed with your own keys** through `PRODUCT_DEFAULT_DEV_CERTIFICATE`: put those keys in `<keydir>` and let `make-keys.sh` add the rest. The OTA key stays `releasekey` (confirm it on an old OTA as above), and apps keep their certificates. What changes is what the variable never covered: APEXes, `avb`, and the keys of modules with a `certificate` of their own. Then remove the variable from the tree and the keys from the build machine. If that machine was shared or snapshotted, treat them as exposed (see "Keeping the keys").
- Users who skip the first release-keys build can't OTA past it. Keep it available, or tell them to flash the full build from recovery.
- A custom recovery may not check signatures at all. Don't rely on that.

Before publishing the first release-keys build, test the dirty upgrade on one device with a screen lock and saved data: it boots, the PIN works, and apps keep their data. If it fails, publish it as a clean install and say so.

## AVB and relocking

Re-signing vbmeta with `avb.pem` removes the AVB test key. It does not make the device verify boot. A bootloader only verifies with a key it trusts:

- **Unlocked:** the bootloader boots any image and shows a warning. Most ROM users are here.
- **Locked with a user key:** only on bootloaders that accept one. On Pixels, flash the public key to `avb_custom_key` while unlocked, then lock (external/avb README):

  ```bash
  avbtool extract_public_key --key avb.pem --output pkmd.bin
  fastboot flash avb_custom_key pkmd.bin
  ```

- Locking and unlocking wipe user data. Once locked, the device boots only images signed with `avb.pem`: no other ROM, kernel or root patch.
- **Never** tell users to run `fastboot flashing lock` on a device whose bootloader cannot take a user key. Locked, it fails verification of images signed with a key it doesn't trust and won't boot them, and some vendors make unlocking again hard or slow.

Promise relocking only for devices whose vendor documents a user key, such as Pixels. For any other device, tell users to keep the bootloader unlocked.

## Keeping the keys

- Generate them on a machine the user controls, not on a shared or cloud build VM.
- Back them up encrypted, in two places, offline. Test the restore once.
- If signing must run on a cloud VM or in CI, keep the keys there only as an encrypted archive (such as `gpg --symmetric`) with its passphrase in the CI secret store. Decrypt into RAM (`/dev/shm`) for the signing only, delete them on exit (`trap`), and check that the VM has no swap (`swapon --show`). Don't snapshot the VM while they are there. Run the job only for your own branches, never for pull requests from forks.
- Never put them in the tree, in git, in CI logs (`set -x`), or under `/mnt/c` in WSL. `otatools.zip` packs every `.pk8`, `.pem` and `.avbpubkey` under `build/make/target/product/security`, `device/`, `vendor/`, `packages/modules` and `external/avb/test/data` (`build/soong/ui/build/finder.go`), so keys kept in the tree end up in that zip and in any CI artifact made from it.
- Lost keys: no further OTAs to existing users; they reinstall. Leaked keys: anyone can sign OTAs and system apps that the users' devices accept. Make new keys and move users as in "Moving users off test-keys".

## Sources

- [Sign builds for release](https://source.android.com/docs/core/ota/sign_builds)
- `build/make/tools/releasetools/`: `sign_target_files_apks.py`, `ota_from_target_files.py`, `check_target_files_signatures.py`, `apex_utils.py`
- `frameworks/base/services/core/java/com/android/server/pm/ReconcilePackageUtils.java`
- [external/avb README](https://android.googlesource.com/platform/external/avb/+/refs/heads/main/README.md): `BOARD_AVB_KEY_PATH`, `avb_custom_key`
- Build guides of ROMs that sign their releases, for ideas: [GrapheneOS](https://grapheneos.org/build), [LineageOS](https://wiki.lineageos.org/signing_builds)
