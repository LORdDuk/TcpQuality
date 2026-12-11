#!/usr/bin/env bash
# ningyvu 于 2026-12-01 修改，以接入 tcpquality.org 报告服务。
# LORdDuk 于 2026-12-11 基于 ningyvu/TcpQuality 优化。
#
# TcpQuality 默认入口。
#   bash <(curl -fsSL https://raw.githubusercontent.com/LORdDuk/TcpQuality/main/runTcpQuality.sh)
#
# 默认进入临时 Debian rootfs + chroot 后运行 runTcpQuality-core.sh。
# 使用 --no-rootfs 可直接在宿主环境运行 core，便于调试。
#

set -Eeuo pipefail

RAW_BASE="${TCPQUALITY_RAW_BASE:-https://raw.githubusercontent.com/LORdDuk/TcpQuality/main}"
case "$RAW_BASE" in
  http://*|https://*) ;;
  *)
    echo "[!] TCPQUALITY_RAW_BASE 非法，已回退到项目 GitHub 源" >&2
    RAW_BASE="https://raw.githubusercontent.com/LORdDuk/TcpQuality/main"
    ;;
esac
RAW_BASE="${RAW_BASE%/}"
export TCPQUALITY_RAW_BASE="$RAW_BASE"
if [ -z "${TCPQUALITY_ROOTFS_SOURCE_ORDER:-}" ]; then
  case "$RAW_BASE" in
    *tcpquality.ibsgss.uk*)
      export TCPQUALITY_ROOTFS_SOURCE_ORDER="ibsgss github"
      ;;
    *githubusercontent.com*|*github.com*)
      export TCPQUALITY_ROOTFS_SOURCE_ORDER="github ibsgss"
      ;;
    *)
      export TCPQUALITY_ROOTFS_SOURCE_ORDER="ibsgss github"
      ;;
  esac
fi
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd || printf '.')
LOCAL_ROOTFS="$SCRIPT_DIR/runTcpQuality-rootfs.sh"
LOCAL_CORE="$SCRIPT_DIR/runTcpQuality-core.sh"
ORIGINAL_ARGS=("$@")
NO_ROOTFS=0
KEEP_ROOTFS=0
ROOTFS_DEBUG=0
ALLOW_SPEEDTEST_STAGED=0
CACHE_ROOTFS=0
CACHE_DIR="${TCPQUALITY_ROOTFS_CACHE_DIR:-}"
CLEAN_CACHE=0
ROOTFS_DISTRO="${TCPQUALITY_ROOTFS_DISTRO:-debian}"
ROOTFS_EXTRA_ARGS=()
CORE_ARGS=()
TEMP_DIR=""

usage() {
  cat <<'EOF'
用法:
  bash runTcpQuality.sh [入口选项] [主脚本参数]

入口选项:
  --no-rootfs          不使用 rootfs，直接在宿主环境运行检测 core
  --rootfs-distro NAME rootfs 类型：debian 或 alpine，默认 debian
  --debug-rootfs       保留临时 rootfs，便于调试
  --cache-rootfs       缓存已校验的 rootfs 压缩包以加速后续运行
  --cache-dir DIR      指定 rootfs 缓存目录（默认 /var/cache/tcpquality）
  --clean-cache        清理本地 rootfs 缓存
  --allow-speedtest-staged
                       兼容旧版参数（当前测速已不修改宿主 qdisc/ifb）

主脚本参数:
  其余参数会原样透传给 runTcpQuality-core.sh。例如 -v4、--intl、--all。
EOF
}

cleanup() {
  [ -n "${TEMP_DIR:-}" ] && [ -d "$TEMP_DIR" ] && rm -rf -- "$TEMP_DIR"
}
trap cleanup EXIT

