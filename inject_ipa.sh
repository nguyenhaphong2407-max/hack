#!/usr/bin/env bash
# Inject FFNheTam.dylib vào IPA giải mã, ký ldid, repack.
# Chay: ./inject_ipa.sh FreeFire_decrypted.ipa FFNheTam.dylib FreeFire_mod.ipa
set -euo pipefail
IPA="$1"; DYLIB="$2"; OUT="$3"
[ -f "$IPA" ] && [ -f "$DYLIB" ] || { echo "[fail] input missing"; exit 1; }
WORK="$(mktemp -d)"; trap "rm -rf $WORK" EXIT
echo "[1/5] unzip"; unzip -q "$IPA" -d "$WORK"
APP=$(find "$WORK/Payload" -maxdepth 1 -name '*.app' | head -1)
[ -n "$APP" ] || { echo "[fail] no .app"; exit 1; }
BIN="$APP/$(basename "$APP" .app)"
echo "[2/5] copy dylib"; cp "$DYLIB" "$APP/"
echo "[3/5] inject LC_LOAD_DYLIB"
python3 - "$BIN" "$(basename $DYLIB)" <<'PY'
import sys, lief
b = lief.parse(sys.argv[1])
b.add_library(f"@executable_path/{sys.argv[2]}")
b.write(sys.argv[1])
print("    added")
PY
echo "[4/5] sign"
command -v ldid >/dev/null && { ldid -S "$BIN"; ldid -S "$APP/$(basename $DYLIB)"; } || echo "    [warn] ldid missing"
echo "[5/5] repack"
rm -f "$OUT"; (cd "$WORK" && zip -qry "$OUT" Payload)
echo "[ok] $OUT"
