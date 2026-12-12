#!/usr/bin/env bash
# Group SELinux denials and say, for each group, whether the fix is a label, a file owner or mode,
# or an allow rule. The rules it prints are drafts: read the hint before writing any of them.
# Reads log files (logcat with all buffers, dmesg for early boot, or both: copies of one kernel line count once),
# or the connected phone.
# A name without a path: find it with adb shell find /sys -xdev -inum <ino> (or /vendor, /data).
# Read-only. Usage: bash denials.sh [-n <groups>] [log files...]    (default: 30 groups, from adb)
set -u
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' # Git Bash on Windows: keep adb arguments as they are
max=30
[ "${1:-}" = -n ] && { max=$2; shift 2; }

if [ $# -eq 0 ]; then
  # logd copies the kernel's audit messages into logcat; dmesg alone would miss the rate-limited ones the same way
  adb exec-out logcat -b all -d 2>/dev/null
else
  cat "$@"
fi | tr -d '\r' | grep -E 'avc: +denied' | awk -v max="$max" '
function field(k,   r) { # value of k=... in the current line, quotes stripped
  if (match($0, " " k "=\"[^\"]*\"")) r = substr($0, RSTART + length(k) + 3, RLENGTH - length(k) - 4)
  else if (match($0, " " k "=[^ ]+")) r = substr($0, RSTART + length(k) + 2, RLENGTH - length(k) - 2)
  return r
}
function type(ctx,   a) { split(ctx, a, ":"); return a[3] }
{
  # logcat and dmesg carry the same kernel line; the audit serial tells copies apart (within one boot)
  if (match($0, /audit\([0-9.]+:[0-9]+\)/)) { id = substr($0, RSTART, RLENGTH); sub(/.*:/, "", id); if (id in done) next; done[id] }
  if (!match($0, /denied +\{ [^}]* \}/)) next
  perms = substr($0, RSTART, RLENGTH); sub(/denied +\{ /, "", perms); sub(/ \}$/, "", perms)
  s = type(field("scontext")); t = type(field("tcontext")); c = field("tclass")
  if (s == "" || t == "" || c == "") next
  k = s SUBSEP t SUBSEP c
  n[k]++; total++
  split(perms, p, " "); for (i in p) if (!((k, p[i]) in seen)) { seen[k, p[i]]; P[k] = P[k] (P[k] ? " " : "") p[i] }
  if (!(k in ex)) {
    what = field("path"); if (what == "" && field("name") != "") what = "name=" field("name") "  dev=" field("dev") "  ino=" field("ino")
    if (what == "") what = field("property")
    if (what == "" && c ~ /^cap/) what = "capability " field("capability")
    ex[k] = "comm=" field("comm") (what != "" ? "  " what : "")
  }
  if (field("permissive") == "1") perm1[k] = 1
}
END {
  if (!total) { print "No SELinux denials found."; exit }
  generic = "^(sysfs|proc|device|vendor_file|system_file|unlabeled|default_prop|vendor_default_prop|tmpfs|rootfs|debugfs|system_data_file|vendor_data_file)$"
  # untrusted apps (all_untrusted_apps in private/app_neverallows.te) and shell; system_app, platform_app and
  # priv_app are ROM code that AOSP itself gives labels and rules, so they get the hints below
  apps = "^(untrusted_app.*|isolated_.*|ephemeral_app|sdk_sandbox.*|shell)$"
  printf "%d denials in %d groups (largest first; at most %d shown)\n\n", total, length(n), max
  m = 0; for (k in n) order[++m] = k
  for (i = 2; i <= m; i++) { v = order[i]; for (j = i - 1; j >= 1 && n[order[j]] < n[v]; j--) order[j + 1] = order[j]; order[j + 1] = v }
  for (i = 1; i <= m && i <= max; i++) {
    k = order[i]; split(k, a, SUBSEP); s = a[1]; t = a[2]; c = a[3]
    # an unlabeled property is fixed by its label, whichever domain reads it
    if (c == "file" && t ~ /^(vendor_)?default_prop$/)
      hint = "PROPERTY: reading a property that has no label of its own. The denial lacks its name: look for libc \"Access denied finding property\" in logcat. Label it in property_contexts, then get_prop(). For apps to read it, pick a type they may read, such as build_prop for a read-only build value"
    else if (s ~ apps)
      hint = "APP: an app domain; usually blocked by design. Fix the app or the service it calls; do not widen app domains"
    else if (c ~ /^cap/ && P[k] ~ /dac_(override|read_search)/)
      hint = "OWNER/MODE: the file owner or mode keeps this process out. Find the file from the error the process logs (\"Failed to write ...\"), stat it: a mode changed after boot points at whatever changed it. Else fix chown/chmod in the .rc, or the service user and groups; do not allow dac_*"
    else if (c == "property_service")
      hint = "PROPERTY: setting a property. Label it in property_contexts (set by a vendor process: vendor. name, vendor_ type, vendor policy; set by the ROM or a system app: system_*_prop in the system_ext policy of the ROM), then set_prop(). No allow rule works on default_prop: a neverallow forbids it"
    else if (c == "file" && t ~ /_prop$/)
      hint = "PROPERTY: reading a property. If intended, get_prop(" s ", " t ")"
    else if (t == "unlabeled")
      hint = "LABEL: the object has no label at all. Label it (genfs_contexts, file_contexts); do not allow unlabeled"
    else if (t ~ generic)
      hint = "LABEL: " t " is a default label. Give the object its own type in file_contexts or genfs_contexts, then allow that type"
    else
      hint = "ALLOW: if this access is intended, the narrowest rule; check it against the neverallows with m selinux_policy"
    printf "%6d  allow %s %s:%s { %s };%s\n        %s\n        %s\n", n[k], s, t, c, P[k], (k in perm1 ? "  (permissive)" : ""), ex[k], hint
  }
}'