while [ "$#" -gt 0 ]; do
  case "$1" in
    --no-rootfs)
      NO_ROOTFS=1
      shift
      ;;
    --rootfs-distro)
      [ "$#" -ge 2 ] || { echo "[X] --rootfs-distro 缺少参数" >&2; exit 1; }
      ROOTFS_DISTRO="$2"
      shift 2
      ;;
    --debug-rootfs)
      ROOTFS_DEBUG=1
      KEEP_ROOTFS=1
      shift
      ;;
    --allow-speedtest-staged)
      ALLOW_SPEEDTEST_STAGED=1
      shift
      ;;
    --cache-rootfs)
      CACHE_ROOTFS=1
      shift
      ;;
    --cache-dir)
      [ "$#" -ge 2 ] || { echo "[X] --cache-dir 缺少参数" >&2; exit 1; }
      CACHE_DIR="$2"
      CACHE_ROOTFS=1
      shift 2
      ;;
    --clean-cache)
      CLEAN_CACHE=1
      shift
      ;;
    --rootfs-help)
      if [ -f "$LOCAL_ROOTFS" ]; then
        exec bash "$LOCAL_ROOTFS" --help
      fi
      usage
      exit 0
      ;;
    -h|--help)
      CORE_ARGS+=("--help")
      NO_ROOTFS=1
      shift
      ;;
    --)
      shift
      CORE_ARGS+=("$@")
      break
      ;;
    *)
      CORE_ARGS+=("$1")
      shift
      ;;
  esac
done

case "$ROOTFS_DISTRO" in
  debian|alpine) ;;
  *) echo "[X] --rootfs-distro 只能是 debian 或 alpine" >&2; exit 1 ;;
esac

run_core_direct() {
  local core="$LOCAL_CORE"
  if [ ! -f "$core" ]; then
    TEMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/tcpquality-entry.XXXXXX")
    core="$TEMP_DIR/runTcpQuality-core.sh"
    curl -fsSL --retry 3 --connect-timeout 15 --max-time 120 \
      "$RAW_BASE/runTcpQuality-core.sh" -o "$core"
    chmod 0755 "$core"
  fi
  if [ "${#CORE_ARGS[@]}" -gt 0 ]; then
    exec bash "$core" "${CORE_ARGS[@]}"
  fi
  exec bash "$core"
}

run_rootfs() {
  local runner="$1"
  shift
  if [ "${#CORE_ARGS[@]}" -gt 0 ]; then
    exec bash "$runner" "$@" -- "${CORE_ARGS[@]}"
  fi
  exec bash "$runner" "$@" --
}

if [ "$NO_ROOTFS" -eq 1 ] || [ "${TCPQUALITY_INSIDE_ROOTFS:-0}" -eq 1 ]; then
  run_core_direct
fi

if [ "$(uname -s)" != Linux ]; then
  echo "[!] rootfs/chroot 仅支持 Linux，当前系统将直接运行 core" >&2
  run_core_direct
fi

