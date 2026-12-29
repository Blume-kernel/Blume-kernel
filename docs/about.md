# About

**Blume-kernel** is an automated kernel project for the Motorola Edge 40 Pro (rtwo) — Snapdragon 8 Gen 2 / SM8550.

The project is based on the original rtwo build system and is maintained by **joao-lisa**.

---

## Why

Stock kernels are fine. Custom kernels are fun. Automated builds are better.

The build system focuses on reproducible CI builds, GKI compatibility and KernelSU-Next integration.

---

## Stack

- Kernel: Motorola `SM8550` (`ctOS-rtwo/android_kernel_motorola_sm8550` branch `6.18`, `android17-6.18-lts` 6.18.67+)
- Root: KernelSU-Next v3.4.2 / Vanilla
- SUSFS v2.4.0 for filesystem spoofing
- Extras: Droidspaces, NTSync (native), TCP BBR, MGLRU, LZ4 ZRAM, Thin LTO
- CI/CD: GitHub Actions — fully automated build, package, release, notify
- Built with GitHub Actions and the Android kernel toolchain.

---

## Support

You assume all risk by flashing this kernel.

Before asking for help, check [installation troubleshooting](installation.md) first and attach the relevant build log.

Use the repository issues for build and installation reports.

---

## Contact

- GitHub: [joao-lisa/Blume-kernel](https://github.com/joao-lisa/Blume-kernel)
