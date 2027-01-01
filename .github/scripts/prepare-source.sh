#!/usr/bin/env bash
# 准备 ZWRT 源码树：固定上游版本 -> feeds -> 外部包 -> 本地包/files -> OpenClash 内核 -> uci-defaults
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

CONFIG_DIR=""
SRC=""
DEVICE=""
VARIANT=""
UPSTREAM_REPO="https://github.com/fxfall/ZWRT.git"
UPSTREAM_BRANCH="next"
UPSTREAM_SHA=""
OAF_DB_SHA="17acf74a571f871799a23eaef022290bc9837e4aac4304ddc21806e166b7314d"
OPENCLASH_CORE_REF="7152f3a84080daebd7ed35c06760f60c16240021"
OPENCLASH_CORE_VERSION="alpha-gbc76c13"
STAMP=""
META_OUT=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --config-dir)            CONFIG_DIR="$2"; shift 2 ;;
    --src)                   SRC="$2"; shift 2 ;;
    --device)                DEVICE="$2"; shift 2 ;;
    --variant)               VARIANT="$2"; shift 2 ;;
    --upstream-repo)         UPSTREAM_REPO="$2"; shift 2 ;;
    --upstream-branch)       UPSTREAM_BRANCH="$2"; shift 2 ;;
    --upstream-sha)          UPSTREAM_SHA="$2"; shift 2 ;;
    --oaf-db-sha)            OAF_DB_SHA="$2"; shift 2 ;;
    --openclash-core-ref)    OPENCLASH_CORE_REF="$2"; shift 2 ;;
    --openclash-core-version) OPENCLASH_CORE_VERSION="$2"; shift 2 ;;
    --stamp)                 STAMP="$2"; shift 2 ;;
    --meta-out)              META_OUT="$2"; shift 2 ;;
    *) die "未知参数: $1" ;;
  esac
done

[ -n "$CONFIG_DIR" ] && [ -n "$SRC" ] && [ -n "$DEVICE" ] && [ -n "$VARIANT" ] \
  || die "必须提供 --config-dir / --src / --device / --variant"
[ "$VARIANT" = "full" ] || [ "$VARIANT" = "lite" ] || die "变体只能是 full 或 lite: $VARIANT"
[ -n "$META_OUT" ] || META_OUT="$RUNNER_TEMP/meta.env"
[ -n "$STAMP" ] || STAMP="$(TZ=Asia/Shanghai date +%y%m%d-%H%M)"
[ -n "$UPSTREAM_SHA" ] || UPSTREAM_SHA="780d98e20c50f27b3e0e79171797d2314e2309d0"

need_cmd git
need_cmd curl
need_cmd tar
need_cmd awk
need_cmd sed
need_cmd python3

CONFIG_DIR="$(cd "$CONFIG_DIR" && pwd)"
target_row "$CONFIG_DIR/targets.conf" "$DEVICE" >/dev/null
log "准备源码: device=$DEVICE variant=$VARIANT upstream=$UPSTREAM_SHA"

# ---------------------------------------------------------------------------
# 1. 拉取固定版本的上游 ZWRT
# ---------------------------------------------------------------------------
mkdir -p "$(dirname "$SRC")"
if [ ! -d "$SRC/.git" ]; then
  rm -rf "$SRC"
  git init -q "$SRC"
  git -C "$SRC" remote add origin "$UPSTREAM_REPO"
fi

if ! git -C "$SRC" fetch -q --depth 1 origin "$UPSTREAM_SHA" 2>/dev/null; then
  log "按 SHA 浅拉取失败，回退到 $UPSTREAM_BRANCH 分支"
  git -C "$SRC" fetch -q --depth 1 origin "$UPSTREAM_BRANCH" || die "上游拉取失败"
fi
if ! git -C "$SRC" checkout -q "$UPSTREAM_SHA" 2>/dev/null; then
  log "当前浅克隆未包含目标提交，继续加深历史"
  git -C "$SRC" fetch -q --deepen=500 origin "$UPSTREAM_BRANCH" 2>/dev/null \
    || git -C "$SRC" fetch -q --unshallow origin "$UPSTREAM_BRANCH" 2>/dev/null || true
  git -C "$SRC" checkout -q "$UPSTREAM_SHA" || die "无法检出上游提交: $UPSTREAM_SHA"
