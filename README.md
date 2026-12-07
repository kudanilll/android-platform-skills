# Android Platform Skills

Agent skills for Android platform development on AOSP: the build system, device bring-up, SELinux, the framework, the kernel, and flashing and debugging on real devices.

A skill is a folder with a `SKILL.md` file that tells a coding agent how to do one kind of task. The agent reads the short `SKILL.md` first and opens the files in `references/` only when the task needs them.

The skills work with any agent that reads the `SKILL.md` format, including Claude Code, Codex, OpenCode and GitHub Copilot.

The skills target current AOSP from [android.googlesource.com](https://android.googlesource.com) and are not tied to any one ROM. Notes on older releases or on ROMs built on AOSP, such as LineageOS, are marked as such.

## Skills

| Skill                                                                    | Use it for                                                                                                                                                                                                                                                              |
| ------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [aosp-build](skills/aosp-build/SKILL.md)                                 | Checking the build machine and phone, then syncing and building AOSP: branches, lunch targets and release configs, fast module testing with `adb sync`, Cuttlefish, and reading failed builds                                                                           |
| [aosp-device-bringup](skills/aosp-device-bringup/SKILL.md)               | Bringing up a phone that AOSP does not support: getting device, vendor and kernel trees from a GitHub search (LineageOS, other ROMs and OEM sources), from the connected phone and its firmware, or from links the user gives, and porting LineageOS trees to pure AOSP |
| [aosp-device-debugging](skills/aosp-device-debugging/SKILL.md)           | Finding why a build fails on a phone: bootloops, a phone stuck in fastboot, kernel panics, tombstones, ANRs, HALs that keep restarting and SELinux denials, with a read-only log collector and safe fastboot use                                                        |
| [aosp-sepolicy](skills/aosp-sepolicy/SKILL.md)                           | Writing and fixing SELinux policy for a device: grouping denials and choosing between a label, a file owner and an allow rule, placing policy in the right partition, and reading sepolicy build errors                                                                 |
| [aosp-kernel](skills/aosp-kernel/SKILL.md)                               | Building a GKI or legacy kernel for a ROM, a KASAN debug kernel, putting the kernel, DTB, DTBO and modules into the AOSP build, and testing it with a way back                                                                                                          |
| [aosp-product-customization](skills/aosp-product-customization/SKILL.md) | Android.bp, Android.mk and product makefiles: a ROM vendor directory, adding apps from source, Gradle or APKs, privileged apps, removing and replacing AOSP apps, overlays and choosing the partition                                                                   |

More are planned: framework changes.

## Layout

```
skills/
  <skill-name>/
    SKILL.md          # name, description, when to use, workflow
    references/       # longer topic files, loaded on demand
NOTICE                # sources and licenses of third-party material
```

## Installation

With the [skills CLI](https://skills.sh):

```bash
npx skills add kudanilll/android-platform-skills -g
```

Install one skill with `-s <skill-name>`. Update with `npx skills update`.

Or copy a skill folder by hand into your agent's skills directory, such as `~/.claude/skills/` for Claude Code or `~/.agents/skills/` for Codex and OpenCode.

## Safety

AOSP and kernel builds need a Linux machine with plenty of disk and memory, which is often not the machine the agent runs on. The skills tell the agent to check where it is before it builds, and to say which machine a command is meant for.

Commands that flash a device or change its bootloader state can brick it. Skills that cover them must say so, and must have the agent confirm the target device and partition before running anything.

## Recommended skills

These skills come from other projects and cover the general parts of platform work: the languages, security review, and the kernel. They go well with the skills in this repository. Install one with `npx skills add <owner>/<repo> -g -s <skill>`.

**Native code (HALs, native services, `system/core`)**

| Skill                                                                                          | Use it for                                     |
| ---------------------------------------------------------------------------------------------- | ---------------------------------------------- |
| [cpp-pro](https://skills.sh/jeffallan/claude-skills/cpp-pro)                                   | Modern C++ for native services and HALs        |
| [modern-cpp](https://skills.sh/trailofbits/skills/modern-cpp)                                  | Replacing unsafe C++ idioms with safer ones    |
| [cpp-coding-standards](https://skills.sh/affaan-m/everything-claude-code/cpp-coding-standards) | C++ Core Guidelines when writing and reviewing |
| [c-pro](https://skills.sh/sickn33/antigravity-awesome-skills/c-pro)                            | C in `system/core`, bootloaders and the kernel |
| [c-review](https://skills.sh/trailofbits/skills/c-review)                                      | Security review of C and C++ code              |
| [address-sanitizer](https://skills.sh/trailofbits/skills/address-sanitizer)                    | Finding memory bugs with ASan builds           |

**Framework, system apps and security**

| Skill                                                                                         | Use it for                                                       |
| --------------------------------------------------------------------------------------------- | ---------------------------------------------------------------- |
| [kotlin-specialist](https://skills.sh/jeffallan/claude-skills/kotlin-specialist)              | Kotlin in system apps and SystemUI                               |
| [jetpack-compose-performance](https://skills.sh/android/skills/jetpack-compose-performance)   | Smooth Compose UI in system apps                                 |
| [anr-audit-and-fix](https://skills.sh/android/skills/anr-audit-and-fix)                       | Finding and fixing ANRs                                          |
| [android-permissions-security](https://skills.sh/android/skills/android-permissions-security) | Permission checks in system apps and services                    |
| [android-intent-security](https://skills.sh/android/skills/android-intent-security)           | Exported components and intent redirection                       |
| [android-source-search](https://skills.sh/rcosteira79/android-skills/android-source-search)   | Reading AOSP source online when the full tree is not checked out |
| [differential-review](https://skills.sh/trailofbits/skills/differential-review)               | Security review of upstream merges and patches                   |
| [sharp-edges](https://skills.sh/trailofbits/skills/sharp-edges)                               | Spotting APIs and configs that are easy to misuse                |

**Kernel and low level**

| Skill                                                                                                             | Use it for                                    |
| ----------------------------------------------------------------------------------------------------------------- | --------------------------------------------- |
| [kernel-development-skills](https://skills.sh/UtsavBalar1231/kernel-development-skills/kernel-development-skills) | Building and debugging Android kernels        |
| [device-tree](https://skills.sh/mohitmishra786/low-level-dev-skills/device-tree)                                  | Editing `.dts` and `.dtsi` files              |
| [kernel-debugging](https://skills.sh/mohitmishra786/low-level-dev-skills/kernel-debugging)                        | Reading panics and oopses when a kernel fails |
| [clang](https://skills.sh/mohitmishra786/low-level-dev-skills/clang)                                              | The Clang/LLVM toolchain that AOSP uses       |
| [assembly-arm](https://skills.sh/mohitmishra786/low-level-dev-skills/assembly-arm)                                | Reading arm64 code in crashes and tombstones  |
| [linux-perf](https://skills.sh/mohitmishra786/low-level-dev-skills/linux-perf)                                    | CPU profiling on the device                   |
| [ebpf](https://skills.sh/mohitmishra786/low-level-dev-skills/ebpf)                                                | Tracing kernel and system behavior            |

## Writing a skill

- Write in English.
- Keep `SKILL.md` short: what the skill is for, when to use it, the workflow, and which reference file to read for which task.
- Keep the `SKILL.md` body under about 5,000 tokens and 500 lines, as the [Agent Skills specification](https://agentskills.io/specification) recommends. Agents load all of it whenever the skill triggers.
- Put long material in `references/`, one topic per file, linked straight from `SKILL.md`: agents may not follow a link inside a reference file. Say in `SKILL.md` when to read each one. Give a reference file over 100 lines a contents list at the top.
- Put work an agent would otherwise retype in `scripts/`. Agents run scripts instead of reading them, so a script costs no context. Name it in `SKILL.md` as `bash scripts/<name>.sh`.
- Test a skill before publishing it: give an agent a task without the skill, then with it, and fix what it still gets wrong.
- Write the `description` field in the frontmatter so an agent can tell from it alone when to load the skill.
- When you adapt material from another project, keep its license terms and add it to `NOTICE`.

## License

```license
Copyright (C) 2026-present  Achmad Daniel Syahputra

This program is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.
```

Material adapted from other projects keeps its original license. See `NOTICE`.
