#!/usr/bin/env bash
# 收集编译产物，生成 full/lite 变体后缀、SHA256SUMS、packages 清单与 build-info
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

SRC=""
ARTIFACTS_DIR=""
DEVICE=""
VARIANT=""
META_FILE=""
IMG_DIR=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --src)          SRC="$2"; shift 2 ;;
    --artifacts-dir) ARTIFACTS_DIR="$2"; shift 2 ;;
    --device)       DEVICE="$2"; shift 2 ;;
    --variant)      VARIANT="$2"; shift 2 ;;
    --meta-file)    META_FILE="$2"; shift 2 ;;
    *) die "未知参数: $1" ;;
  esac
done

[ -n "$SRC" ] && [ -n "$ARTIFACTS_DIR" ] && [ -n "$DEVICE" ] && [ -n "$VARIANT" ] && [ -n "$META_FILE" ] \
  || die "必须提供 --src / --artifacts-dir / --device / --variant / --meta-file"
[ "$VARIANT" = "full" ] || [ "$VARIANT" = "lite" ] || die "变体只能是 full 或 lite: $VARIANT"
[ -f "$META_FILE" ] || die "元信息文件不存在: $META_FILE"

ARG_DEVICE="$DEVICE"
ARG_VARIANT="$VARIANT"

command -v sha256sum >/dev/null 2>&1 || command -v shasum >/dev/null 2>&1 || die "缺少 sha256sum / shasum"

SRC="$(cd "$SRC" && pwd)"
mkdir -p "$ARTIFACTS_DIR"
ARTIFACTS_DIR="$(cd "$ARTIFACTS_DIR" && pwd)"
IMG_DIR="${IMG_DIR:-$SRC/bin/targets/zte/zx279133}"
[ -d "$IMG_DIR" ] || die "固件输出目录不存在: $IMG_DIR"

# shellcheck disable=SC1090
source "$META_FILE"
for key in UPSTREAM_SHA DEVICE VARIANT STAMP LUSION_SHA LUSION_AVAILABLE OAF_DB_SHA LITE_EXCLUDES DISABLED_PACKAGES OPENCLASH_CORE_VERSION; do
  [ -n "${!key+x}" ] || die "元信息缺少字段: $key"
done
[ "$DEVICE" = "$ARG_DEVICE" ] || die "元信息 DEVICE 与参数不符: $DEVICE != $ARG_DEVICE"
[ "$VARIANT" = "$ARG_VARIANT" ] || die "元信息 VARIANT 与参数不符: $VARIANT != $ARG_VARIANT"

shopt -s nullglob
sysimages=( "$IMG_DIR"/*-squashfs-sysupgrade.bin )
initrdfs=( "$IMG_DIR"/*-initramfs.itb )
if [ "${#initrdfs[@]}" -eq 0 ]; then
  initrdfs=( "$IMG_DIR"/*-initramfs-kernel.bin )
fi
shopt -u nullglob

[ "${#sysimages[@]}" -eq 1 ] || die "预期 1 个 squashfs-sysupgrade.bin，实际 ${#sysimages[@]} 个: ${sysimages[*]}"
[ "${#initrdfs[@]}" -eq 1 ] || die "预期 1 个 initramfs.itb，实际 ${#initrdfs[@]} 个: ${initrdfs[*]}"

sys_base="$(basename "${sysimages[0]}" .bin)"
init_base="$(basename "${initrdfs[0]}")"
init_base="${init_base%.*}"
# 原始文件名已含 -squashfs-sysupgrade / -initramfs 段，仅追加变体后缀
sys_out="${sys_base}-${VARIANT}.bin"
init_out="${init_base}-${VARIANT}.itb"

cp "${sysimages[0]}" "$ARTIFACTS_DIR/$sys_out"
cp "${initrdfs[0]}" "$ARTIFACTS_DIR/$init_out"
log "收集固件: $sys_out / $init_out"

if command -v sha256sum >/dev/null 2>&1; then
  (cd "$ARTIFACTS_DIR" && sha256sum "$sys_out" "$init_out" > "SHA256SUMS-${VARIANT}.txt")
  (cd "$ARTIFACTS_DIR" && sha256sum -c "SHA256SUMS-${VARIANT}.txt")
else
  (cd "$ARTIFACTS_DIR" && shasum -a 256 "$sys_out" "$init_out" > "SHA256SUMS-${VARIANT}.txt")
  (cd "$ARTIFACTS_DIR" && shasum -a 256 -c "SHA256SUMS-${VARIANT}.txt")
fi

[ -f "$SRC/.zwrt-packages.txt" ] || die "缺少插件清单 $SRC/.zwrt-packages.txt"
cp "$SRC/.zwrt-packages.txt" "$ARTIFACTS_DIR/packages-${DEVICE}-${VARIANT}.txt"

cat > "$ARTIFACTS_DIR/build-info-${DEVICE}-${VARIANT}.txt" <<EOF
UPSTREAM_SHA=${UPSTREAM_SHA}
DEVICE=${DEVICE}
VARIANT=${VARIANT}
STAMP=${STAMP}
LUSION_SHA=${LUSION_SHA}
LUSION_AVAILABLE=${LUSION_AVAILABLE}
OAF_DB_SHA=${OAF_DB_SHA}
LITE_EXCLUDES=${LITE_EXCLUDES}
DISABLED_PACKAGES=${DISABLED_PACKAGES}
OPENCLASH_CORE_VERSION=${OPENCLASH_CORE_VERSION}
EOF

log "产物打包完成（5 个文件/变体）: $ARTIFACTS_DIR"
ls -lh "$ARTIFACTS_DIR"
