#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP_TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/tcpquality-smoke.XXXXXX")
export TMPDIR="$TMP_TEST_DIR"
cleanup() {
  rm -rf -- "$TMP_TEST_DIR"
}
trap cleanup EXIT

fail() {
  echo "[FAIL] $*" >&2
  exit 1
}

echo "[1/7] Syntax check (bash -n)"
for f in \
  "$ROOT_DIR/runTcpQuality.sh" \
  "$ROOT_DIR/runTcpQuality-beta.sh" \
  "$ROOT_DIR/runTcpQuality-rootfs.sh" \
  "$ROOT_DIR/runTcpQuality-core.sh" \
  "$ROOT_DIR/tests/smoke.sh"; do
  bash -n "$f"
done

echo "[2/7] Help CLI checks"
bash "$ROOT_DIR/runTcpQuality.sh" --help >/dev/null
bash "$ROOT_DIR/runTcpQuality-rootfs.sh" --help >/dev/null

echo "[3/7] JSON extraction helpers (jq & sed fallback)"
compact_json="$TMP_TEST_DIR/compact.json"
pretty_json="$TMP_TEST_DIR/pretty.json"
error_json="$TMP_TEST_DIR/error.json"

cat > "$compact_json" <<'EOF'
{"id":"rep123","url":"https://tcpquality.org/r/rep123","todayUses":12,"totalUses":345,"rankUpdated":false,"rankRejectReason":"rate_limited"}
EOF

cat > "$pretty_json" <<'EOF'
{
  "id": "rep456",
  "url": "https://tcpquality.org/r/rep456",
  "todayUses": 0,
  "totalUses": 999,
  "rankUpdated": true,
  "rankRejectReason": ""
}
EOF

cat > "$error_json" <<'EOF'
{
  "error": "",
  "message": "invalid payload"
}
EOF