fi
ACTUAL_SHA="$(git -C "$SRC" rev-parse HEAD)"
[ "$ACTUAL_SHA" = "$UPSTREAM_SHA" ] || die "上游版本不符: $ACTUAL_SHA != $UPSTREAM_SHA"
log "上游已锁定: $ACTUAL_SHA"

# ---------------------------------------------------------------------------
# 2. 更新 feeds（feeds.conf.default 中的 commit 由上游固定）
# ---------------------------------------------------------------------------
(cd "$SRC" && ./scripts/feeds update -a && ./scripts/feeds install -a)

# ---------------------------------------------------------------------------
# 3. 按 packages.extra.conf 拉取外部包
# ---------------------------------------------------------------------------
LUSION_SHA=""
LUSION_AVAILABLE="false"
EXTRA_TMP="$SRC/.zwrt-extra-tmp"
mkdir -p "$EXTRA_TMP" "$SRC/package/extra"

while IFS= read -r line; do
  IFS='|' read -r pkg_id url ref dest pkgdir excludes <<< "$line"
  [ -n "${pkg_id:-}" ] || continue
  [ -n "${url:-}" ] && [ -n "${ref:-}" ] && [ -n "${dest:-}" ] \
    || die "packages.extra.conf 行格式错误: $line"
  pkgdir="${pkgdir:-.}"
  log "拉取外部包: $pkg_id ($ref)"
  clone_ref "$url" "$ref" "$EXTRA_TMP/$pkg_id"

  if [ "$pkg_id" = "luci-theme-lusion" ]; then
    LUSION_SHA="$(git -C "$EXTRA_TMP/$pkg_id" rev-parse HEAD)"
    LUSION_AVAILABLE="true"
  fi

  target_pkg="$SRC/${dest%/}/$pkg_id"
  rm -rf "$target_pkg"
  if [ "$pkgdir" = "." ]; then
    cp -a "$EXTRA_TMP/$pkg_id" "$target_pkg"
  else
    cp -a "$EXTRA_TMP/$pkg_id/$pkgdir" "$target_pkg"
  fi
  rm -rf "$target_pkg/.git"

  if [ -n "${excludes:-}" ]; then
    IFS=',' read -r -a exclude_files <<< "$excludes"
    for rel in "${exclude_files[@]}"; do
      [ -n "$rel" ] || continue
      rm -f "$target_pkg/$rel"
    done
  fi
done < <(conf_lines "$CONFIG_DIR/packages.extra.conf")
rm -rf "$EXTRA_TMP"

# ---------------------------------------------------------------------------
# 4. 注入本地包与 files/
# ---------------------------------------------------------------------------
[ -f "$CONFIG_DIR/packages/adguardhome/Makefile" ] || die "缺少本地包 packages/adguardhome"
rm -rf "$SRC/package/extra/adguardhome"
cp -a "$CONFIG_DIR/packages/adguardhome" "$SRC/package/extra/adguardhome"

mkdir -p "$SRC/files"
cp -a "$CONFIG_DIR/files/." "$SRC/files/"
ACTUAL_OAF_SHA="$(sha256_of "$SRC/files/etc/sqm-npu/oaf.db")"
[ "$ACTUAL_OAF_SHA" = "$OAF_DB_SHA" ] \
  || die "oaf.db SHA256 不符: $ACTUAL_OAF_SHA != $OAF_DB_SHA"
log "SQM 应用规则库校验通过: $ACTUAL_OAF_SHA"

# ---------------------------------------------------------------------------
# 5. 内置 OpenClash Mihomo(Meta) arm64 预编译内核
# ---------------------------------------------------------------------------
OC_BASE="https://raw.githubusercontent.com/vernesong/OpenClash/${OPENCLASH_CORE_REF}/master"
OC_TMP="$(mktemp -d)"
trap 'rm -rf "$OC_TMP"' EXIT

curl -fsSL --retry 3 "${OC_BASE}/core_version" -o "$OC_TMP/core_version" \
  || die "获取 OpenClash core_version 失败"
