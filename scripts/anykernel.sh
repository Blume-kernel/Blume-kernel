#!/usr/bin/env bash

properties() { '
kernel.string=Blume-kernel | rtwo | SM8550
do.devicecheck=0
do.modules=0
do.systemless=1
do.cleanup=1
do.cleanuponabort=0
device.name1=rtwo
supported.versions=13-17
supported.patchlevels=
supported.vendorpatchlevels=
'; }

boot_attributes() {
  if [ -d "$RAMDISK" ] && [ "$(ls -A "$RAMDISK" 2>/dev/null)" ]; then
    set_perm_recursive 0 0 755 644 "$RAMDISK"/*
    [ -e "$RAMDISK/init" ] && set_perm_recursive 0 0 750 750 "$RAMDISK"/init*
    [ -d "$RAMDISK/sbin" ] && set_perm_recursive 0 0 750 750 "$RAMDISK/sbin"
  fi
}

BLOCK=boot
IS_SLOT_DEVICE=auto
RAMDISK_COMPRESSION=auto
PATCH_VBMETA_FLAG=auto

. tools/ak3-core.sh

print_banner() {
  ui_print '[INFO] ========================================='
  ui_print '[INFO]       ____  _'
  ui_print '[INFO]      | __ )| |_   _ _  _   ___'
  ui_print "[INFO]      |  _ \| | | | | '_ \` _ \ / _ \\"
  ui_print '[INFO]      | |_) | | |_| | | | | | |  __/'
  ui_print '[INFO]      |____/|_|\__,_|_| |_| |_|\___|'
  ui_print '[INFO]                 KERNEL'
  ui_print '[INFO] ========================================='
  ui_print '[INFO]  Device   : Motorola Edge 40 Pro (rtwo)'
  ui_print '[INFO]  Platform : Snapdragon 8 Gen 2 (SM8550)'
  ui_print '[INFO]  Kernel   : Linux 6.18 (ACK)'
  ui_print '[INFO] ========================================='
}

HAS_KSU=0
HAS_VANILLA=0
HAS_SINGLE=0
[ -f "$AKHOME/Image.blume.ksu" ] && HAS_KSU=1
[ -f "$AKHOME/Image.blume.vanilla" ] && HAS_VANILLA=1
[ -f "$AKHOME/Image" ] && HAS_SINGLE=1
TOTAL=$((HAS_KSU + HAS_VANILLA))
SELECTED_IMAGE=""
SELECTED_TAG=""

flush_keys() { sleep 0.15; }

print_banner

if [ "$TOTAL" -gt 1 ]; then
  ui_print " "
  ui_print "  +------------------------------+"
  ui_print "  | SELECT A VARIANT             |"
  ui_print "  | VOL+ NEXT  |  VOL- INSTALL   |"
  ui_print "  +------------------------------+"
  OPTION=1

  print_menu() {
    ui_print " "
    I=0
    [ "$HAS_VANILLA" = "1" ] && { I=$((I+1)); [ "$OPTION" = "$I" ] && ui_print "  > VANILLA" || ui_print "    VANILLA"; }
    [ "$HAS_KSU" = "1" ] && { I=$((I+1)); [ "$OPTION" = "$I" ] && ui_print "  > KSU-NEXT" || ui_print "    KSU-NEXT"; }
  }

  print_menu
  flush_keys
  while true; do
    input=$(getevent -qlc 1 2>/dev/null)
    case "$input" in
      *KEY_VOLUMEUP*DOWN*)
        OPTION=$((OPTION % TOTAL + 1))
        print_menu
        flush_keys
        ;;
      *KEY_VOLUMEDOWN*DOWN*)
        flush_keys
        break
        ;;
    esac
  done

  I=0
  [ "$HAS_VANILLA" = "1" ] && { I=$((I+1)); [ "$OPTION" = "$I" ] && { SELECTED_IMAGE="Image.blume.vanilla"; SELECTED_TAG="blume.vanilla"; ui_print "  INSTALLING VANILLA"; }; }
  [ "$HAS_KSU" = "1" ] && { I=$((I+1)); [ "$OPTION" = "$I" ] && { SELECTED_IMAGE="Image.blume.ksu"; SELECTED_TAG="blume.ksu"; ui_print "  INSTALLING KSU-NEXT"; }; }
elif [ "$HAS_VANILLA" = "1" ]; then
  SELECTED_IMAGE="Image.blume.vanilla"
  SELECTED_TAG="blume.vanilla"
  ui_print "  INSTALLING VANILLA"
elif [ "$HAS_KSU" = "1" ]; then
  SELECTED_IMAGE="Image.blume.ksu"
  SELECTED_TAG="blume.ksu"
  ui_print "  INSTALLING KSU-NEXT"
elif [ "$HAS_SINGLE" = "1" ]; then
  SELECTED_IMAGE="Image"
  ui_print "  INSTALLING CURRENT VARIANT"
fi

[ -n "$SELECTED_IMAGE" ] || abort "No kernel image found"
[ "$SELECTED_IMAGE" = "Image" ] || mv "$AKHOME/$SELECTED_IMAGE" "$AKHOME/Image"

if [ -n "$SELECTED_TAG" ]; then
  [ -f "$AKHOME/vendor_dlkm.${SELECTED_TAG}.img" ] && mv -f "$AKHOME/vendor_dlkm.${SELECTED_TAG}.img" "$AKHOME/vendor_dlkm.img"
  [ -f "$AKHOME/system_dlkm.${SELECTED_TAG}.img" ] && mv -f "$AKHOME/system_dlkm.${SELECTED_TAG}.img" "$AKHOME/system_dlkm.img"
  if [ -d "$AKHOME/vrd_modules.${SELECTED_TAG}" ]; then
    rm -rf "$AKHOME/vrd_modules"
    mv "$AKHOME/vrd_modules.${SELECTED_TAG}" "$AKHOME/vrd_modules"
  fi
fi

flash_dlkm_safe() {
  local part="$1"
  local img="$AKHOME/${part}.img"
  local blk="/dev/block/mapper/${part}${SLOT}"
  local lptools=""
  local is_ro=0
  local is_mounted=0
  local imgsz ak3_blk

  [ -f "$img" ] || return 0
  [ -f "$AKHOME/${part}_flashed" ] && return 0

  command -v lptools_static >/dev/null 2>&1 && lptools="lptools_static"
  [ -z "$lptools" ] && [ -x "$BIN/lptools_static" ] && lptools="$BIN/lptools_static"

  if [ -e "$blk" ] && [ -n "$lptools" ]; then
    grep -q " /${part} " /proc/mounts 2>/dev/null && is_mounted=1
    blockdev --setrw "$blk" 2>/dev/null || true
    [ "$(blockdev --getro "$blk" 2>/dev/null)" = "1" ] && is_ro=1

    if [ "$is_ro" = "1" ] || [ "$is_mounted" = "1" ]; then
      ui_print "  FLASHING $(echo "$part" | tr 'a-z' 'A-Z') (via lptools_static)"
      imgsz=$(wc -c < "$img")
      "$lptools" remove "${part}_ak3" >/dev/null 2>&1 || true
      "$lptools" clear-cow >/dev/null 2>&1 || true
      "$lptools" create "${part}_ak3" "$imgsz" || abort "Creating ${part}_ak3 failed. Aborting..."
      "$lptools" unmap "${part}_ak3" >/dev/null 2>&1 || true
      "$lptools" map "${part}_ak3" || abort "Mapping ${part}_ak3 failed. Aborting..."
      ak3_blk="/dev/block/mapper/${part}_ak3"
      [ -e "$ak3_blk" ] || abort "${ak3_blk} not found after map. Aborting..."
      blockdev --setrw "$ak3_blk" 2>/dev/null || true
      cat "$img" > "$ak3_blk" || {
        "$lptools" unmap "${part}_ak3" >/dev/null 2>&1 || true
        "$lptools" remove "${part}_ak3" >/dev/null 2>&1 || true
        abort "Writing ${part}_ak3 failed. Aborting..."
      }
      sync
      "$lptools" replace "${part}_ak3" "${part}${SLOT}" || abort "Replacing ${part}${SLOT} failed. Aborting..."
      touch "$AKHOME/${part}_flashed"
      return 0
    fi
  fi

  ui_print "  FLASHING $(echo "$part" | tr 'a-z' 'A-Z')"
  flash_generic "$part"
}

# Flash DLKM partitions BEFORE boot so an abort never leaves boot_a out of sync.
flash_dlkm_safe vendor_dlkm
flash_dlkm_safe system_dlkm

ui_print " "
ui_print "  READING ACTIVE BOOT IMAGE"
split_boot

HAS_RAMDISK=0
for RAMDISK_IMAGE in "$SPLITIMG"/ramdisk.cpio*; do
  [ -f "$RAMDISK_IMAGE" ] && { HAS_RAMDISK=1; break; }
done

ui_print "  FLASHING BLUME-KERNEL"
if [ "$HAS_RAMDISK" = "1" ]; then
  unpack_ramdisk
  write_boot
else
  flash_boot
fi

if [ -d "$AKHOME/vrd_modules/lib/modules" ]; then
  ui_print "  UPDATING VENDOR_BOOT MODULES"
  rm -f "$AKHOME/Image"
  BLOCK=vendor_boot
  IS_SLOT_DEVICE=auto
  RAMDISK_COMPRESSION=auto
  PATCH_VBMETA_FLAG=auto
  reset_ak
  dump_boot

  replace_vrd_modules() {
    local dst="$1"
    if [ -f "$dst/modules.blocklist" ] && [ ! -s "$AKHOME/vrd_modules/lib/modules/modules.blocklist" ]; then
      cp -f "$dst/modules.blocklist" "$AKHOME/vrd_modules.blocklist.bak"
    fi
    rm -rf "$dst"/*
    cp -a "$AKHOME/vrd_modules/lib/modules/." "$dst/"
    if [ -f "$AKHOME/vrd_modules.blocklist.bak" ]; then
      mv -f "$AKHOME/vrd_modules.blocklist.bak" "$dst/modules.blocklist"
    fi
    set_perm_recursive 0 0 755 644 "$dst"
  }

  VRD_UPDATED=0
  if [ -d "$RAMDISK/lib/modules" ]; then
    replace_vrd_modules "$RAMDISK/lib/modules"
    VRD_UPDATED=1
  elif [ -d "$VENDORRD" ]; then
    for vrd in "$VENDORRD"/*; do
      if [ -d "$vrd/lib/modules" ]; then
        replace_vrd_modules "$vrd/lib/modules"
        VRD_UPDATED=1
      fi
    done
  fi
  [ "$VRD_UPDATED" = "1" ] || abort "No lib/modules directory found in vendor_boot ramdisk"
  write_boot
fi

ui_print "  INSTALLATION COMPLETE"
