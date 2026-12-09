#!/usr/bin/env bash

properties() { '
kernel.string=Blume-kernel | Samsung SM8550 (dm1q/dm2q/dm3q)
do.devicecheck=1
do.modules=0
do.systemless=1
do.cleanup=1
do.cleanuponabort=0
device.name1=dm1q
device.name2=dm2q
device.name3=dm3q
device.name4=dm1qxxx
device.name5=dm2qxxx
device.name6=dm3qxxx
supported.versions=13-17
supported.patchlevels=
supported.vendorpatchlevels=
'; }

boot_attributes() {
set_perm_recursive 0 0 755 644 $RAMDISK/*
set_perm_recursive 0 0 750 750 $RAMDISK/init* $RAMDISK/sbin
}

BLOCK=boot
IS_SLOT_DEVICE=auto
RAMDISK_COMPRESSION=auto
PATCH_VBMETA_FLAG=auto

. tools/ak3-core.sh

detect_device_model() {
  local raw=""
  for prop in ro.product.vendor.device ro.product.system.device ro.product.device ro.build.product; do
    raw=$(file_getprop /default.prop "$prop" 2>/dev/null)
    [ -z "$raw" ] && raw=$(getprop "$prop" 2>/dev/null)
    case "$raw" in
      dm1q*) echo "dm1q"; return 0 ;;
      dm2q*) echo "dm2q"; return 0 ;;
      dm3q*) echo "dm3q"; return 0 ;;
    esac
  done
  echo ""
}

DETECTED_MODEL=$(detect_device_model)

print_banner() {
  local model_label="Galaxy S23 Series (dm1q / dm2q / dm3q)"
  case "$DETECTED_MODEL" in
    dm1q) model_label="Samsung Galaxy S23 (dm1q)" ;;
    dm2q) model_label="Samsung Galaxy S23+ (dm2q)" ;;
    dm3q) model_label="Samsung Galaxy S23 Ultra (dm3q)" ;;
  esac
  ui_print '[INFO] ========================================='
  ui_print '[INFO]       ____  _'
  ui_print '[INFO]      | __ )| |_   _ _  _   ___'
  ui_print "[INFO]      |  _ \| | | | | '_ \` _ \ / _ \\"
  ui_print '[INFO]      | |_) | | |_| | | | | | |  __/'
  ui_print '[INFO]      |____/|_|\__,_|_| |_| |_|\___|'
  ui_print '[INFO]                 KERNEL'
  ui_print '[INFO] ========================================='
  ui_print "[INFO]  Device   : ${model_label}"
  ui_print '[INFO]  Platform : Snapdragon 8 Gen 2 (SM8550)'
  ui_print '[INFO]  Security : Baseband-guard LSM'
  ui_print '[INFO] ========================================='
}

KSU_CANDIDATE=""
VANILLA_CANDIDATE=""

if [ -n "$DETECTED_MODEL" ]; then
  [ -f "$AKHOME/Image.blume.${DETECTED_MODEL}.ksu" ] && KSU_CANDIDATE="Image.blume.${DETECTED_MODEL}.ksu"
  [ -f "$AKHOME/Image.blume.${DETECTED_MODEL}.vanilla" ] && VANILLA_CANDIDATE="Image.blume.${DETECTED_MODEL}.vanilla"
fi
[ -z "$KSU_CANDIDATE" ] && [ -f "$AKHOME/Image.blume.ksu" ] && KSU_CANDIDATE="Image.blume.ksu"
[ -z "$VANILLA_CANDIDATE" ] && [ -f "$AKHOME/Image.blume.vanilla" ] && VANILLA_CANDIDATE="Image.blume.vanilla"

HAS_KSU=0
HAS_VANILLA=0
HAS_SINGLE=0
[ -n "$KSU_CANDIDATE" ] && HAS_KSU=1
[ -n "$VANILLA_CANDIDATE" ] && HAS_VANILLA=1
[ -f "$AKHOME/Image" ] && HAS_SINGLE=1
TOTAL=$((HAS_KSU + HAS_VANILLA))
SELECTED_IMAGE=""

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
    [ "$HAS_KSU" = "1" ] && { I=$((I+1)); [ "$OPTION" = "$I" ] && ui_print "  > KSU-NEXT + SUSFS" || ui_print "    KSU-NEXT + SUSFS"; }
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
  [ "$HAS_VANILLA" = "1" ] && { I=$((I+1)); [ "$OPTION" = "$I" ] && { SELECTED_IMAGE="$VANILLA_CANDIDATE"; ui_print "  INSTALLING VANILLA (${DETECTED_MODEL:-sm8550})"; }; }
  [ "$HAS_KSU" = "1" ] && { I=$((I+1)); [ "$OPTION" = "$I" ] && { SELECTED_IMAGE="$KSU_CANDIDATE"; ui_print "  INSTALLING KSU-NEXT + SUSFS (${DETECTED_MODEL:-sm8550})"; }; }
elif [ "$HAS_VANILLA" = "1" ]; then
  SELECTED_IMAGE="$VANILLA_CANDIDATE"
  ui_print "  INSTALLING VANILLA (${DETECTED_MODEL:-sm8550})"
elif [ "$HAS_KSU" = "1" ]; then
  SELECTED_IMAGE="$KSU_CANDIDATE"
  ui_print "  INSTALLING KSU-NEXT + SUSFS (${DETECTED_MODEL:-sm8550})"
elif [ "$HAS_SINGLE" = "1" ]; then
  SELECTED_IMAGE="Image"
  ui_print "  INSTALLING CURRENT VARIANT (${DETECTED_MODEL:-sm8550})"
fi

[ -n "$SELECTED_IMAGE" ] || abort "No compatible kernel image found for device ${DETECTED_MODEL:-unknown}"
[ "$SELECTED_IMAGE" = "Image" ] || mv "$AKHOME/$SELECTED_IMAGE" "$AKHOME/Image"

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

ui_print "  INSTALLATION COMPLETE"
