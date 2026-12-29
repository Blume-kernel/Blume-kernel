# Variants & Features

## Variants

| Variant | Source | Root | Extras |
|---------|--------|------|--------|
| Blume-KSU-Next | ctOS-rtwo SM8550 (6.18.67+ LTS) | KernelSU-Next (kprobes; SUSFS auto-enabled when 6.18 branch lands) | — |
| Blume-Vanilla | ctOS-rtwo SM8550 (6.18.67+ LTS) | Vanilla | — |

All variants include: **WildKernels 6.18 patches** · **TCP BBR** · **WALT scheduler** · **NTSync** · **MGLRU** · **LZ4 ZRAM** · **Thin LTO** · **Droidspaces support**

---

## Droidspaces Support

This kernel ships with [Droidspaces](https://github.com/ravindu644/Droidspaces-OSS) container support.

Enabled configs: `SYSVIPC` · `IPC_NS` · `PID_NS` · `POSIX_MQUEUE` · `DEVTMPFS` · `BINFMT_MISC` · Netfilter extras

kABI fix applied for GKI < 6.12 to prevent vendor module crashes on boot.

> **SuSFS users:** disable **"HIDE SUS MOUNTS FOR ALL PROCESSES"** in SuSFS4KSU settings, otherwise containers will fail to start.

---

## Build Details

| | Blume-kernel |
|--|---------------------|
| Source | `ctOS-rtwo/android_kernel_motorola_sm8550` |
| Base commit | `9daa0e4bb7f9` (`ctOS-rtwo/android_kernel_motorola_sm8550` branch `6.18`) |
| Config base | `gki_defconfig` |
| Platform fragment | `vendor/kalama_GKI.config` (if present) |
| Device fragments | `moto-kalama.config` · `moto-kalama-gki.config` · `moto-kalama-rtwo.config` |
| Toolchain | Neutron Clang (`06092026`) |
| LTO | Thin |
