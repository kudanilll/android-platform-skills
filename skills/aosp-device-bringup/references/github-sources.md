# Where device trees come from

Read with source 1 (search GitHub) and source 3 (links from the user) of the aosp-device-bringup skill.

## Contents

- ROM organizations that maintain device trees
- What each OEM publishes
- Matching a branch to your Android version
- Adding the trees with a local manifest

## ROM organizations that maintain device trees

| Organization                                                | Notes                                                                                                                                                                                |
| ----------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `LineageOS`                                                 | The widest device list. Each device tree's `lineage.dependencies` names the trees it needs; follow it recursively. Official devices: `https://wiki.lineageos.org/devices/<codename>` |
| `TheMuppets`                                                | Blobs for LineageOS trees: `proprietary_vendor_<oem>_<codename>` and `proprietary_vendor_<oem>_<soc>-common`, one repository each. Also mirrored at `gitlab.com/the-muppets`         |
| `crdroidandroid`, `Evolution-X-Devices`, `DerpFest-Devices` | Based on LineageOS: `lineage_<codename>.mk` and a dependency file (`crdroid.dependencies`, `evolution.dependencies`, `lineage.dependencies`). Often keep a device LineageOS dropped  |
| `PixelOS-Devices`                                           | Also LineageOS-derived, with `custom_<codename>.mk`, `custom.dependencies` and its own branch names (`seventeen`)                                                                    |
| `AOSPA`                                                     | Its own `vendor/aospa` and branch names; few devices                                                                                                                                 |

`scripts/find-trees.sh` checks these organizations. If one of them stops pushing for a year, drop it from the script's `orgs` list.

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
- **Other ROMs** name branches their own way (`17.0` in crDroid, `seventeen` in PixelOS, `bka` in Evolution X). Read the Android version from that ROM's manifest repository.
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