if [ "$(id -u)" -ne 0 ]; then
  if command -v sudo >/dev/null 2>&1; then
    TEMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/tcpquality-entry.XXXXXX")
    temp_entry="$TEMP_DIR/runTcpQuality.sh"
    is_regular_script=0
    case "$0" in
      /dev/fd/*|/proc/self/fd/*|/proc/*/fd/*) is_regular_script=0 ;;
      *) [ -f "$0" ] && [ -r "$0" ] && is_regular_script=1 ;;
    esac
    if [ "$is_regular_script" -eq 1 ]; then
      cat "$0" > "$temp_entry"
    else
      command -v curl >/dev/null 2>&1 || {
        echo "[X] 无法复制管道中的脚本且缺少 curl，请使用 root 运行或先下载后再 sudo bash" >&2
        exit 1
      }
      curl -fsSL --retry 3 --connect-timeout 15 --max-time 120 \
        "$RAW_BASE/runTcpQuality.sh" -o "$temp_entry"
    fi
    chmod 0755 "$temp_entry"
    sudo_env_args=()
    while IFS= read -r env_name; do
      case "$env_name" in
        TCPQUALITY_*|GET_NODES_URL|TERM|LANG|LC_ALL|TMPDIR|HTTP_PROXY|HTTPS_PROXY|NO_PROXY|ALL_PROXY|http_proxy|https_proxy|no_proxy|all_proxy)
          sudo_env_args+=("${env_name}=${!env_name}")
          ;;
      esac
    done < <(compgen -e)
    if [ "${#ORIGINAL_ARGS[@]}" -gt 0 ]; then
      exec sudo env ${sudo_env_args[@]+"${sudo_env_args[@]}"} bash -c '
        dir=$1
        script=$2
        shift 2
        trap "rm -rf -- \"$dir\"" EXIT
        exec bash "$script" "$@"
      ' bash "$TEMP_DIR" "$temp_entry" "${ORIGINAL_ARGS[@]}"
    fi
    exec sudo env ${sudo_env_args[@]+"${sudo_env_args[@]}"} bash -c '
      dir=$1
      script=$2
      shift 2
      trap "rm -rf -- \"$dir\"" EXIT
      exec bash "$script" "$@"
    ' bash "$TEMP_DIR" "$temp_entry"
  fi
  echo "[X] 默认 rootfs 模式需要 root 权限；请使用 root 运行，或加 --no-rootfs 直接运行宿主模式" >&2
  exit 1
fi

ROOTFS_EXTRA_ARGS+=(--distro "$ROOTFS_DISTRO")
[ "$KEEP_ROOTFS" -eq 1 ] && ROOTFS_EXTRA_ARGS+=(--keep)
[ "$ALLOW_SPEEDTEST_STAGED" -eq 1 ] && ROOTFS_EXTRA_ARGS+=(--allow-speedtest)
[ "$CACHE_ROOTFS" -eq 1 ] && ROOTFS_EXTRA_ARGS+=(--cache-rootfs)
[ -n "$CACHE_DIR" ] && ROOTFS_EXTRA_ARGS+=(--cache-dir "$CACHE_DIR")
[ "$CLEAN_CACHE" -eq 1 ] && ROOTFS_EXTRA_ARGS+=(--clean-cache)

if [ -f "$LOCAL_ROOTFS" ] && [ -f "$LOCAL_CORE" ]; then
  export TCPQUALITY_CORE_SCRIPT="$LOCAL_CORE"
  [ -r "$SCRIPT_DIR/tcpquality-tcpinfo.c" ] &&
    export TCPQUALITY_TCP_INFO_SOURCE="$SCRIPT_DIR/tcpquality-tcpinfo.c"
  [ -r "$SCRIPT_DIR/tcpquality-retrans-seq.bt" ] &&
    export TCPQUALITY_RETRANS_TRACE_SCRIPT_SOURCE="$SCRIPT_DIR/tcpquality-retrans-seq.bt"
  [ -r "$SCRIPT_DIR/tcpquality-retrans-skb.bt" ] &&
    export TCPQUALITY_RETRANS_TRACE_FALLBACK_SCRIPT_SOURCE="$SCRIPT_DIR/tcpquality-retrans-skb.bt"
  run_rootfs "$LOCAL_ROOTFS" "${ROOTFS_EXTRA_ARGS[@]}"
fi

TEMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/tcpquality-entry.XXXXXX")
rootfs_runner="$TEMP_DIR/runTcpQuality-rootfs.sh"
core_script="$TEMP_DIR/runTcpQuality-core.sh"
curl -fsSL --retry 3 --connect-timeout 15 --max-time 120 \
  "$RAW_BASE/runTcpQuality-rootfs.sh" -o "$rootfs_runner"
curl -fsSL --retry 3 --connect-timeout 15 --max-time 120 \
  "$RAW_BASE/runTcpQuality-core.sh" -o "$core_script"
chmod 0755 "$rootfs_runner" "$core_script"
export TCPQUALITY_CORE_SCRIPT="$core_script"
run_rootfs "$rootfs_runner" "${ROOTFS_EXTRA_ARGS[@]}"
