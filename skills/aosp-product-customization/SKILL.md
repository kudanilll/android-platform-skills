---
name: aosp-product-customization
description: "Use when reading or writing AOSP build files (Android.bp, Android.mk, product makefiles) or customizing what a ROM ships: creating a vendor/<rom> directory (AndroidProducts.mk, COMMON_LUNCH_CHOICES, inherit-product, PRODUCT_PACKAGES, PRODUCT_COPY_FILES, version properties), adding apps (android_app from source or a Gradle/Compose project, android_app_import for APKs, privileged apps and privapp-permissions allowlists), removing or replacing AOSP apps (Browser2, Launcher3, overrides; PRODUCT_PACKAGES -= that does nothing), overlays (runtime_resource_overlay), choosing system, system_ext, product or vendor, or errors like 'depends on undefined module', 'Offending entries' (artifact path requirements), 'not in privileged permission allowlist' or 'not in privapp-permissions allowlist' at boot, 'mismatch or misordering in the <uses-library> tags', and file_list_diff."
---

# AOSP Product Customization

## Overview

A ROM is two kinds of build files.

- **Product configuration (Make):** `AndroidProducts.mk` and product makefiles decide which modules go into the images, and set properties and copied files. Kati reads them; Soong never does.
- **Modules (Soong, `Android.bp`):** what each app, library or file is and where it installs. `Android.mk` modules still build, but new modules go in `Android.bp`.

Two facts shape everything below:

- Product makefiles are not run top to bottom. `inherit-product` only records `@inherit:<file>` in each list variable, and the lists are merged after every makefile is read. A later makefile can't see, filter or remove what an inherited one adds. Make has no `-=` either: `PRODUCT_PACKAGES -= Foo` silently sets a different variable.
- An installed module can remove another one with `overrides`. That and choosing what to inherit are the only ways to drop an AOSP app.

Read the tree before writing: the module or variable you need may already exist under another name. The helpers come with `source build/envsetup.sh` (scripts in `build/soong/bin`): `allmod | grep -i <name>`, `pathmod <module>`, `get_build_var PRODUCT_PACKAGES`, and `grep -rn 'name: "<module>"' --include=Android.bp`.

## Step 1: The vendor directory

```
vendor/<rom>/
├── AndroidProducts.mk           # PRODUCT_MAKEFILES and COMMON_LUNCH_CHOICES
├── config/common.mk             # what every product of the ROM gets; inherit it from each device product
├── config/version.mk            # version properties
├── products/<rom>_<device>.mk   # or in the device tree, as LineageOS does
├── prebuilt/, overlay/, sepolicy/   # one Android.bp per module directory
```

```make
# AndroidProducts.mk
PRODUCT_MAKEFILES := $(LOCAL_DIR)/products/cortena_x86_64.mk
COMMON_LUNCH_CHOICES := cortena_x86_64-cp4a-userdebug cortena_x86_64-cp4a-eng
```

- **The release** in lunch choices must exist for the platform branch: `cp4a` is Android 17 QPR2 (`BUILD_ID` in `build/make/core/build_id.mk` starts with its name), `bp4a` is Android 16 QPR2. List them in `build/release/release_configs/`. A ROM can add its own release configs (`vendor/lineage/release/release_config_map.mk` in LineageOS).
- **A device product** inherits the AOSP base (`core_64_bit.mk`, `full_base_telephony.mk` or `aosp_base_telephony.mk`), the device's `device.mk`, then `vendor/<rom>/config/common.mk`, and sets `PRODUCT_NAME`, `PRODUCT_DEVICE`, `PRODUCT_BRAND`, `PRODUCT_MODEL`.
- **A directory of Android.mk files** needs an `Android.mk` that includes them; `Android.bp` files are found anywhere in the tree. A top-level `include $(call all-makefiles-under,...)` with no `.mk` below it does nothing.
- **Every fork of an AOSP project must track the same release** as the manifest's default revision. Check each fork's upstream with `git log -1 <aosp-remote>/<branch>`.

## Step 2: Choose the partition

