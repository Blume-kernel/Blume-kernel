#!/usr/bin/env bash
# build-modules.sh - Build in-tree + out-of-tree SM8550/rtwo 6.18 modules and pack DLKM images + vendor_ramdisk modules.
set -euo pipefail

: "${KERNEL_SRC:?}"
: "${WORK_DIR:?}"
: "${CLANG_DIR:?}"

SRC_PARENT="$(dirname "$KERNEL_SRC")"
MODULES_SRC="${MODULES_SRC:-${SRC_PARENT}/android_kernel_motorola_sm8550-modules}"
COMMON_SRC="${COMMON_SRC:-${SRC_PARENT}/android_device_motorola_sm8550-common}"
KOUT="${WORK_DIR}/out/dist"
STAGE="${WORK_DIR}/out/modules_staging"
VRD_OUT="${KOUT}/vendor_ramdisk"

export PATH="${CLANG_DIR}/bin:$PATH"
export HOSTLDFLAGS="${HOSTLDFLAGS:--fuse-ld=lld}"

MKE2FS="$(command -v mke2fs || echo /usr/sbin/mke2fs)"
DEBUGFS="$(command -v debugfs || echo /usr/sbin/debugfs)"
DEPMOD="$(command -v depmod || echo "busybox depmod")"

for d in "$KERNEL_SRC" "$KOUT" "$MODULES_SRC" "$COMMON_SRC"; do
  [ -d "$d" ] || { echo "[ERROR] Directory not found: $d" >&2; exit 1; }
done
# Some out-of-tree Kbuild files (e.g. dataipa) reference ../sm8550-modules directly.
ln -sfn "$MODULES_SRC" "${SRC_PARENT}/sm8550-modules"
for f in "$COMMON_SRC/modules.load.vendor_boot" "$COMMON_SRC/modules.load.recovery" "$COMMON_SRC/modules.load"; do
  [ -f "$f" ] || { echo "[ERROR] Module list not found: $f" >&2; exit 1; }
done
[ -x "$MKE2FS" ] || { echo "[ERROR] mke2fs not found: $MKE2FS" >&2; exit 1; }
[ -x "$DEBUGFS" ] || { echo "[ERROR] debugfs not found: $DEBUGFS" >&2; exit 1; }

if command -v ccache &>/dev/null; then _CC="ccache clang"; else _CC="clang"; fi

RPATH="../$(basename "$MODULES_SRC")"
EXTRA_MODULES="${EXTRA_MODULES:-pinctrl-spmi-gpio.ko pinctrl-spmi-mpp.ko reboot-mode.ko qcom-pon.ko pm8941-pwrkey.ko eud.ko phy-qcom-eusb2-repeater.ko phy-snps-eusb2.ko phy-qcom-qmp-combo.ko phy-qcom-qmp-usb.ko phy-qcom-qmp-usbc.ko dwc3_kalama.ko pstore_zone.ko pstore_blk.ko}"

rm -rf "$STAGE" "$VRD_OUT"
mkdir -p "$STAGE" "$VRD_OUT/lib/modules"

echo "=== [1/6] Installing in-tree kernel modules ==="
make -C "$KERNEL_SRC" O="$KOUT" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
  CC="$_CC" HOSTLDFLAGS="$HOSTLDFLAGS" \
  INSTALL_MOD_PATH="$STAGE" INSTALL_MOD_STRIP=1 \
  modules_install

