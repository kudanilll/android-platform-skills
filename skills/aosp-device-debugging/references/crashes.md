# Crashes, failing HALs and SELinux denials

## Contents

- Native crashes and tombstones
- Libraries and HALs that won't start
- Java crashes and ANRs
- SELinux denials
- A phone that works: checking its health

## Native crashes and tombstones

- A native crash writes a short dump to logcat (lines tagged `DEBUG`, starting at `*** *** ***`, with `Fatal signal <n>` before it) and a full tombstone to `/data/tombstones/` (root only). The phone keeps ten, `tombstone_00` to `tombstone_09`, overwriting the oldest; `.pb` files are the same data as protobuf.
- The tombstone has every thread's backtrace, the memory map and open files; the logcat dump has only the crashing thread.
- Read the signal first:

| Signal                   | Meaning                                | Look for                                                                                                                                  |
| ------------------------ | -------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| `SIGABRT`                | The code aborted on purpose            | The `Abort message:` line: a failed assertion or `CHECK`, `FORTIFY: ... prevented ... write`, `stack corruption detected`, an fdsan error |
| `SIGSEGV`, `SEGV_MAPERR` | Access to an address that isn't mapped | `fault addr` 0 or small: a null pointer and a field offset                                                                                |
| `SIGSEGV`, `SEGV_ACCERR` | Access the mapping forbids             | Writing read-only memory, running non-executable memory                                                                                   |

- A signal line ending in `from pid <n>, uid <n>` (`SI_USER`, `SI_QUEUE`) means another process sent the signal: the process was killed, it did not fault. `from pid 1` is init stopping the service; look for why init stopped it.
- **Symbolize** with the build that made the image: after `lunch`, `stack < tombstone_00` reads `out/target/product/<device>/symbols`. The tombstone's `Build fingerprint` must match the build you symbolize with. Custom ROMs often spoof the fingerprint (it then names the stock firmware); compare `ro.build.date.utc` on the phone with `out/target/product/<device>/system/build.prop` instead. Frames in prebuilt vendor blobs have no symbols; reason from the library name and the frames that call it.
- **A live process:** `debuggerd <pid>` prints a full tombstone, `debuggerd -b <pid>` only the backtraces (root).
- **A debugger:** `lldbclient.py -p <pid>` from a lunched tree. While `lldb` or `strace` is attached, the crash dumper can't attach, so no tombstone is written.

## Libraries and HALs that won't start

- `CANNOT LINK EXECUTABLE "<binary>": library "libfoo.so" not found`, or `dlopen failed`: a blob is missing from `proprietary-files.txt` or sits in the wrong partition, or a library it needs was removed in this Android version. List what a binary needs with `llvm-readelf -d <file>` (in `prebuilts/clang/host/linux-x86/*/bin/`), and check each library is on the phone.
- **Is it running?** `getprop init.svc.<name>`, and the `Service ... exited` lines in logcat.
- **Did it register?** AIDL services: `adb shell service list` (or `dumpsys -l`). HIDL services: `adb shell lshal`. A HAL that runs but never registers is usually missing from the VINTF manifest, or registers an instance name the framework doesn't ask for.
- **Is SELinux blocking it?** Look for `avc: denied` lines whose `scontext` is the HAL's domain, and for the init "no domain transition" error.

## Java crashes and ANRs

- Java crashes: `FATAL EXCEPTION` in logcat (tag `AndroidRuntime`), `am_crash` in the events buffer (`logcat -b events`).
- ANRs: `ANR in <package>` in logcat, `am_anr` in the events buffer, and the thread dump in `/data/anr/` (root). In the dump, read the main thread: `Blocked` with `waiting to lock ... held by tid=<n>` names the thread holding the lock; a thread stuck in a Binder call points at the process on the other side.
- `adb bugreport <file>.zip` collects all of this, including ANR traces, on any build. It holds private data; keep it local.

## SELinux denials

- Read a denial: `avc: denied { read write } for comm="rmt_storage" name="mem" scontext=u:r:rmt:s0 tcontext=u:object_r:kmem_device:s0 tclass=chr_file`. The braces hold the action, `scontext` is the actor's domain, `tcontext` is the target's type, `tclass` the kind of object, `comm` the process.
- Collect them: `adb logcat -b events -d | grep 'avc: '` and `adb shell dmesg | grep 'avc: '`.
- **Confirm with permissive only with the user's yes**, and undo it: `adb root`, then `adb shell setenforce 0` (userdebug and eng builds only), or `androidboot.selinux=permissive` on the kernel command line during early bring-up (init ignores it on user builds). Production phones must run enforcing.
- **Fix in this order** (the `aosp-sepolicy` skill has the details and groups denials with `denials.sh`):
  1. The label. A `tcontext` like `u:object_r:vendor_file:s0` or `device:s0` on something that needs its own type means a missing entry in `file_contexts`, `genfs_contexts`, `property_contexts` or `service_contexts`.
  2. A narrow allow rule in the device's policy (`BOARD_VENDOR_SEPOLICY_DIRS`), only for the denial you read.
  3. A `neverallow` failure at build time means the access is forbidden by design. Change the design; don't remove the neverallow.
- `audit2allow` is no longer part of AOSP; it comes from the distribution (`policycoreutils-python-utils` on Ubuntu). Use its output as a draft: it allows exactly what was denied, labels included, and often too much.

## A phone that works: checking its health

When nothing is visibly broken and the user asks what is wrong, rank what the logs show instead of listing every error:

- Group before counting. Denials by `scontext`, `tcontext` and permission; crashes by process (the `crashed processes` list in `summary.txt`). One mislabeled file can produce thousands of denials.
- Denial counts in logcat are a floor: the kernel rate-limits audit messages. The audit serial in `dmesg` (`audit(<time>:<serial>)`) counts them all.
- Leave out what your own tools caused: crashes of instrumentation or UI automation packages run from the PC, and the `adb` and `logcat` processes.
- Check how far back the log reaches before saying something didn't happen: `logcat -g` shows the buffer sizes, and an app or HAL that logs at error level every second can push a 256 KiB buffer to a few minutes.
- Usually noise: `binder_alloc: ... spamming oneway?` for a frozen cached app, and `lmkd` killing cached apps (high `oom_score_adj`).
- Rank by effect: a kernel oops or a crash loop in a system process first, then a HAL that fails or a feature that doesn't work (a denial whose `comm` is a HAL, `Failed to write`), then wrong labels that only lose statistics, then app bugs.
