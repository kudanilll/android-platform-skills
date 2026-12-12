# Apps: add, remove, replace, overlay

## Contents

- An app from source
- A Gradle or Compose project
- A prebuilt APK
- Privileged apps and the permission allowlist
- Platform signature and hidden APIs
- Removing an AOSP app
- Replacing an AOSP app
- Overlays

## An app from source

```bp
android_app {
    name: "Calculator",
    srcs: ["src/**/*.kt", "src/**/*.java"],
    resource_dirs: ["res"],
    manifest: "AndroidManifest.xml",   // the default; set it when the manifest is elsewhere
    sdk_version: "current",            // public SDK; "system_current" for @SystemApi
    product_specific: true,
    static_libs: ["androidx.core_core-ktx"],
}
```

- Then `PRODUCT_PACKAGES += Calculator`. The module name is also the APK name (`/product/app/Calculator/Calculator.apk`).
- The manifest needs `package="..."`: aapt2 refuses a manifest without it, and `package_name:` on an `android_app` only renames a package that is already there.
- Libraries are Soong modules, not Maven coordinates. AndroidX is `androidx.<group>_<artifact>`: `androidx.compose.material3_material3`, `androidx.lifecycle_lifecycle-runtime-compose`. Find names with `allmod | grep androidx.<group>`, or copy them from an AOSP app that uses the library (`frameworks/base/packages/SystemUI/compose/core/Android.bp`).

## A Gradle or Compose project

Two ways; pick one per app.

**Build it with Soong.** Write an `Android.bp` next to the Gradle files. AGP 8 and later take the package from `namespace` and refuse `package=` in the manifest, so give Soong a copy that has it, made at build time:

```bp
genrule {
    name: "Glyph-manifest",
    srcs: ["app/src/main/AndroidManifest.xml"],
    out: ["AndroidManifest.xml"],
    cmd: "sed 's|<manifest |<manifest package=\"com.cortena.glyph\" |' $(in) > $(out)",
}

android_app {
    name: "Glyph",
    manifest: ":Glyph-manifest",
    srcs: ["app/src/main/java/**/*.kt"],
    resource_dirs: ["app/src/main/res"],
    sdk_version: "current",
    product_specific: true,
    static_libs: [
        "androidx.activity_activity-compose",
        "androidx.compose.material3_material3",
        "androidx.compose.runtime_runtime",    // listed directly: this is what turns on the Compose compiler plugin
        "androidx.compose.ui_ui",
        "androidx.core_core-ktx",
    ],
}
```

- Soong adds `kotlin-compose-compiler-plugin` only when `androidx.compose.runtime_runtime` is a direct `static_libs` entry (`build/soong/java/base.go`, `useCompose`).
- **Versions differ from Gradle's.** The tree has one version of each AndroidX library (`prebuilts/sdk/current/androidx/m2repository`, often an alpha) and its own Kotlin. Code written against a newer Compose BOM or Kotlin can fail to compile; fix the code or use the other way.
- **Mapping Gradle to Soong:**
  - `minSdk` becomes `min_sdk_version`; `versionCode` and `versionName` go in the manifest (`manifest_values` exists only on test apps).
  - The `kotlin-parcelize` plugin becomes `kotlin_plugins: ["kotlin-parcelize-compiler-plugin"]` plus `kotlin-parcelize-runtime` in `static_libs`.
  - Coroutines are `kotlinx_coroutines`.
  - Kotlin Multiplatform artifacts drop the `-android` suffix: `foundation-android` is `androidx.compose.foundation_foundation`.
- Gradle-only features don't exist: build types, flavors, `buildConfigField`, KSP or kapt processors unless the tree has them as Soong plugins.
- A multi-module Gradle project becomes one `android_app` with every module's sources and resources listed, or one `android_library` per module.

**Build it with Gradle, import the APK.** `./gradlew assembleRelease`, then the APK goes in with `android_app_import` (next section). Simple, but the APK is a binary in the tree and must be rebuilt by hand for every change.

## A prebuilt APK