EXT_MODULES=(
  qcom/soc
  qcom/standalone/eusb2
  qcom/standalone/panel_regulator
  qcom/standalone/tmecom
  qcom/standalone/ice
  qcom/standalone/soc_usb
  qcom/standalone/drm_dp
  qcom/standalone/geni
  qcom/standalone/ufs
  qcom/standalone/dwc3
  qcom/soc/sound_usb_qcom
  qcom/soc/usb_gadget_function
  qcom/opensource/pmic-haptics
  qcom/opensource/mmrm-driver
  qcom/opensource/mm-drivers/hw_fence
  qcom/opensource/mm-drivers/msm_ext_display
  qcom/opensource/mm-drivers/sync_fence
  qcom/opensource/audio-kernel
  qcom/opensource/camera-kernel
  qcom/opensource/dataipa/drivers/platform/msm
  qcom/opensource/datarmnet/core
  qcom/opensource/datarmnet-ext/aps
  qcom/opensource/datarmnet-ext/offload
  qcom/opensource/datarmnet-ext/shs
  qcom/opensource/datarmnet-ext/perf
  qcom/opensource/datarmnet-ext/perf_tether
  qcom/opensource/datarmnet-ext/sch
  qcom/opensource/datarmnet-ext/wlan
  qcom/opensource/securemsm-kernel
  qcom/opensource/display-drivers/msm
  qcom/opensource/eva-kernel
  qcom/opensource/video-driver
  qcom/opensource/graphics-kernel
  qcom/opensource/wlan/platform
  qcom/opensource/wlan/qcacld-3.0/.kiwi_v2
  qcom/opensource/bt-kernel
  nxp/opensource/driver
  motorola/drivers/mmi_annotate
  motorola/drivers/mmi_info
  motorola/drivers/power/bm_adsp_ulog
  motorola/drivers/power/mmi_charger
  motorola/drivers/power/qti_glink_charger
  motorola/drivers/power/qpnp_adaptive_charge
  motorola/drivers/misc/utag
  motorola/drivers/mmi_relay
  motorola/drivers/power/mmi_lpd_mitigate
  motorola/drivers/misc/mmi_sys_temp
  motorola/drivers/power/wakeup_sources
  motorola/drivers/regulator/wl2868c
  motorola/drivers/sensors
  motorola/drivers/misc/sx937x_multi
  motorola/drivers/input/touchscreen/touchscreen_mmi
  motorola/drivers/input/touchscreen/goodix_berlin_mmi
  motorola/drivers/input/misc/goodix_fod_mmi
)

TOTAL="${#EXT_MODULES[@]}"
IDX=0

echo "=== [2/6] Building and installing $TOTAL external module groups ==="
for mod in "${EXT_MODULES[@]}"; do
  IDX=$((IDX + 1))
  echo "--- [$IDX/$TOTAL] $mod ---"
  make -C "$MODULES_SRC/$mod" \
    M="$RPATH/$mod" \
    KERNEL_SRC="$KERNEL_SRC" \
    OUT_DIR="$KOUT" \
    O="$KOUT" \
    ARCH=arm64 \
    LLVM=1 \
    LLVM_IAS=1 \
    HOSTLDFLAGS="$HOSTLDFLAGS" \
    CFLAGS_MODULE="-gz=none" \
    -j"$(nproc)"
  make -C "$MODULES_SRC/$mod" \
    M="$RPATH/$mod" \
    KERNEL_SRC="$KERNEL_SRC" \
    OUT_DIR="$KOUT" \
    O="$KOUT" \
    ARCH=arm64 \
    LLVM=1 \
    LLVM_IAS=1 \
    HOSTLDFLAGS="$HOSTLDFLAGS" \
    CFLAGS_MODULE="-gz=none" \
    INSTALL_MOD_PATH="$STAGE" \
    INSTALL_MOD_STRIP=1 \
    KERNEL_UAPI_HEADERS_DIR="$KOUT" \
    modules_install
done

