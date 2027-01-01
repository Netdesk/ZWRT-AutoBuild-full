#!/usr/bin/env bash
# 生成并逐项校验 .config：通用插件 + 机型专属插件，full/lite 双变体，编译前失败即止
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

CONFIG_DIR=""
SRC=""
DEVICE=""
VARIANT=""
META_OUT=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --config-dir) CONFIG_DIR="$2"; shift 2 ;;
    --src)        SRC="$2"; shift 2 ;;
    --device)     DEVICE="$2"; shift 2 ;;
    --variant)    VARIANT="$2"; shift 2 ;;
    --meta-out)   META_OUT="$2"; shift 2 ;;
    *) die "未知参数: $1" ;;
  esac
done

[ -n "$CONFIG_DIR" ] && [ -n "$SRC" ] && [ -n "$DEVICE" ] && [ -n "$VARIANT" ] \
  || die "必须提供 --config-dir / --src / --device / --variant"
[ "$VARIANT" = "full" ] || [ "$VARIANT" = "lite" ] || die "变体只能是 full 或 lite: $VARIANT"
[ -n "$META_OUT" ] || META_OUT="$RUNNER_TEMP/meta.env"

need_cmd make
need_cmd python3

CONFIG_DIR="$(cd "$CONFIG_DIR" && pwd)"
SRC="$(cd "$SRC" && pwd)"
CFG="$SRC/.config"
target_row "$CONFIG_DIR/targets.conf" "$DEVICE" >/dev/null
# targets.conf 中所有机型同属 zte/zx279133 subtarget
DEV_PKG_VAR="CONFIG_TARGET_DEVICE_PACKAGES_zte_zx279133_DEVICE_${DEVICE}"

required=()
best_effort=()
disabled=()

read_plugin_file() {
  local file="$1" line
  [ -f "$file" ] || return 0
  while IFS= read -r line; do
    case "$line" in
      -*)  disabled+=("${line#-}") ;;
      \?*) best_effort+=("${line#\?}") ;;
      *)   required+=("$line") ;;
    esac
  done < <(conf_lines "$file")
}

read_plugin_file "$CONFIG_DIR/plugins.conf"
read_plugin_file "$CONFIG_DIR/plugins-${DEVICE}.conf"

excludes=()
if [ "$VARIANT" = "lite" ]; then
  while IFS= read -r p; do
    [ -n "$p" ] && excludes+=("$p")
  done < <(conf_lines "$CONFIG_DIR/plugins-lite.exclude.conf")
fi

# 按 plugins.conf 原始顺序剔除 lite 排除项并去重
active=()
for p in "${required[@]}"; do
  skip=0
  for x in ${excludes[@]+"${excludes[@]}"}; do
    if [ "$p" = "$x" ]; then skip=1; break; fi
  done
  [ "$skip" -eq 0 ] && active+=("$p")
done

# 强制关闭集合 = 通用 - 项 + lite 剔除项（含板级默认 zte-fttrd）
forbidden=(${disabled[@]+"${disabled[@]}"} ${excludes[@]+"${excludes[@]}"})

dedup_sorted() {
  if [ "$#" -gt 0 ]; then
    printf '%s\n' "$@" | awk 'NF && !seen[$0]++'
  fi
}
unique_lines() {
  awk 'NF && !seen[$0]++'
}
tmp_list=()
while IFS= read -r p; do tmp_list+=("$p"); done < <(printf '%s\n' "${active[@]}" | unique_lines)
active=(${tmp_list[@]+"${tmp_list[@]}"})
tmp_list=()
while IFS= read -r p; do tmp_list+=("$p"); done < <(dedup_sorted ${forbidden[@]+"${forbidden[@]}"})
forbidden=(${tmp_list[@]+"${tmp_list[@]}"})

log "配置目标: device=$DEVICE variant=$VARIANT 必需插件=${#active[@]} 关闭项=${#forbidden[@]}"