ACTUAL_CORE_VERSION="$(head -n 1 "$OC_TMP/core_version" | tr -d '\r' | tr -d ' ')"
[ "$ACTUAL_CORE_VERSION" = "$OPENCLASH_CORE_VERSION" ] \
  || die "OpenClash 内核版本漂移: $ACTUAL_CORE_VERSION != $OPENCLASH_CORE_VERSION（请更新 OPENCLASH_CORE_REF）"

curl -fsSL --retry 3 "${OC_BASE}/meta/checksums.txt" -o "$OC_TMP/checksums.txt" \
  || die "获取 OpenClash 内核校验值失败"
EXPECTED_CORE_SHA="$(awk '$2 ~ /clash-linux-arm64\.tar\.gz$/ { print $1; exit }' "$OC_TMP/checksums.txt")"
[ -n "$EXPECTED_CORE_SHA" ] || die "checksums.txt 中未找到 arm64 内核条目"

curl -fsSL --retry 3 "${OC_BASE}/meta/clash-linux-arm64.tar.gz" -o "$OC_TMP/clash-linux-arm64.tar.gz" \
  || die "下载 OpenClash Meta arm64 内核失败"
ACTUAL_CORE_SHA="$(sha256_of "$OC_TMP/clash-linux-arm64.tar.gz")"
[ "$ACTUAL_CORE_SHA" = "$EXPECTED_CORE_SHA" ] \
  || die "OpenClash 内核 SHA256 不符: $ACTUAL_CORE_SHA != $EXPECTED_CORE_SHA"

tar -xzf "$OC_TMP/clash-linux-arm64.tar.gz" -C "$OC_TMP" || die "解压 OpenClash 内核失败"
[ -f "$OC_TMP/clash" ] || die "OpenClash 内核包内缺少 clash 二进制"
mkdir -p "$SRC/files/etc/openclash/core"
install -m 0755 "$OC_TMP/clash" "$SRC/files/etc/openclash/core/clash_meta"
log "OpenClash 内核已内置: $ACTUAL_CORE_VERSION"

# ---------------------------------------------------------------------------
# 6. 注入 workflow 级 uci-defaults
# ---------------------------------------------------------------------------
mkdir -p "$SRC/files/etc/uci-defaults"

cat > "$SRC/files/etc/uci-defaults/91_zmesh_default_off" <<'EOF'
#!/bin/sh
# ZMesh 主控首次启动默认关闭，不改写现有 Wi-Fi；需要时在 LuCI「网络 → Mesh Network」启用
uci -q set zmesh.global.enabled=0
uci -q commit zmesh
/etc/init.d/zmeshd disable >/dev/null 2>&1 || true
exit 0
EOF

cat > "$SRC/files/etc/uci-defaults/99_lusion_default" <<'EOF'
#!/bin/sh
# Lusion 默认主题兜底（主题包自带 85_luci-theme-lusion 注册；仅在主题文件存在时生效）
if [ -d /www/luci-static/lusion ]; then
	uci -q set luci.themes.Lusion=/luci-static/lusion
	uci -q set luci.main.mediaurlbase=/luci-static/lusion
	uci -q commit luci
fi
exit 0
EOF

chmod 0755 "$SRC/files/etc/uci-defaults/91_zmesh_default_off" \
           "$SRC/files/etc/uci-defaults/99_lusion_default"

# ---------------------------------------------------------------------------
# 7. 输出构建元信息
# ---------------------------------------------------------------------------
meta_set "$META_OUT" UPSTREAM_SHA "$ACTUAL_SHA"
meta_set "$META_OUT" DEVICE "$DEVICE"
meta_set "$META_OUT" VARIANT "$VARIANT"
meta_set "$META_OUT" STAMP "$STAMP"
meta_set "$META_OUT" OAF_DB_SHA "$ACTUAL_OAF_SHA"
meta_set "$META_OUT" LUSION_SHA "$LUSION_SHA"
meta_set "$META_OUT" LUSION_AVAILABLE "$LUSION_AVAILABLE"
meta_set "$META_OUT" OPENCLASH_CORE_VERSION "$ACTUAL_CORE_VERSION"

log "源码准备完成: $SRC"