```bp
android_app_import {
    name: "FDroid",
    apk: "F-Droid.apk",
    preprocessed: true,       // installed byte for byte: it keeps its own signature, so it can update itself and its data survives updates from its store
    product_specific: true,
    overrides: ["Browser2"],  // optional
}
```

- `preprocessed: true` (it implies `presigned: true`) installs the APK unchanged. Any APK with `targetSdkVersion` 30 or higher needs it. With `presigned: true` alone, the build zipaligns the APK and uncompresses its libraries, which would break its v2 signature, so it stops with `must set preprocessed: true` (`build/soong/scripts/check_prebuilt_presigned_apk.py`). `presigned: true` alone is only for APKs that target 29 or lower.
- A preprocessed APK must already be zipaligned (4 bytes) with uncompressed native libraries, and with `privileged: true` uncompressed dex too (unless the product sets `DONT_UNCOMPRESS_PRIV_APPS_DEXS`). Otherwise the build stops with `Improper zip alignment`, `Contains compressed JNI libraries` or `Contains compressed dex files and is privileged`. For an APK you can't rebuild, `skip_preprocessed_apk_checks: true` installs it anyway; the build refuses that flag on an APK that has none of these issues.
- `certificate: "platform"` or another key re-signs the APK instead; then only updates signed with that key install over it.
- `android_app_import` checks the APK's `<uses-library>` tags against `uses_libs` and `optional_uses_libs` and stops with `mismatch or misordering in the <uses-library> tags`. Copy them in the APK's order from `aapt2 dump badging <apk> | grep uses-library`: `uses-library` lines go in `uses_libs`, `uses-library-not-required` lines in `optional_uses_libs`.
- Check a downloaded APK before committing it: `apksigner verify --print-certs <apk>` against the fingerprint its publisher states.
- From `Android.mk`: `LOCAL_MODULE`, `LOCAL_SRC_FILES` → `apk`, `LOCAL_CERTIFICATE := PRESIGNED` → `presigned: true` (`preprocessed: true` for targetSdkVersion 30 and higher), `LOCAL_PRODUCT_MODULE` → `product_specific`, `LOCAL_OVERRIDES_PACKAGES` → `overrides`, `LOCAL_PRIVILEGED_MODULE` → `privileged`.

## Privileged apps and the permission allowlist

`privileged: true` installs to `priv-app/`. Every privileged permission the app requests (protection level `privileged`, for example `WRITE_SECURE_SETTINGS`) must be listed for its package in an allowlist on the same partition; otherwise the phone doesn't boot (`ro.control_privapp_permissions=enforce`). The check runs at boot in system_server, never in the build: `Signature|privileged permissions not in privileged permission allowlist: <package> (<path>): <permission>` (older releases: `...not in privapp-permissions allowlist`).

```bp
android_app {
    name: "Capsule",
    // ...
    system_ext_specific: true,    // or product_specific: priv-app works in both
    privileged: true,
    privapp_allowlist: "privapp_allowlist_app.cortena.capsule.xml",   // installed to the same partition's etc/permissions
}
```

```xml
<permissions>
    <privapp-permissions package="app.cortena.capsule">
        <permission name="android.permission.WRITE_SECURE_SETTINGS"/>
    </privapp-permissions>
</permissions>
```

- The package name is the installed APK's, the one in the logcat error, not the Gradle module name.
- The app must also request the permission with `<uses-permission>`; the allowlist only allows it.
- Only `privileged` permissions go in the allowlist. An `appop` one such as `MANAGE_EXTERNAL_STORAGE` (`signature|appop|preinstalled`) is granted to any preinstalled app, and "All files access" counts as on until the user turns it off (`Environment.isExternalStorageManager`). Check a permission's `protectionLevel` in `frameworks/base/core/res/AndroidManifest.xml`.
- An app updated from a store skips the check (`isUpdatedSystemApp`), so a new privileged permission in a later version doesn't stop the boot.
- `android_app_import` has no `privapp_allowlist`: ship the XML as `prebuilt_etc { name: "privapp-permissions-<app>.xml", src: "...", sub_dir: "permissions", product_specific: true }` on the app's partition, and add it to the app's `required`. The file installs under the module name unless `filename: "privapp-permissions-<app>.xml"` or `filename_from_src: true` names it, and SystemConfig reads only names ending in `.xml`.
- Find what an app needs: the boot error lists the missing permissions; on a running userdebug build, `adb shell pm get-privapp-permissions <package>` shows what the allowlists grant.

