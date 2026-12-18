# Blume-kernel

Automated kernel builder for **Motorola Edge 40 Pro (rtwo)** — SM8550 / Snapdragon 8 Gen 2, Linux 5.15 (LineageOS).

> [!WARNING]
> Personal project. Flash at your own risk.

## Quick Start

1. Download ZIP from [Releases](../../releases)
2. Flash via OrangeFox / TWRP
3. Reboot

> Using Magisk? Re-patch boot image after flashing.

## Docs

- [Variants & Features](docs/variants.md)
- [Setup / CI](docs/setup.md)
- [Installation](docs/installation.md)
- [About](docs/about.md)
- [Credits](docs/credits.md)

## LTS updates

`scripts/apply-lts-update.sh` applies the Google `android13-5.15-lts` delta on top of the Moto source.

- `sources/source-pins.json` → `lts_target_sublevel` (e.g. `v5.15.227`) and `gki_lts_commit`
  (the exact `Merge 5.15.N into android13-5.15-lts` commit; `check-sources.sh` pins it automatically).
- The base commit is auto-resolved from the Moto `Makefile` sublevel.
- Conflicting file diffs fail the build (`LTS_STRICT=1`) and are uploaded as the
  `lts-conflicts-*` artifact; `SUBLEVEL` is only bumped when everything applied.
