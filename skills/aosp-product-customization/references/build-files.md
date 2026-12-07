# Build files: Android.bp, Android.mk and product makefiles

## Contents

- Android.bp syntax
- Common module types
- Android.mk to Android.bp
- Product makefile variables
- Namespaces and duplicate names

## Android.bp syntax

```bp
// comments use //; no conditionals, no loops
my_srcs = ["a.kt", "b.kt"]          // variables are assigned once, before use

android_app {
    name: "Foo",                     // unique in the tree (or in its namespace)
    srcs: my_srcs + ["c.kt"],        // lists concatenate with +
    static_libs: ["androidx.core_core-ktx"],
    required: ["foo-config.xml"],    // installed whenever Foo is
    product_specific: true,
    arch: { arm64: { srcs: [...] } },
}
```

- Variants per product or release use `select()` with a soong config variable, not `ifeq`. Simple ROMs rarely need them; keep conditions in the product makefiles instead.
- `bpfmt -w Android.bp` formats a file. `m nothing` parses every `Android.bp`.
- Property names and types: `build/soong/README.md`, and the struct for each module type in `build/soong` (`java/app.go`, `java/app_import.go`, `etc/prebuilt_etc.go`).

## Common module types

| Module type                                      | For                                                                        |
| ------------------------------------------------ | -------------------------------------------------------------------------- |
| `android_app`                                    | An app built from source                                                   |
| `android_app_import`                             | A prebuilt APK                                                             |
| `android_library`                                | Kotlin or Java code with resources, used by apps                           |
| `java_library`                                   | Kotlin or Java code without resources                                      |
| `runtime_resource_overlay`                       | An overlay APK                                                             |
| `prebuilt_etc`                                   | A file under `etc/` (`sub_dir: "permissions"`, `"sysconfig"`, `"init"`...) |
| `prebuilt_media`                                 | A file under `media/` (boot animation)                                     |
| `prebuilt_font`, `prebuilt_usr_share` and others | Files for other install directories                                        |
| `cc_binary`, `cc_library_shared`                 | Native code                                                                |
| `sh_binary`                                      | A shell script installed as a binary                                       |
| `filegroup`                                      | A named list of files other modules refer to with `":name"`                |

Partition properties are the same on every type: `product_specific`, `system_ext_specific`, `vendor`, `device_specific`. Every module type also takes `overrides`, `required` and `init_rc` (for daemons, the `.rc` file to install next to the binary).

## Android.mk to Android.bp

`androidmk Android.mk > Android.bp` (built with `m androidmk`) converts most modules and marks what it can't convert. The usual mapping:

| Android.mk                                                               | Android.bp                                          |
| ------------------------------------------------------------------------ | --------------------------------------------------- |
| `LOCAL_MODULE`                                                           | `name`                                              |
| `LOCAL_SRC_FILES`                                                        | `srcs` (code), `apk` (APK), `src` (one file)        |
| `LOCAL_STATIC_ANDROID_LIBRARIES`, `LOCAL_STATIC_JAVA_LIBRARIES`          | `static_libs`                                       |
| `LOCAL_REQUIRED_MODULES`                                                 | `required`                                          |
| `LOCAL_OVERRIDES_PACKAGES`                                               | `overrides`                                         |
| `LOCAL_CERTIFICATE := platform` / `PRESIGNED`                            | `certificate: "platform"` / `presigned: true`       |
| `LOCAL_PRIVILEGED_MODULE := true`                                        | `privileged: true`                                  |
| `LOCAL_PRODUCT_MODULE`, `LOCAL_SYSTEM_EXT_MODULE`, `LOCAL_VENDOR_MODULE` | `product_specific`, `system_ext_specific`, `vendor` |
| `LOCAL_SDK_VERSION`, `LOCAL_PRIVATE_PLATFORM_APIS`                       | `sdk_version`, `platform_apis: true`                |
| `include $(BUILD_PREBUILT)` with `LOCAL_MODULE_CLASS := ETC`             | `prebuilt_etc`                                      |

Keep `Android.mk` only for what Soong can't express (rare in a ROM vendor directory).

## Product makefile variables

| Variable                                                                                   | What it does                                                                                                                          |
| ------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------- |
| `$(call inherit-product, <file>)`                                                          | Takes everything `<file>` sets; lists are merged after all files are read                                                             |
| `$(call inherit-product-if-exists, <file>)`                                                | The same, skipped if the file is missing                                                                                              |
| `PRODUCT_PACKAGES`                                                                         | Module names to install                                                                                                               |
| `PRODUCT_PACKAGES_DEBUG`, `PRODUCT_PACKAGES_ENG`                                           | Installed only on userdebug and eng, or eng only                                                                                      |
| `PRODUCT_COPY_FILES`                                                                       | `src:dest` pairs; `dest` relative to the product out directory, for example `$(TARGET_COPY_OUT_PRODUCT)/etc/foo.xml`. Prefer a module |
| `PRODUCT_PRODUCT_PROPERTIES` and the `SYSTEM`, `SYSTEM_EXT`, `VENDOR`, `ODM` variants      | Lines for that partition's `build.prop`. `key?=value` sets a default a later value replaces                                           |
| `PRODUCT_SOONG_NAMESPACES`                                                                 | Soong namespaces this product builds from                                                                                             |
| `PRODUCT_NAME`, `PRODUCT_DEVICE`, `PRODUCT_BRAND`, `PRODUCT_MODEL`, `PRODUCT_MANUFACTURER` | Identity; single values: the current file wins over inherited ones, and among inherited ones the first wins                           |
| `PRODUCT_ENFORCE_ARTIFACT_PATH_REQUIREMENTS`                                               | `true`, `relaxed`, `strict` or `false`; set by the AOSP base products                                                                 |
| `DEVICE_PACKAGE_OVERLAYS`, `PRODUCT_PACKAGE_OVERLAYS`                                      | Old static overlays, built into the target APK; new work uses `runtime_resource_overlay`                                              |

- `get_build_var <VAR>` prints the final value after lunch.
- `BoardConfig.mk` variables (`BOARD_*`, `TARGET_*`) describe the hardware and the images. They are read in a separate step: set them in the device tree, not in a product makefile.
- `$(shell ...)` runs at configuration time on every build, for example a build date. It makes builds differ even when nothing changed.

## Namespaces and duplicate names

- Two `Android.bp` files can't define the same module name. A ROM version of an AOSP app either replaces the AOSP project in the manifest (fork it, or `<remove-project>` it), or takes a new name and `overrides` the old one.
- `soong_namespace {}` at the top of an `Android.bp` puts that directory's modules in a namespace (device trees do this for their HALs). They build only for products that list the directory in `PRODUCT_SOONG_NAMESPACES`, and other namespaces refer to them as `//path/to/dir:name`.
