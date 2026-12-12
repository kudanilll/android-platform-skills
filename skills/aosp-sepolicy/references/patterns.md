# Policy patterns

Each pattern names the files in the device's vendor policy directory (the one in `BOARD_VENDOR_SEPOLICY_DIRS`). `foo` is a placeholder. Grep the tree first: the type or label may already exist under another name.

## Contents

- A sysfs or proc node
- A device node
- A file or binary on /vendor
- A new vendor daemon
- A HAL service (AIDL and HIDL)
- A vendor property
- A ROM property
- Owner and mode instead of dac_override
- Checking a change on the phone

## A sysfs or proc node

`file.te`:

```
type sysfs_foo, sysfs_type, fs_type;
```

`genfs_contexts`:

```
genfscon sysfs /devices/platform/soc/foo/enable u:object_r:sysfs_foo:s0
```

- The path is the real one, relative to the mount point: no `/sys` prefix, and no symlinks. `/sys/class/...` and `/sys/bus/...` are links; resolve them with `adb shell readlink -f <path>`.
- `genfscon` matches by prefix, so a directory label covers what is under it, and the longest matching line wins. A parent line (`/devices/platform/fingerprint` as `sysfs_fingerprint`) also labels its `wakeup` child; give the child its own, longer line. Label the stable part of a path: `wakeup<n>` and `input<n>` numbers can change between kernels or boots.
- Reuse AOSP's types when they fit, because AOSP domains already have access to them: `sysfs_wakeup` for wakeup sources (read by `system_suspend`), `sysfs_leds`, `sysfs_batteryinfo`, `sysfs_thermal` and the others in `system/sepolicy/public/file.te`.
- AOSP's own sysfs labels come in versions; `BOARD_GENFS_LABELS_VERSION` picks one (on the phone: `/vendor/etc/selinux/genfs_labels_version.txt`). A newer version labels more nodes, which can change what a domain may read.
- Then give the domain access: `r_dir_file(hal_foo_default, sysfs_foo)` to read, `allow hal_foo_default sysfs_foo:file rw_file_perms;` to write.

## A device node

`device.te` and `file_contexts`:

```
type foo_device, dev_type;
/dev/foo                          u:object_r:foo_device:s0
```

The owner and mode come from a `ueventd.rc` line (`/dev/foo 0660 system system`), not from policy. Access: `allow hal_foo_default foo_device:chr_file rw_file_perms;`.

## A file or binary on /vendor

`file_contexts` (the path is a regular expression; escape dots):

```
/vendor/bin/hw/vendor\.foo\.hardware\.bar-service    u:object_r:hal_bar_default_exec:s0
/vendor/etc/foo(/.*)?                                 u:object_r:vendor_foo_file:s0
```

Some trees write `/(vendor|system/vendor)/...` so the line also matches phones without a separate vendor partition.

## A new vendor daemon

`foo.te`:

```
type foo, domain;
type foo_exec, exec_type, vendor_file_type, file_type;
init_daemon_domain(foo)
```

`file_contexts`: `/vendor/bin/foo u:object_r:foo_exec:s0`. The `.rc` service needs no `seclabel`: the label of the binary picks the domain. Boot once on userdebug, then add rules for what the daemon was denied, one group at a time.

## A HAL service

**A HAL AOSP defines** (power, light, vibrator...): the domain joins the HAL's attribute, and AOSP's rules for that HAL apply.

```
type hal_foo_default, domain;
hal_server_domain(hal_foo_default, hal_foo)
type hal_foo_default_exec, exec_type, vendor_file_type, file_type;
init_daemon_domain(hal_foo_default)
```

**A vendor AIDL service** (`vendor.foo.IBar/default`): `service.te`, `service_contexts`, and the server's `.te`:

```
type vendor_foo_bar_service, hal_service_type, service_manager_type;
vendor.foo.IBar/default    u:object_r:vendor_foo_bar_service:s0
binder_use(foo)
add_service(foo, vendor_foo_bar_service)
```

Clients need `allow <client> vendor_foo_bar_service:service_manager find;` and `binder_call(<client>, foo)`. Check registration with `adb shell service list`.

A HAL AOSP doesn't define (most OEM blobs) needs two patterns together: the daemon ("A new vendor daemon") and the service registration below.

**A vendor HIDL service** (`vendor.foo.hardware.bar@1.0::IBar`): `hwservice.te`, `hwservice_contexts` (package and interface, no version), and the server's `.te`:

```
type vendor_foo_bar_hwservice, hwservice_manager_type;
vendor.foo.hardware.bar::IBar    u:object_r:vendor_foo_bar_hwservice:s0
hwbinder_use(foo)
add_hwservice(foo, vendor_foo_bar_hwservice)
get_prop(foo, hwservicemanager_prop)
```