# ---------------------------------------------------------------------------
# 1. 首次 defconfig，生成板级默认配置
# ---------------------------------------------------------------------------
cat > "$CFG" <<EOF
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279133=y
CONFIG_TARGET_DEVICE_zte_zx279133_DEVICE_${DEVICE}=y
EOF
(cd "$SRC" && make defconfig)

# ---------------------------------------------------------------------------
# 2. 应用插件清单与强制关闭项
# ---------------------------------------------------------------------------
for p in "${active[@]}"; do
  config_set "$CFG" "CONFIG_PACKAGE_${p}" "CONFIG_PACKAGE_${p}=y"
done
for p in ${best_effort[@]+"${best_effort[@]}"}; do
  if grep -q "^# CONFIG_PACKAGE_${p} is not set" "$CFG"; then
    config_set "$CFG" "CONFIG_PACKAGE_${p}" "CONFIG_PACKAGE_${p}=y"
  else
    warn "尽力而为插件符号不存在，跳过: $p"
  fi
done
for p in "${forbidden[@]}"; do
  config_set "$CFG" "CONFIG_PACKAGE_${p}" "# CONFIG_PACKAGE_${p} is not set"
done

# 同步从板级 DEVICE_PACKAGES 字符串中移除关闭项（否则 defconfig 会重新带回）
python3 - "$CFG" "$DEV_PKG_VAR" "${forbidden[@]}" <<'PY'
import sys

cfg_path, var = sys.argv[1], sys.argv[2]
removes = set(sys.argv[3:])
lines = open(cfg_path, encoding="utf-8").read().splitlines()
out = []
for line in lines:
    if line.startswith(var + "="):
        value = line.split("=", 1)[1].strip().strip('"')
        tokens = [tok for tok in value.split() if tok not in removes]
        out.append(f'{var}="{" ".join(tokens)}"')
    else:
        out.append(line)
open(cfg_path, "w", encoding="utf-8").write("\n".join(out) + "\n")
PY

(cd "$SRC" && make defconfig)

# ---------------------------------------------------------------------------
# 3. 编译前逐项校验，缺一个立即失败
# ---------------------------------------------------------------------------
missing=()
for p in "${active[@]}"; do
  grep -qx "CONFIG_PACKAGE_${p}=y" "$CFG" || missing+=("$p")
done
if [ "${#missing[@]}" -gt 0 ]; then
  die "必需插件未生效，终止构建（不等编译完成）: ${missing[*]}"
fi

for p in ${best_effort[@]+"${best_effort[@]}"}; do
  grep -qx "CONFIG_PACKAGE_${p}=y" "$CFG" || warn "尽力而为插件依赖未满足，已跳过: $p"
done

python3 - "$CFG" "$DEV_PKG_VAR" "${forbidden[@]}" <<'PY'
import sys

cfg_path, var = sys.argv[1], sys.argv[2]
forbidden = set(sys.argv[3:])
lines = open(cfg_path, encoding="utf-8").read().splitlines()
config = set()
dev_pkgs = set()
for line in lines:
    if line.startswith("CONFIG_PACKAGE_") and line.endswith("=y"):
        config.add(line[len("CONFIG_PACKAGE_"):-2])
    elif line.startswith(var + "="):
        dev_pkgs = set(line.split("=", 1)[1].strip().strip('"').split())
enabled = sorted(forbidden & (config | dev_pkgs))
if enabled:
    print("[ERROR] 强制关闭项被重新启用: " + ", ".join(enabled), file=sys.stderr)
    sys.exit(1)
PY

# ---------------------------------------------------------------------------
# 4. 输出本次插件清单与构建元信息
# ---------------------------------------------------------------------------
printf '%s\n' "${active[@]}" > "$SRC/.zwrt-packages.txt"
meta_set "$META_OUT" DISABLED_PACKAGES "$(join_trailing_comma ${disabled[@]+"${disabled[@]}"})"
meta_set "$META_OUT" LITE_EXCLUDES "$(join_trailing_comma ${excludes[@]+"${excludes[@]}"})"

log "配置校验通过（必需 ${#active[@]} 项、关闭 ${#forbidden[@]} 项）"