## Platform signature and hidden APIs

- `certificate: "platform"` signs with the platform key, for `signature` permissions and `android:sharedUserId="android.uid.system"`. Only for apps that need it; with release keys, the platform key is the ROM's own.
- `platform_apis: true` (instead of `sdk_version`) compiles against hidden APIs. Such apps depend on the platform version and break on framework changes.

## Removing an AOSP app

`Browser2`, `Calendar`, `Camera2`, `Contacts`, `DeskClock`, `Gallery2`, `LatinIME`, `Music` and `QuickSearchBox` come from `build/make/target/product/handheld_product.mk`; `Launcher3QuickStep` from `handheld_system_ext.mk`. Every `full_base*` and `aosp_*` phone inherits them. Find where a package comes from: `grep -rn '\bName\b' build/make/target/product device/ vendor/`.

1. **`overrides` on an installed module** (`build/make/core/main.mk` drops the overridden names of installed packages, executables, shared libraries and etc files). Put it on the replacement, or, for apps with no replacement, on a small module your product installs anyway:

   ```bp
   prebuilt_etc {
       name: "cortena-removed-packages",
       src: "removed-packages.txt",          // any small file; it documents the list on the phone
       product_specific: true,
       overrides: ["Browser2", "Calendar", "Gallery2", "QuickSearchBox"],
   }
   ```

   and `PRODUCT_PACKAGES += cortena-removed-packages`.

2. **Not inheriting the makefile.** Write your own copy of `handheld_product.mk` without the apps, and inherit its parts instead of `full_base_telephony.mk`. More control, more to keep in sync with each Android release.

Check other apps don't need what you remove: `grep -rn '"<Name>"' --include=Android.bp` for `required:` users, and boot the result.

## Replacing an AOSP app

```bp
android_app {
    name: "CortenaLauncher",
    // ...
    product_specific: true,
    overrides: ["Launcher3QuickStep", "Launcher3"],
}
```

- A launcher: the app is `Launcher3QuickStep`, which `handheld_system_ext.mk` lists itself; `Launcher3` is only a `phony` module that pulls it in (`packages/apps/Launcher3/Android.bp`). So `overrides: ["Launcher3"]` alone removes nothing: name `Launcher3QuickStep`. The framework's `config_recentsComponentName` names Quickstep's recents, and a launcher without its own recents breaks the recents button and gesture navigation; point the config at the new launcher with an overlay when it has one.
- **Keeping Quickstep for recents** and still starting on your launcher: no `overrides`, `privileged: true` on your launcher, and `android:priority="1"` on its HOME `<intent-filter>`. There is no config for a default home app: on first boot the Home role goes to the HOME activity with the highest priority (`HomeRoleBehavior`; a tie leaves the choice to the user), and priority above 0 counts only for privileged apps (`ComponentResolver` caps the rest to 0). Launcher3 stays in Settings as a home app the user can pick.
- A keyboard, dialer or SMS app: also set the default (`config_defaultDialer` and the like) with an overlay, or the role stays on the old package name.

## Overlays

```bp
runtime_resource_overlay {
    name: "CortenaFrameworkOverlay",
    product_specific: true,      // RROs go in product (or vendor for hardware configs)
}
```

```xml
<!-- AndroidManifest.xml -->
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="app.cortena.overlay.framework">
    <overlay android:targetPackage="android" android:isStatic="true" android:priority="10"/>
</manifest>
```

- Resources go in `res/values/*.xml` with the same names as the target's (`frameworks/base/core/res/res/values/config.xml` for `android`).
- `PRODUCT_PACKAGES += CortenaFrameworkOverlay`. Check it is on: `adb shell cmd overlay list | grep -i cortena`.
- Only resources can be overlaid; code changes need the framework itself.