Check registration with `adb shell lshal`. Both kinds must also be in the VINTF manifest, or the service manager refuses them.

## A vendor property

`property.te`, `property_contexts`, and the domains that use it:

```
vendor_internal_prop(vendor_foo_prop)
persist.vendor.foo.     u:object_r:vendor_foo_prop:s0
vendor.foo.mode         u:object_r:vendor_foo_prop:s0 exact string
set_prop(hal_foo_default, vendor_foo_prop)
get_prop(foo, vendor_foo_prop)
```

- `vendor_internal_prop`: used only by vendor processes. `vendor_restricted_prop`: system may read it. `vendor_public_prop`: no restriction.
- Who sets it: the `scontext` of the `property_service` denial (init logs it; `pid=` names the process). Values from vendor `.rc` files and `vendor/build.prop` are set as `vendor_init`.
- A line without `exact` is a prefix, and the longest match wins. Grep for an existing prefix (`persist.vendor.camera.`) first; with Qualcomm's `sepolicy_vndr` or MediaTek's policy in the tree, a new prefix of yours can take names they label, so use `exact` for single properties. Names start with `vendor.`, `persist.vendor.` or `ro.vendor.`; types with `vendor_`.
- Values set in `vendor/build.prop` or with `setprop` in a vendor `.rc` are set by `vendor_init`: `set_prop(vendor_init, vendor_foo_prop)`.
- The build checks names on phones whose `PRODUCT_SHIPPING_API_LEVEL` is 29 (Android 10) or higher, and the `vendor_` type names from 30 (Android 11). `persist.camera.` stays allowed up to 30, for camera blobs that use it. A blob that reads another name outside the namespace can't be renamed: find another way to give it the value, rather than `BUILD_BROKEN_VENDOR_PROPERTY_NAMESPACE`.

## A ROM property

Properties the ROM adds (`ro.myrom.version`, `persist.myrom.feature_x`) are platform properties, not vendor ones. Label them in the ROM's private policy on system_ext (`SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS`) or product (`PRODUCT_PRIVATE_SEPOLICY_DIRS`), with the `system_` macros. This is how LineageOS labels `ro.lineage.*` (`device/lineage/sepolicy/common/private`).

```
SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += vendor/myrom/sepolicy/private   # product makefile; the files below go in that directory
system_internal_prop(myrom_feature_prop)                  # property.te
persist.myrom.feature_x   u:object_r:myrom_feature_prop:s0 exact bool   # property_contexts
set_prop(system_app, myrom_feature_prop)                  # system_app.te; set_prop also lets it read
```

- `system_internal_prop`: only platform processes may read or set it. `system_restricted_prop`: vendor processes may read it, only platform processes set it. `system_public_prop`: no restriction.
- **Read-only values from the build** (`ro.myrom.version` in `product/etc/build.prop`) can take `build_prop`, the type of `ro.build.*`: every domain may read it and only init sets it. A type of your own needs `get_prop()` for each reader, as LineageOS does with `custom_version_prop` and `get_prop(system_app, custom_version_prop)`.
- **An unlabeled property stays `default_prop`,** and only init may set it: `neverallow { domain -init } default_prop:property_service set` (`private/property.te`). No allow rule fixes the denial; the label does.

## Owner and mode instead of dac_override

A `dac_override` denial means the process tried a file whose owner and mode don't let it in, and only the capability would have bypassed that. Fix the file:

```
on boot
    chown system system /sys/kernel/foo/boost
    chmod 0664 /sys/kernel/foo/boost
```

Check first: the file's mode (`adb shell stat <file>`) and the process's uid and groups (`adb shell ps -AZ`, `cat /proc/<pid>/status`). A service running as root still hits this on a 0444 file. If the file's change time is after boot, something changed the mode at runtime: an `.rc`, a vendor script, or on a rooted phone a module in `/data/adb/modules`. Fix or remove that instead of adding a `chmod` that fights it. If the node can't be written at all (no write handler in the driver), remove its use from the config that writes it (`powerhint.json`) instead.

## Checking a change on the phone

- Labels: `adb shell ls -Z <path>`, `ps -AZ | grep <process>`, `getprop -Z <property>`.
- Denials: `bash scripts/denials.sh` after a reboot shows whether the group is gone.
- Built policy: `out/target/product/<device>/vendor/etc/selinux/`; the vendor part as text: `vendor_sepolicy.cil`. To see what AOSP already allows a domain, search `system/sepolicy` with `grep -rn '<domain>'`, or run `sesearch` (setools, from the Linux distribution) on `precompiled_sepolicy`.