(
  export TCPQUALITY_SOURCE_ONLY=1
  # shellcheck source=/dev/null
  source "$ROOT_DIR/runTcpQuality-core.sh"

  check_json_suite() {
    local mode="$1"
    [ "$(json_extract_string "$compact_json" '.id' 's/.*"id"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p')" = "rep123" ] || fail "$mode compact id"
    [ "$(json_extract_scalar "$compact_json" '.todayUses' 's/.*"todayUses"[[:space:]]*:[[:space:]]*([0-9]+).*/\1/p')" = "12" ] || fail "$mode compact todayUses"
    [ "$(json_extract_scalar "$compact_json" '.rankUpdated' 's/.*"rankUpdated"[[:space:]]*:[[:space:]]*(true|false).*/\1/p')" = "false" ] || fail "$mode compact rankUpdated"
    [ "$(json_extract_string "$pretty_json" '.id' 's/.*"id"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p')" = "rep456" ] || fail "$mode pretty id"
    [ "$(json_extract_string "$pretty_json" '.url' 's/.*"url"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p')" = "https://tcpquality.org/r/rep456" ] || fail "$mode pretty url"
    [ "$(json_extract_scalar "$pretty_json" '.todayUses' 's/.*"todayUses"[[:space:]]*:[[:space:]]*([0-9]+).*/\1/p')" = "0" ] || fail "$mode pretty todayUses"
    [ "$(json_extract_scalar "$pretty_json" '.rankUpdated' 's/.*"rankUpdated"[[:space:]]*:[[:space:]]*(true|false).*/\1/p')" = "true" ] || fail "$mode pretty rankUpdated"
    [ "$(json_extract_string "$error_json" 'if (.error // "") != "" then .error elif (.message // "") != "" then .message else empty end' 's/.*"(error|message)"[[:space:]]*:[[:space:]]*"([^"]+)".*/\2/p')" = "invalid payload" ] || fail "$mode error message"
  }

  if builtin command -v jq >/dev/null 2>&1; then
    check_json_suite "jq"
  fi

  command() {
    if [ "${1:-}" = "-v" ] && [ "${2:-}" = "jq" ]; then
      return 1
    fi
    builtin command "$@"
  }
  check_json_suite "sed"
)

echo "[4/7] Domestic progress atomic write"
(
  export TCPQUALITY_SOURCE_ONLY=1
  # shellcheck source=/dev/null
  source "$ROOT_DIR/runTcpQuality-core.sh"
  export TCPQUALITY_DOMESTIC_SPEEDTEST_PROGRESS="$TMP_TEST_DIR/nested/dir/progress.txt"
  speedtest_write_domestic_progress 3 9 "北京" "电信"
  [ -f "$TCPQUALITY_DOMESTIC_SPEEDTEST_PROGRESS" ] || fail "progress file missing"
  [ "$(cat "$TCPQUALITY_DOMESTIC_SPEEDTEST_PROGRESS")" = "3|9|北京|电信" ] || fail "progress content mismatch"
  leftover=$(find "$TMP_TEST_DIR/nested/dir" -name '*.tmp*' | wc -l | tr -d ' ')
  [ "$leftover" = "0" ] || fail "leftover tmp progress file"
)

echo "[5/7] Foreground cleanup trap on EXIT and SIGINT"
marker_exit="$TMP_TEST_DIR/cleanup_exit.marker"
marker_int="$TMP_TEST_DIR/cleanup_int.marker"
(
  export TCPQUALITY_SOURCE_ONLY=1
  # shellcheck source=/dev/null
  source "$ROOT_DIR/runTcpQuality-core.sh"
  speedtest_cleanup() {
    printf 'cleaned\n' > "$marker_exit"
  }
  exit 0
)
[ -f "$marker_exit" ] || fail "cleanup_result_dir did not run speedtest_cleanup on EXIT"

set +e
bash -c '
  export TCPQUALITY_SOURCE_ONLY=1
  marker=$2
  source "$1"
  speedtest_cleanup() {
    printf "cleaned\n" > "$marker"
  }
  kill -INT $$
' _ "$ROOT_DIR/runTcpQuality-core.sh" "$marker_int"
int_rc=$?
set -e
[ "$int_rc" -ne 0 ] || fail "SIGINT test unexpectedly returned 0"
[ -f "$marker_int" ] || fail "cleanup_result_dir did not run speedtest_cleanup on SIGINT"

echo "[6/7] CLI upload flags & curl_with_v4_fallback"
(
  export TCPQUALITY_SOURCE_ONLY=1
  # shellcheck source=/dev/null
  source "$ROOT_DIR/runTcpQuality-core.sh"

  UPLOAD_REPORT=1
  REPORT_UPLOAD_FORCED_OFF=0
  parse_args --no-upload
  [ "$UPLOAD_REPORT" -eq 0 ] && [ "$REPORT_UPLOAD_FORCED_OFF" -eq 1 ] || fail "--no-upload failed"

  UPLOAD_REPORT=1
  REPORT_UPLOAD_FORCED_OFF=0
  parse_args --no-rank-upload
  [ "$UPLOAD_REPORT" -eq 0 ] && [ "$REPORT_UPLOAD_FORCED_OFF" -eq 1 ] || fail "--no-rank-upload failed"

  curl() {
    if [ "${1:-}" = "-4" ]; then
      printf '000'
      return 7
    fi
    printf '200'
    return 0
  }
  code=$(curl_with_v4_fallback -sS https://example.invalid)
  [ "$code" = "200" ] || fail "curl_with_v4_fallback returned '$code' instead of '200'"
)

echo "[7/7] C helper compilation check (if gcc available)"
if command -v gcc >/dev/null 2>&1; then
  gcc -O2 -Wall -Wextra -Werror -fPIC -shared -Wl,-z,now \
    -o "$TMP_TEST_DIR/libtcpquality-tcpinfo.so" \
    "$ROOT_DIR/tcpquality-tcpinfo.c" -ldl -pthread
  test -s "$TMP_TEST_DIR/libtcpquality-tcpinfo.so" || fail "compiled .so is empty"
else
  echo "  (skipped: gcc not installed)"
fi

echo "[PASS] All smoke tests passed"
