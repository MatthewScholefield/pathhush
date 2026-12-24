#!/bin/sh
set -eu

ROOT=$(mktemp -d "${TMPDIR:-/tmp}/pathhush-test.XXXXXX")
trap 'chmod -R u+rwx "$ROOT" 2>/dev/null || true; rm -rf "$ROOT"' EXIT HUP INT TERM
export PATHHUSH_ROOT="$ROOT/vault"
unset PREFIX  # Termux behavior is tested separately below
BIN="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)/pathhush"

"$BIN" init >/dev/null
VAULT="$PATHHUSH_ROOT/u$(id -u)"
[ -x "$VAULT" ] && [ -w "$VAULT" ]
if [ "$(id -u)" -eq 0 ]; then
  [ -z "$("$BIN" list)" ]
fi

if [ "$(id -u)" -ne 0 ]; then
  [ ! -r "$VAULT" ]
  if ls "$VAULT" >/dev/null 2>&1; then
    echo "FAIL: vault should not be listable" >&2
    exit 1
  fi
fi

PATH_VALUE=$(printf '%s\n' 'test-secret-value' | "$BIN" create OPENAI_API_KEY --stdin 2>/dev/null)
[ -f "$PATH_VALUE" ]
[ "$(cat "$PATH_VALUE")" = 'test-secret-value' ]

ARG_PATH=$("$BIN" create ARG_SECRET "from-argument" 2>/dev/null)
[ "$(cat "$ARG_PATH")" = 'from-argument' ]

ENVFILE="$ROOT/.env"
printf 'OTHER=value\n' > "$ENVFILE"
ENV_PATH=$(printf '%s\n' 'env-value' | "$BIN" create ENV_SECRET --stdin --env-file "$ENVFILE" 2>/dev/null)
grep -F "ENV_SECRET_FILE=$ENV_PATH" "$ENVFILE" >/dev/null

if [ "$(id -u)" -ne 0 ]; then
  if "$BIN" list >/dev/null 2>&1; then echo "FAIL: list should require root" >&2; exit 1; fi
  if "$BIN" remove OPENAI_API_KEY >/dev/null 2>&1; then echo "FAIL: remove should require root" >&2; exit 1; fi
fi

if "$BIN" path OPENAI_API_KEY >/dev/null 2>&1; then echo "FAIL: path command should not exist" >&2; exit 1; fi
if "$BIN" env OPENAI_API_KEY >/dev/null 2>&1; then echo "FAIL: env command should not exist" >&2; exit 1; fi

# Root CI can exercise administrative enumeration/removal directly.
if [ "$(id -u)" -eq 0 ]; then
  EXPECTED=$(printf '%s\n' "$ARG_PATH" "$ENV_PATH" "$PATH_VALUE")
  [ "$("$BIN" list)" = "$EXPECTED" ]
  [ "$(CDPATH= cd -- "$ROOT" && PATHHUSH_ROOT=vault "$BIN" list)" = "$EXPECTED" ]
  "$BIN" remove OPENAI_API_KEY >/dev/null
  [ ! -e "$PATH_VALUE" ]
  "$BIN" remove ARG_SECRET >/dev/null
  "$BIN" remove ENV_SECRET >/dev/null
  [ -z "$("$BIN" list)" ]
fi

# Termux: vault under $PREFIX, no root needed for setup, enumeration only from a terminal.
unset PATHHUSH_ROOT
export PREFIX="$ROOT/com.termux/files/usr"
"$BIN" doctor >/dev/null
TERMUX_VAULT="$PREFIX/var/lib/pathhush/u$(id -u)"
TERMUX_PATH=$("$BIN" create TERMUX_SECRET termux-value 2>/dev/null)
[ "$(dirname "$TERMUX_PATH")" = "$TERMUX_VAULT" ]
[ "$(cat "$TERMUX_PATH")" = 'termux-value' ]
if [ "$(id -u)" -ne 0 ]; then
  [ ! -r "$TERMUX_VAULT" ]
  if command -v setsid >/dev/null 2>&1; then
    if setsid -w "$BIN" list >/dev/null 2>&1; then echo "FAIL: list should need a terminal" >&2; exit 1; fi
    if setsid -w "$BIN" remove TERMUX_SECRET >/dev/null 2>&1; then echo "FAIL: remove should need a terminal" >&2; exit 1; fi
    [ -f "$TERMUX_PATH" ]
  fi
fi

echo "All Pathhush tests passed."
