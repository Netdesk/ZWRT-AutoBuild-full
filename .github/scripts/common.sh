#!/usr/bin/env bash
# ZWRT AutoBuild 公共函数库：conf 解析、元信息读写、.config 符号操作
set -euo pipefail

log()  { printf '\033[1;36m[ZWRT]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[WARN]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "缺少必要命令: $1"
}

# 去除注释与首尾空白，保留原始行序
conf_lines() {
  local file="$1"
  [ -f "$file" ] || die "配置文件不存在: $file"
  sed -e 's/#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$file" | grep -v '^$' || true
}

# 输出 targets.conf 中所有 device_id（按文件行序）
target_devices() {
  local line
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    printf '%s\n' "${line%%|*}"
  done < <(conf_lines "$1")
}

# 查找机型行：device_id|中文名|SoC|产物前缀
target_row() {
  local conf="$1" want="$2" line
  while IFS= read -r line; do
    if [ "${line%%|*}" = "$want" ]; then
      printf '%s\n' "$line"
      return 0
    fi
  done < <(conf_lines "$conf")
  die "targets.conf 中未定义机型: $want"
}

# 按逗号拼接（保留尾逗号，与历史 build-info-<device>-<variant>.txt 一致）
join_trailing_comma() {
  local item out=""
  for item in "$@"; do
    [ -n "$item" ] || continue
    out="${out}${item},"
  done
  printf '%s' "$out"
}

# 向 key=value 元信息文件写入（同 key 覆盖）
meta_set() {
  local file="$1" key="$2" value="$3" tmp
  mkdir -p "$(dirname "$file")"
  if [ -f "$file" ] && grep -q "^${key}=" "$file"; then
    tmp="${file}.tmp.$$"
    awk -v k="$key" -v v="$value" -F= '
      BEGIN { OFS = "=" }
      $1 == k { print k, v; next }
      { print }
    ' "$file" > "$tmp"
    mv "$tmp" "$file"
  else
    printf '%s=%s\n' "$key" "$value" >> "$file"
  fi
}

# 覆写 .config 中指定符号（不存在则追加到末尾）
config_set() {
  local file="$1" key="$2" value="$3" tmp="${1}.tmp.$$"
  if grep -q "^${key}=" "$file" || grep -q "^# ${key} is not set" "$file"; then
    awk -v k="$key" -v v="$value" '
      $0 ~ ("^" k "=") || $0 ~ ("^# " k " is not set") { print v; next }
      { print }
    ' "$file" > "$tmp"
  else
    cp "$file" "$tmp"
    printf '%s\n' "$value" >> "$tmp"
  fi
  mv "$tmp" "$file"
}

# 跨平台计算 SHA256（Linux 用 sha256sum，macOS 用 shasum）
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

# 按 ref（分支名或 40 位提交 SHA）克隆仓库到 dest
clone_ref() {
  local url="$1" ref="$2" dest="$3"
  rm -rf "$dest"
  mkdir -p "$(dirname "$dest")"
  if [[ "$ref" =~ ^[0-9a-f]{40}$ ]]; then
    git init -q "$dest"
    git -C "$dest" remote add origin "$url"
    git -C "$dest" fetch -q --depth 1 origin "$ref" || die "拉取 $url @ $ref 失败"
    git -C "$dest" checkout -q FETCH_HEAD
  else
    git clone -q --depth 1 --branch "$ref" "$url" "$dest" || die "拉取 $url @ $ref 失败"
  fi
}
