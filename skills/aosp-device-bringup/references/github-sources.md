# Where device trees come from

Read with source 1 (search GitHub) and source 3 (links from the user) of the aosp-device-bringup skill.

## Contents

- Codenames: the tree name can differ from the phone's
- ROM organizations that maintain device trees
- Organizations for one platform or one phone
- What each OEM publishes
- Matching a branch to your Android version
- Adding the trees with a local manifest

## Codenames: the tree name can differ from the phone's

LineageOS codenames are unique across all OEMs, so a phone whose codename another phone already took gets a new one. The Redmi Note 9 is `merlin`, but LineageOS already had `merlin` for a Motorola phone (`android_device_motorola_merlin`), so its trees are `android_device_xiaomi_merlinx`. Other ROMs and maintainers copy the LineageOS name.

- Search under the OEM codename and under similar names. `find-trees.sh` says when no known tree carries the exact name and then searches all of GitHub, which matches names that start with it.
- The LineageOS wiki page for the model gives the name it uses.
- A phone running a ROM built from renamed trees reports the new name on the vendor side (`ro.product.vendor.device`) and may report the OEM name on the system side. `device-info.sh` warns when they differ.
- Name your own tree and lunch product after the tree you start from, so the dependencies keep working.

## ROM organizations that maintain device trees

| Organization                                                                                                      | Notes                                                                                                                                                                                                                                                                               |
| ----------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `LineageOS`                                                                                                       | The widest device list. Each device tree's `lineage.dependencies` names the trees it needs; follow it recursively. Official devices: `https://wiki.lineageos.org/devices/<codename>`                                                                                                |
| `TheMuppets`                                                                                                      | Blobs for LineageOS trees: `proprietary_vendor_<oem>_<codename>` and `proprietary_vendor_<oem>_<soc>-common`, one repository each. Also mirrored at `gitlab.com/the-muppets`                                                                                                        |
| `crdroidandroid`, `Evolution-X-Devices`, `DerpFest-Devices`                                                       | Based on LineageOS: `lineage_<codename>.mk` and a dependency file (`crdroid.dependencies`, `evolution.dependencies`, `lineage.dependencies`). Often keep a device LineageOS dropped                                                                                                 |
| `PixelOS-Devices`                                                                                                 | Also LineageOS-derived, with `custom_<codename>.mk`, `custom.dependencies` and its own branch names (`seventeen`)                                                                                                                                                                   |
| `Infinity-X-Devices`, `RisingOS-Revived-Devices`, `AxionAOSP-Devices`, `AlphaDroid-devices`, `SuperiorOS-Devices` | Active ROM device organizations; each names its branches its own way (`alpha-16.2` in AlphaDroid)                                                                                                                                                                                   |
| `AOSPA`                                                                                                           | Its own `vendor/aospa` and branch names; few devices                                                                                                                                                                                                                                |
| `CalyxOS`                                                                                                         | For Pixel, Motorola, Fairphone and SHIFT phones. Its non-Pixel trees are forks of LineageOS's (`upstream/lineage-*` branches track them); its own work is on `android17`-style branches; build guide at `https://calyxos.org/docs/development/build/`. Also at `gitlab.com/CalyxOS` |

GrapheneOS (`github.com/GrapheneOS`) builds only for Pixels, so it has no trees for other phones. Its build guide, `https://grapheneos.org/build`, is a good model for a pure AOSP ROM: vendor files extracted from factory images (`adevtool`), release signing with your own keys, and kernels built outside the OS.

`scripts/find-trees.sh` checks these organizations for every phone. They are the rows with `*` in `assets/known-orgs.tsv`; drop a row when the organization stops pushing for a year.

## Organizations for one platform or one phone

Many trees live in small organizations named after a platform or a phone, kept by the maintainers of that platform: `mt6768-dev` (Xiaomi MT6768: merlinx, lancelot, earth, fire), `xiaomi-sm6150` (sweet and other SM6150 phones), `sm8150-playground`, `SM4250-Dev`, `mt6833-dev-transsion` and many more. They are often newer than the LineageOS trees, and the trees of an unofficial ROM build often come from them.