| What                                                                                                            | Partition    | Android.bp                               | Android.mk                        |
| --------------------------------------------------------------------------------------------------------------- | ------------ | ---------------------------------------- | --------------------------------- |
| ROM apps, overlays, media, ROM-wide configs                                                                     | `product`    | `product_specific: true`                 | `LOCAL_PRODUCT_MODULE := true`    |
| ROM parts that talk to the framework (privileged system apps, services; privileged apps also work in `product`) | `system_ext` | `system_ext_specific: true`              | `LOCAL_SYSTEM_EXT_MODULE := true` |
| Hardware support, HALs, blobs                                                                                   | `vendor`     | `vendor: true` (or `soc_specific: true`) | `LOCAL_VENDOR_MODULE := true`     |
| Board-specific files                                                                                            | `odm`        | `device_specific: true`                  | `LOCAL_ODM_MODULE := true`        |
| Platform code                                                                                                   | `system`     | (default)                                | (default)                         |

Keep ROM additions out of `system`:

- Products built on `generic_system.mk` (all `aosp_*` and `full_base*` phones) restrict what may install under `system/`. When the product sets `PRODUCT_ENFORCE_ARTIFACT_PATH_REQUIREMENTS` to anything but `false` (`true`, `strict`, and also `relaxed`, which only skips the check for unused allowlist entries), a file there from another makefile fails with `Offending entries`. Unset, the build only lists them in `out/target/product/<device>/offending_artifacts.txt`. The AOSP products set it; a product renamed from one may not, and is then not checked until it is.
- `aosp_arm64`, `aosp_x86_64` and other GSI products set `PRODUCT_SOONG_DEFINED_SYSTEM_IMAGE := aosp_system_image`: the system image comes from a Soong module, and the build compares it with what Make would install (`file_list_diff`). An extra system module fails there.
- The boot animation is read from the boot animation APEX, then `/product/media/bootanimation.zip` (or the file `ro.product.bootanim.file` names), then `/oem/media/` and `/system/media/`.

## Step 3: Add, remove and replace

Recipes, with full module definitions: [references/apps.md](references/apps.md) (apps from source, from Gradle and Compose, prebuilt APKs, privileged apps, removing and replacing apps, overlays). Build file syntax and module types: [references/build-files.md](references/build-files.md).

- **Add a module:** define it in an `Android.bp`, then list its name in `PRODUCT_PACKAGES` in `config/common.mk`. `required:` in another module also pulls it in.
- **Remove an AOSP app:** an installed module with `overrides: ["Browser2", ...]`. Your replacement app is the natural place; for apps with no replacement, any small installed module can carry the list.
- **Replace an app:** your module with `overrides` on the old one. Launcher3 also provides recents (`config_recentsComponentName` points at Quickstep); a launcher without it breaks the recents button and gesture navigation. To keep Quickstep and still start on your launcher, make yours privileged with a higher HOME priority ([references/apps.md](references/apps.md)).
- **Properties:** `PRODUCT_PRODUCT_PROPERTIES`, `PRODUCT_SYSTEM_EXT_PROPERTIES`, `PRODUCT_VENDOR_PROPERTIES` (and `PRODUCT_SYSTEM_PROPERTIES` for system). A new property name has no SELinux label and reads as `default_prop`, which apps may not read. Label it in the ROM's policy: `PRODUCT_PRIVATE_SEPOLICY_DIRS += vendor/<rom>/sepolicy/private` (a product variable, so it works without a BoardConfig), and in that directory's `property_contexts` a line such as `ro.cortena.version u:object_r:build_prop:s0 exact string`. `build_prop`, the type of `ro.build.*`, is readable by every domain, and only init sets it. A property an app sets at runtime needs a type of its own with `set_prop` rules (`aosp-sepolicy` skill, "A ROM property"). Check with `adb shell getprop -Z <name>`.

## Step 4: Build and check

```bash
m nothing                                  # reads every Android.bp and product makefile; fast way to catch syntax and undefined modules
m <module>                                 # build one module
grep -i <name> out/target/product/<device>/.installable_files   # after m nothing: the files that will install, overrides applied
get_build_var PRODUCT_PACKAGES | tr ' ' '\n' | grep -i <name>   # is it listed? before overrides: an overridden app still shows
ls out/target/product/<device>/product/app out/target/product/<device>/system_ext/priv-app   # after m: what is installed
```