KREL="$(cat "$KOUT/include/config/kernel.release")"
MODDIR="$STAGE/lib/modules/$KREL"
KO_COUNT="$(find "$MODDIR" -type f -name '*.ko' | wc -l)"
echo "=== [3/6] Running depmod for $KREL ($KO_COUNT .ko modules) ==="
$DEPMOD -b "$STAGE" "$KREL" 2>&1 | head -20 || true
[ -f "$MODDIR/modules.dep" ] || { echo "[ERROR] depmod failed for staging" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "=== [4/6] Staging vendor_ramdisk/lib/modules ==="
# Non-empty modules.blocklist is required by Qualcomm vendor_modprobe.sh:
# an empty file makes blocklist_expr empty, causing `grep -w -v` to return
# zero modules and abort with "modprobe: No modules given."
cat > "$WORK/modules.blocklist" <<'EOF'
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (c) 2020, The Linux Foundation. All rights reserved.
blocklist 8250_of
blocklist adc-tm
blocklist atomic64_test
blocklist can-bcm
blocklist can-gw
blocklist can-raw
blocklist dummy-cpufreq
blocklist dummy_hcd
blocklist e4000
blocklist failover
blocklist fc0011
blocklist fc0012
blocklist fc0013
blocklist fc2580
blocklist it913x
blocklist kheaders
blocklist lkdtm
blocklist llcc_perfmon
blocklist locktorture
blocklist m88rs6000t
blocklist max2165
blocklist mc44s803
blocklist mmrm_test_module
blocklist msi001
blocklist mt2060
blocklist mt2063
blocklist mt20xx
blocklist mt2131
blocklist mt2266
blocklist mxl301rf
blocklist net_failover
blocklist qm1d1b0004
blocklist qm1d1c0042
blocklist qt1010
blocklist r820t
blocklist rcutorture
blocklist rtc-test
blocklist si2157
blocklist tda18212
blocklist tda18218
blocklist tda18250
blocklist tda18271
blocklist tda827x
blocklist tda8290
blocklist tda9887
blocklist tea5761
blocklist tea5767
blocklist test_user_copy
blocklist torture
blocklist tua9001
blocklist tuner-simple
blocklist tuner-types
blocklist tuner-xc2028
blocklist vmw_vsock_virtio_transport
blocklist vmw_vsock_virtio_transport_common
blocklist vsock
blocklist vsock_diag
blocklist xc4000
blocklist xc5000
blocklist limits_stat
blocklist limits_stress
blocklist kunit
blocklist ledtrig-sol
EOF

python3 - "$MODDIR" "$COMMON_SRC/modules.load.vendor_boot" "$COMMON_SRC/modules.load.recovery" "$EXTRA_MODULES" "$WORK" "$KREL" "$DEPMOD" "$VRD_OUT/lib/modules" <<'EOF'
import os, shutil, subprocess, sys

moddir, vb_list, rec_list, extra_str, work, krel, depmod, vb_mod_out = sys.argv[1:9]

paths = {}
deps = {}
for line in open(os.path.join(moddir, "modules.dep")):
    if ":" not in line:
        continue
    p, ds = line.split(":", 1)
    p = p.strip()
    paths[os.path.basename(p)] = p
    deps[p] = [d.strip() for d in ds.split() if d.strip()]

dt_suppliers = {
    'gcc-kalama.ko': ['clk-rpmh.ko', 'rpmh-regulator.ko'],
    'camcc-kalama.ko': ['clk-rpmh.ko', 'rpmh-regulator.ko', 'gcc-kalama.ko'],
    'dispcc-kalama.ko': ['clk-rpmh.ko', 'rpmh-regulator.ko', 'gcc-kalama.ko'],
    'videocc-kalama.ko': ['clk-rpmh.ko', 'rpmh-regulator.ko', 'gcc-kalama.ko'],
    'tcsrcc-kalama.ko': ['clk-rpmh.ko', 'rpmh-regulator.ko', 'gcc-kalama.ko'],
    'ufshcd_kalama.ko': [
        'arm_smmu.ko', 'phy-qcom-ufs.ko', 'phy-qcom-ufs-qmp-v4-kalama.ko',
        'rpmh-regulator.ko', 'gdsc-regulator.ko', 'gcc-kalama.ko',
        'pinctrl-kalama.ko', 'qnoc-sm8550.ko', 'qcom_ice.ko', 'tmecom-intf.ko',
    ],
    'dwc3_kalama.ko': [
        'arm_smmu.ko', 'spmi-pmic-arb.ko', 'qcom-spmi-pmic.ko',
        'pinctrl-spmi-gpio.ko', 'phy-qcom-eusb2-repeater.ko',
        'phy-snps-eusb2.ko', 'phy-qcom-qmp-combo.ko', 'eud.ko',
        'gcc-kalama.ko', 'tcsrcc-kalama.ko', 'gdsc-regulator.ko', 'qnoc-sm8550.ko',
    ],
    'phy-snps-eusb2.ko': [
        'spmi-pmic-arb.ko', 'qcom-spmi-pmic.ko', 'pinctrl-spmi-gpio.ko',
        'phy-qcom-eusb2-repeater.ko', 'rpmh-regulator.ko', 'gcc-kalama.ko', 'tcsrcc-kalama.ko',
    ],
    'phy-qcom-eusb2-repeater.ko': [
        'spmi-pmic-arb.ko', 'qcom-spmi-pmic.ko', 'pinctrl-spmi-gpio.ko', 'rpmh-regulator.ko',
    ],
    'phy-qcom-ufs-qmp-v4-kalama.ko': [
        'phy-qcom-ufs.ko', 'rpmh-regulator.ko', 'gdsc-regulator.ko', 'gcc-kalama.ko', 'tcsrcc-kalama.ko',
    ],
    'pinctrl-spmi-gpio.ko': ['spmi-pmic-arb.ko', 'qcom-spmi-pmic.ko'],
    'pinctrl-spmi-mpp.ko': ['spmi-pmic-arb.ko', 'qcom-spmi-pmic.ko'],
    'qcom-pon.ko': ['spmi-pmic-arb.ko', 'qcom-spmi-pmic.ko', 'reboot-mode.ko'],
    'pm8941-pwrkey.ko': ['spmi-pmic-arb.ko', 'qcom-spmi-pmic.ko', 'qcom-pon.ko'],
    'pstore_blk.ko': ['ufshcd_kalama.ko', 'pstore_zone.ko'],
}

def resolve(wanted):
    order, seen, temp = [], set(), set()
    def visit(p):
        if p in seen:
            return
        if p in temp:
            raise SystemExit(f"ERROR: dependency cycle at {p}")
        temp.add(p)
        base = os.path.basename(p)
        for sup in dt_suppliers.get(base, []):
            if sup in paths:
                visit(paths[sup])
        for d in deps.get(p, []):
            visit(d)
        temp.remove(p)
        seen.add(p)
        order.append(p)
    missing = []
    for m in wanted:
        b = os.path.basename(m)
        if b not in paths:
            missing.append(b)
        else:
            visit(paths[b])
    if missing:
        print("WARN: missing modules skipped:", " ".join(missing), file=sys.stderr)
    return order

vb_wanted = [l.strip() for l in open(vb_list) if l.strip().endswith(".ko")]
for e in extra_str.split():
    if e not in vb_wanted:
        vb_wanted.append(e)
rec_wanted = [l.strip() for l in open(rec_list) if l.strip().endswith(".ko")]

vb_order = resolve(vb_wanted)
rec_order = resolve(rec_wanted)

dep_stage = os.path.join(work, "vb_dep_stage")
dep_kdir = os.path.join(dep_stage, "lib", "modules", krel)
os.makedirs(dep_kdir, exist_ok=True)
os.makedirs(vb_mod_out, exist_ok=True)

union_seen = {}
for p in vb_order + rec_order:
    b = os.path.basename(p)
    if b not in union_seen:
        union_seen[b] = p
        shutil.copy2(os.path.join(moddir, p), os.path.join(vb_mod_out, b))
        shutil.copy2(os.path.join(moddir, p), os.path.join(dep_kdir, b))

subprocess.run(depmod.split() + ["-b", dep_stage, krel], check=True)

with open(os.path.join(vb_mod_out, "modules.dep"), "w") as out_f:
    for line in open(os.path.join(dep_kdir, "modules.dep")):
        if ":" not in line:
            continue
        lhs, rhs = line.split(":", 1)
        lhs_b = f"/lib/modules/{os.path.basename(lhs.strip())}"
        rhs_b = [f"/lib/modules/{os.path.basename(x.strip())}" for x in rhs.split() if x.strip()]
        if rhs_b:
            out_f.write(f"{lhs_b}: {' '.join(rhs_b)}\n")
        else:
            out_f.write(f"{lhs_b}:\n")

for meta in ("modules.alias", "modules.softdep"):
    src_m = os.path.join(dep_kdir, meta)
    dst_m = os.path.join(vb_mod_out, meta)
    if os.path.exists(src_m):
        shutil.copy2(src_m, dst_m)
    else:
        open(dst_m, "w").close()

with open(os.path.join(vb_mod_out, "modules.load"), "w") as f:
    for p in vb_order:
        f.write(os.path.basename(p)[:-3] + "\n")
with open(os.path.join(vb_mod_out, "modules.load.recovery"), "w") as f:
    for p in rec_order:
        f.write(os.path.basename(p) + "\n")

open(os.path.join(vb_mod_out, "modules.blocklist"), "w").close()
print(f"  vendor_ramdisk union: {len(union_seen)} .ko ({len(vb_order)} vendor_boot + {len(rec_order)} recovery)")
EOF

cp -f "$WORK/modules.blocklist" "$VRD_OUT/lib/modules/modules.blocklist"

echo "=== [5/6] Packing vendor_dlkm.img (ext4, 88 MiB, SELinux xattrs) ==="
VDLKM_ROOT="$WORK/vdlkm_root"
mkdir -p "$VDLKM_ROOT/etc" "$VDLKM_ROOT/lib/modules"
cat > "$VDLKM_ROOT/etc/build.prop" <<EOF
ro.product.vendor_dlkm.brand=motorola
ro.product.vendor_dlkm.device=rtwo
ro.product.vendor_dlkm.manufacturer=motorola
ro.product.vendor_dlkm.model=motorola edge 40 pro
ro.product.vendor_dlkm.name=rtwo
ro.vendor_dlkm.build.date=Mon Dec  7 13:25:42 UTC 2026
ro.vendor_dlkm.build.date.utc=1796649942
ro.vendor_dlkm.build.fingerprint=motorola/rtwo_g/rtwo:16/W1TRS36H.56-13-1-3/cb3b97-65907:user/release-keys
ro.vendor_dlkm.build.id=CP2A.260605.016
ro.vendor_dlkm.build.tags=release-keys
ro.vendor_dlkm.build.type=user
ro.vendor_dlkm.build.version.incremental=3
ro.vendor_dlkm.build.version.release=17
ro.vendor_dlkm.build.version.release_or_codename=17
ro.vendor_dlkm.build.version.sdk=37
ro.vendor_dlkm.build.version.sdk_full=37.0
EOF

python3 - "$MODDIR" "$COMMON_SRC/modules.load" "$VDLKM_ROOT/lib/modules" "$WORK" "$KREL" "$DEPMOD" <<'EOF'
import os, shutil, subprocess, sys

moddir, vdlkm_list, out_mods, work, krel, depmod = sys.argv[1:7]
exclude = {"zram.ko", "zsmalloc.ko", "tipc.ko"}

dep_stage = os.path.join(work, "vdlkm_dep_stage")
dep_kdir = os.path.join(dep_stage, "lib", "modules", krel)
os.makedirs(dep_kdir, exist_ok=True)

copied = {}
for root, _, files in os.walk(moddir):
    for fn in sorted(files):
        if not fn.endswith(".ko") or fn in exclude:
            continue
        if fn in copied:
            raise SystemExit(f"ERROR: duplicate .ko basename {fn}: {copied[fn]} vs {os.path.join(root, fn)}")
        src = os.path.join(root, fn)
        copied[fn] = src
        shutil.copy2(src, os.path.join(out_mods, fn))
        shutil.copy2(src, os.path.join(dep_kdir, fn))

subprocess.run(depmod.split() + ["-b", dep_stage, krel], check=True)

deps = {}
for line in open(os.path.join(dep_kdir, "modules.dep")):
    if ":" not in line:
        continue
    lhs, rhs = line.split(":", 1)
    b = os.path.basename(lhs.strip())
    deps[b] = [os.path.basename(x.strip()) for x in rhs.split() if x.strip()]

with open(os.path.join(out_mods, "modules.dep"), "w") as f:
    for b in sorted(deps):
        lhs_p = f"/vendor_dlkm/lib/modules/{b}"
        if deps[b]:
            rhs_p = " ".join(f"/vendor_dlkm/lib/modules/{x}" for x in deps[b])
            f.write(f"{lhs_p}: {rhs_p}\n")
        else:
            f.write(f"{lhs_p}:\n")

for meta in ("modules.alias", "modules.softdep"):
    src_m = os.path.join(dep_kdir, meta)
    dst_m = os.path.join(out_mods, meta)
    if os.path.exists(src_m):
        shutil.copy2(src_m, dst_m)
    else:
        open(dst_m, "w").close()

order, seen, temp = [], set(), set()
def visit(b):
    if b in seen or b not in copied:
        return
    if b in temp:
        raise SystemExit(f"ERROR: dependency cycle at {b}")
    temp.add(b)
    for d in deps.get(b, []):
        visit(d)
    temp.remove(b)
    seen.add(b)
    order.append(b)

wanted = [l.strip() for l in open(vdlkm_list) if l.strip().endswith(".ko")]
for w in wanted:
    visit(os.path.basename(w))

with open(os.path.join(out_mods, "modules.load"), "w") as f:
    for b in order:
        f.write(b[:-3] + "\n")

open(os.path.join(out_mods, "modules.blocklist"), "w").close()
print(f"  vendor_dlkm: {len(copied)} .ko flattened, {len(order)} entries in modules.load")
EOF

cp -f "$WORK/modules.blocklist" "$VDLKM_ROOT/lib/modules/modules.blocklist"

find "$VDLKM_ROOT" -type d -exec chmod 0755 {} +
find "$VDLKM_ROOT" -type f -exec chmod 0644 {} +

VDLKM_IMG="$KOUT/vendor_dlkm.img"
rm -f "$VDLKM_IMG"
fakeroot "$MKE2FS" -q -t ext4 -b 4096 -L vendor_dlkm -O ^has_journal -d "$VDLKM_ROOT" "$VDLKM_IMG" 88M

printf 'u:object_r:vendor_file:s0\0' > "$WORK/ctx_vendor_file"
printf 'u:object_r:vendor_configs_file:s0\0' > "$WORK/ctx_vendor_configs"
{
  echo "ea_set -f $WORK/ctx_vendor_file / security.selinux"
  echo "ea_set -f $WORK/ctx_vendor_file /lost+found security.selinux"
  echo "ea_set -f $WORK/ctx_vendor_file /lib security.selinux"
  echo "ea_set -f $WORK/ctx_vendor_file /lib/modules security.selinux"
  echo "ea_set -f $WORK/ctx_vendor_configs /etc security.selinux"
  echo "ea_set -f $WORK/ctx_vendor_configs /etc/build.prop security.selinux"
  for f in "$VDLKM_ROOT/lib/modules"/*; do
    b="$(basename "$f")"
    echo "ea_set -f $WORK/ctx_vendor_file /lib/modules/$b security.selinux"
  done
} > "$WORK/vdlkm_ea.cmds"
"$DEBUGFS" -w -f "$WORK/vdlkm_ea.cmds" "$VDLKM_IMG" >/dev/null 2>&1

echo "=== [6/6] Packing system_dlkm.img (ext4, 4 MiB, SELinux xattrs) ==="
SDLKM_SUBDIR="android17-6.18"
SDLKM_ROOT="$WORK/sdlkm_root"
SDLKM_DEP_STAGE="$WORK/sdlkm_dep_stage"
mkdir -p "$SDLKM_ROOT/etc" "$SDLKM_ROOT/lib/modules/$SDLKM_SUBDIR" "$SDLKM_DEP_STAGE/lib/modules/$KREL"
cat > "$SDLKM_ROOT/etc/build.prop" <<EOF
ro.system_dlkm.build.fingerprint=motorola/rtwo/rtwo:17/blume/6.18:user/release-keys
EOF
: > "$SDLKM_ROOT/etc/fs_config_dirs"
: > "$SDLKM_ROOT/etc/fs_config_files"
: > "$SDLKM_ROOT/lib/modules/modules.blocklist"

for m in zsmalloc.ko zram.ko tipc.ko; do
  src="$(find "$MODDIR" -type f -name "$m" | head -n 1)"
  [ -n "$src" ] || { echo "[ERROR] missing $m in staging" >&2; exit 1; }
  cp -f "$src" "$SDLKM_ROOT/lib/modules/$SDLKM_SUBDIR/$m"
  cp -f "$src" "$SDLKM_DEP_STAGE/lib/modules/$KREL/$m"
done
$DEPMOD -b "$SDLKM_DEP_STAGE" "$KREL" 2>&1 | head -20 || true
for meta in modules.alias modules.softdep; do
  if [ -f "$SDLKM_DEP_STAGE/lib/modules/$KREL/$meta" ]; then
    cp -f "$SDLKM_DEP_STAGE/lib/modules/$KREL/$meta" "$SDLKM_ROOT/lib/modules/$SDLKM_SUBDIR/$meta"
  else
    : > "$SDLKM_ROOT/lib/modules/$SDLKM_SUBDIR/$meta"
  fi
done
cat > "$SDLKM_ROOT/lib/modules/$SDLKM_SUBDIR/modules.dep" <<EOF
/system_dlkm/lib/modules/$SDLKM_SUBDIR/zsmalloc.ko:
/system_dlkm/lib/modules/$SDLKM_SUBDIR/zram.ko: /system_dlkm/lib/modules/$SDLKM_SUBDIR/zsmalloc.ko
/system_dlkm/lib/modules/$SDLKM_SUBDIR/tipc.ko:
EOF
printf 'zsmalloc\nzram\ntipc\n' > "$SDLKM_ROOT/lib/modules/$SDLKM_SUBDIR/modules.load"
find "$SDLKM_ROOT" -type d -exec chmod 0755 {} +
find "$SDLKM_ROOT" -type f -exec chmod 0644 {} +

SDLKM_IMG="$KOUT/system_dlkm.img"
rm -f "$SDLKM_IMG"
fakeroot "$MKE2FS" -q -t ext4 -b 4096 -L system_dlkm -O ^has_journal -d "$SDLKM_ROOT" "$SDLKM_IMG" 4M

printf 'u:object_r:system_dlkm_file:s0\0' > "$WORK/ctx_system_dlkm"
{
  echo "ea_set -f $WORK/ctx_system_dlkm / security.selinux"
  echo "ea_set -f $WORK/ctx_system_dlkm /lost+found security.selinux"
  echo "ea_set -f $WORK/ctx_system_dlkm /etc security.selinux"
  echo "ea_set -f $WORK/ctx_system_dlkm /lib security.selinux"
  echo "ea_set -f $WORK/ctx_system_dlkm /lib/modules security.selinux"
  echo "ea_set -f $WORK/ctx_system_dlkm /lib/modules/$SDLKM_SUBDIR security.selinux"
  for f in "$SDLKM_ROOT/etc"/*; do
    echo "ea_set -f $WORK/ctx_system_dlkm /etc/$(basename "$f") security.selinux"
  done
  echo "ea_set -f $WORK/ctx_system_dlkm /lib/modules/modules.blocklist security.selinux"
  for f in "$SDLKM_ROOT/lib/modules/$SDLKM_SUBDIR"/*; do
    echo "ea_set -f $WORK/ctx_system_dlkm /lib/modules/$SDLKM_SUBDIR/$(basename "$f") security.selinux"
  done
} > "$WORK/sdlkm_ea.cmds"
"$DEBUGFS" -w -f "$WORK/sdlkm_ea.cmds" "$SDLKM_IMG" >/dev/null 2>&1

echo "=== Verifying DLKM images and SELinux labels ==="
"$DEBUGFS" -R "ea_list /etc/build.prop" "$VDLKM_IMG" 2>/dev/null | grep security.selinux
"$DEBUGFS" -R "ea_list /lib/modules/msm_drm.ko" "$VDLKM_IMG" 2>/dev/null | grep security.selinux
"$DEBUGFS" -R "ea_list /lib/modules/$SDLKM_SUBDIR/zram.ko" "$SDLKM_IMG" 2>/dev/null | grep security.selinux
ls -lh "$VDLKM_IMG" "$SDLKM_IMG"
echo "[OK] DLKM images and vendor_ramdisk modules ready for $KREL"
