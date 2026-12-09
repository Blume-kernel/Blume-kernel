# Variants & Features

## Variants

| Variant | Source | Root | Extras |
|---------|--------|------|--------|
| Blume-KSU-Next | LineageOS SM8550 (5.15.227 LTS) | KernelSU-Next v3.4.2 + SUSFS v2.4.0 | BBG |
| Blume-Vanilla | LineageOS SM8550 (5.15.227 LTS) | Vanilla | — |

Each variant is built per model: **`dm1q`** (S23) · **`dm2q`** (S23+) · **`dm3q`** (S23 Ultra).

All variants include: **WildKernels optimization patches** · **BBRv3 TCP** · **BORE scheduler** · **NTSync** · **LRNG** · **LZ4 ZRAM** · **Thin LTO** · **Droidspaces support**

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
| Source | `LineageOS/android_kernel_samsung_sm8550` (`lineage-24.0`) |
| Base commit | `36ffdaa5a4e2` (5.15.220) + `android13-5.15-lts` diff to 5.15.227 |
| Config base | `dm1q_defconfig` · `dm2q_defconfig` · `dm3q_defconfig` |
| Platform fragment | `vendor/kalama_GKI.config` (only when falling back to `gki_defconfig`) |
| Device fragments | Pre-merged in the LineageOS device defconfigs |
| Toolchain | Neutron Clang (`06092026`) |
| LTO | Thin |