| Error                                                                                                                        | Meaning                                                                                                                                                                                                                                                          |
| ---------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `depends on undefined module "X"`                                                                                            | No `Android.bp` defines `X` in this checkout: a wrong name (find the real one with `allmod`, or in AOSP users such as SystemUI), a missing or half-synced project (`repo sync -c --force-sync <path>`), or a `soong_namespace` not in `PRODUCT_SOONG_NAMESPACES` |
| `Offending entries: system/...`                                                                                              | A file installs to `system/` that the product's artifact path rules forbid. Move it to `product` or `system_ext`                                                                                                                                                 |
| `file_list_diff` / system image differs                                                                                      | The product uses a Soong-defined system image; don't add system modules                                                                                                                                                                                          |
| `module "X" already defined` or `Duplicate module`                                                                           | Two `Android.bp` or `Android.mk` files define the name: a leftover copy, or a ROM and AOSP version of the same app. Remove one, or use `soong_namespace`                                                                                                         |
| `Signature\|privileged permissions not in privileged permission allowlist` (older: `privapp-permissions allowlist`), at boot | Not a build error: system_server stops the boot. A privileged app asks for a permission its allowlist doesn't list, or the allowlist is in another partition, names another package, or is a file not ending in `.xml`                                           |
| `mismatch or misordering in the <uses-library> tags`                                                                         | An `android_app_import` or app whose `uses_libs` / `optional_uses_libs` differ from its manifest's `<uses-library>` tags ([references/apps.md](references/apps.md))                                                                                              |

Test on a userdebug phone with `adb sync` or by flashing (`aosp-build` and `aosp-device-debugging` skills). Check with `adb shell pm list packages -f | grep <name>` and `adb shell pm path <package>`.

## Common mistakes

| Mistake                                                                      | Instead                                                                                  |
| ---------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| `PRODUCT_PACKAGES -= Foo` or `$(filter-out ...)` to drop an inherited app    | `overrides` in an installed module, or don't inherit the makefile that adds it           |
| `PRODUCT_COPY_FILES` into `system/` for ROM files                            | `product` (`$(TARGET_COPY_OUT_PRODUCT)/...`) or a `prebuilt_etc`/`prebuilt_media` module |
| Copying a file with `PRODUCT_COPY_FILES` that a module already installs      | One of the two; the same path from both is a conflict                                    |
| A lunch release from another Android version (`bp4a` on Android 17)          | The release matching `build_id.mk`                                                       |
| A privileged app without an allowlist, or the allowlist on another partition | `privapp_allowlist` on the app, which installs it next to the app                        |
| Guessing an AndroidX module name                                             | `allmod \| grep androidx.compose`; the name is `androidx.<group>_<artifact>`             |
| Leaving the old app installed next to its replacement                        | `overrides` on the replacement                                                           |
| A new property without a label                                               | `property_contexts` in the ROM's `system_ext` or `product` policy                        |
| An `appop` permission (`MANAGE_EXTERNAL_STORAGE`) in the privapp allowlist   | Only `privileged` permissions go there; preinstalled apps get that one already           |

## Sources

- [Soong build system](https://source.android.com/docs/setup/build), [Product partitions](https://source.android.com/docs/core/architecture/partitions/product-partitions), [Add a new device](https://source.android.com/docs/setup/create/new-device), [Partitions](https://source.android.com/docs/core/architecture/partitions), [Privileged permission allowlist](https://source.android.com/docs/core/permissions/perms-allowlist), [Runtime resource overlays](https://source.android.com/docs/core/runtime/rros)
- In the AOSP tree: `build/make/core/product.mk` (how `inherit-product` merges lists), `build/make/core/main.mk` (`overrides`), `build/make/target/product/` (`handheld_product.mk` and the rest), `build/soong/java/app.go` and `app_import.go` (app properties), `build/soong/README.md`, `frameworks/base/cmds/bootanimation/BootAnimation.cpp`
- LineageOS `vendor/lineage` for a working ROM vendor directory