`assets/known-orgs.tsv` lists them with the OEM and the codenames and platforms each one covers: every organization named after a platform that had at least two trees pushed between March and December 2026. `find-trees.sh` checks the ones that cover the phone's codename or platform. Organizations missing from the list turn up in its GitHub search, which looks for organizations whose name contains the platform or the codename, alone or after the OEM (`xiaomi-sm6150`). Treat these organizations like personal forks: use one only if the whole set comes from it and it passes the checklist in SKILL.md.

## What each OEM publishes

Only Google and Sony publish device trees. Other OEMs publish only the kernel source, which the GPL requires.

| OEM                             | Source                                                                                                                                                                              |
| ------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Google                          | Pixel device trees in AOSP itself (`device/google/*`)                                                                                                                               |
| Sony                            | AOSP device trees and kernels for Xperia phones: `github.com/sonyxperiadev`, starting from its `local_manifests`                                                                    |
| Xiaomi, Redmi, POCO             | Kernel: `MiCode/Xiaomi_Kernel_OpenSource`, one branch per codename and release (`sweet-r-oss`). Newer phones: also `MiCode/kernel_devicetree` and `MiCode/vendor_qcom_opensource_*` |
| OnePlus                         | Kernel: `github.com/OnePlusOSS`                                                                                                                                                     |
| Motorola                        | Kernel: `github.com/MotorolaMobilityLLC`                                                                                                                                            |
| Nothing                         | Kernel: `github.com/NothingOSS`                                                                                                                                                     |
| Realme, OPPO                    | Kernel: `github.com/realme-kernel-opensource`                                                                                                                                       |
| Samsung                         | Kernel and platform source per model at `https://opensource.samsung.com` (browser only)                                                                                             |
| Qualcomm (any Snapdragon phone) | HALs, `device/qcom/*` and kernels at `https://git.codelinaro.org/clo/la`                                                                                                            |

## Matching a branch to your Android version

List the branches with `git ls-remote --heads <url>`.

- **LineageOS and the ROMs based on it:** compare the branch's `build/make/core/build_id.mk` with your tree's. The first letters of `BUILD_ID` match per Android version: `CP…` is Android 17, so `lineage-24.0` (`CP2A…`) matches AOSP `android17-qpr2-release` (`CP4A…`).
- **Other ROMs** name branches their own way (`17.0` in crDroid, `seventeen` in PixelOS, `bka` in Evolution X, `android17` in CalyxOS). Read the Android version from that ROM's manifest repository.
- If no branch matches your version, take the newest one and expect porting work.

## Adding the trees with a local manifest

Add every tree with a local manifest, then `repo sync`:

```xml
<!-- .repo/local_manifests/sweet.xml -->
<manifest>
  <remote name="lineage" fetch="https://github.com/LineageOS" />
  <remote name="muppets" fetch="https://github.com/TheMuppets" />
  <project path="device/xiaomi/sweet" name="android_device_xiaomi_sweet" remote="lineage" revision="lineage-24.0" />
  <project path="device/xiaomi/sm6150-common" name="android_device_xiaomi_sm6150-common" remote="lineage" revision="lineage-24.0" />
  <project path="kernel/xiaomi/sm6150" name="android_kernel_xiaomi_sm6150" remote="lineage" revision="lineage-24.0" />
  <project path="hardware/xiaomi" name="android_hardware_xiaomi" remote="lineage" revision="lineage-24.0" />
  <project path="vendor/xiaomi/sweet" name="proprietary_vendor_xiaomi_sweet" remote="muppets" revision="lineage-24.0" />
  <project path="vendor/xiaomi/sm6150-common" name="proprietary_vendor_xiaomi_sm6150-common" remote="muppets" revision="lineage-24.0" />
</manifest>
```

Add the remotes the set needs (`https://github.com/crdroidandroid` and so on). Every `<project>` of one set uses the same ROM's branch.
