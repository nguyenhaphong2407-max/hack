#!/usr/bin/env bash
# Inject FFNheTam.dylib vào IPA giải mã, ký ldid, repack.
# Chạy: ./inject_ipa.sh FreeFire_decrypted.ipa FFNheTam.dylib FreeFire_mod.ipa
set -euo pipefail

IPA="$1"
DYLIB="$2"
OUT="$3"

[ -f "$IPA" ] || { echo "[fail] IPA not found: $IPA"; exit 1; }
[ -f "$DYLIB" ] || { echo "[fail] dylib not found: $DYLIB"; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "[1/7] unzip"
unzip -q "$IPA" -d "$WORK"

APP=$(find "$WORK/Payload" -maxdepth 1 -name '*.app' | head -1)
[ -n "$APP" ] || { echo "[fail] no .app in Payload"; exit 1; }
APP_NAME=$(basename "$APP")
BIN_NAME="${APP_NAME%.app}"
BIN="$APP/$BIN_NAME"
[ -f "$BIN" ] || { echo "[fail] no binary at $BIN"; exit 1; }
DYLIB_NAME=$(basename "$DYLIB")

echo "[2/7] extract entitlements"
ENT="$WORK/entitlements.plist"
if command -v ldid >/dev/null 2>&1; then
    ldid -e "$BIN" > "$ENT" 2>/dev/null || true
elif command -v codesign >/dev/null 2>&1; then
    codesign -d --entitlements :- "$BIN" > "$ENT" 2>/dev/null || true
fi
if [ ! -s "$ENT" ]; then rm -f "$ENT"; fi
[ -f "$ENT" ] && echo "    entitlements saved" || echo "    no entitlements"

echo "[3/7] check FairPlay"
cat > "$WORK/check_fp.py" <<'PY'
import sys
try:
    import lief
except ImportError:
    print("    LIEF missing - skip cryptid check")
    sys.exit(0)
path = sys.argv[1]
try:
    obj = lief.parse(path)
except Exception as e:
    print("    parse error:", e)
    sys.exit(0)
if obj is None:
    print("    parse returned None")
    sys.exit(0)

def is_fat(o):
    try:
        return isinstance(o, lief.MachO.FatBinary)
    except Exception:
        return hasattr(o, "__iter__") and not hasattr(o, "add_library")

def check_one(b):
    enc = getattr(b, "encryption_info", None)
    if not enc:
        return False
    if isinstance(enc, (list, tuple)):
        for e in enc:
            if getattr(e, "crypt_id", 0) != 0:
                return True
        return False
    return getattr(enc, "crypt_id", 0) != 0

if is_fat(obj):
    enc = any(check_one(b) for b in obj)
else:
    enc = check_one(obj)

if enc:
    print("    [fail] FairPlay encrypted (cryptid != 0)")
    sys.exit(2)
print("    cryptid = 0 - decrypted, OK")
sys.exit(0)
PY
if ! python3 "$WORK/check_fp.py" "$BIN"; then
    echo "[fail] IPA is FairPlay encrypted or LIEF error"
    echo "       Dùng IPA đã giải mã FairPlay (decrypted)."
    exit 1
fi

echo "[4/7] copy dylib"
cp "$DYLIB" "$APP/"

echo "[5/7] remove old signature"
if command -v codesign >/dev/null 2>&1; then
    codesign --remove-signature "$BIN" 2>/dev/null || true
fi

echo "[6/7] inject LC_LOAD_DYLIB"
cat > "$WORK/inject_lief.py" <<'PY'
import sys, lief
bin_path, dylib_name = sys.argv[1], sys.argv[2]
lib_path = f"@executable_path/{dylib_name}"
try:
    obj = lief.parse(bin_path)
except Exception as e:
    print("    LIEF parse error:", e)
    sys.exit(1)
if obj is None:
    print("    LIEF parse returned None")
    sys.exit(1)

def is_fat(o):
    try:
        return isinstance(o, lief.MachO.FatBinary)
    except Exception:
        return hasattr(o, "__iter__") and not hasattr(o, "add_library")

def add_one(b):
    try:
        existing = [lib.name for lib in b.libraries]
    except Exception:
        existing = []
    if lib_path not in existing:
        b.add_library(lib_path)
        return True
    return False

try:
    if is_fat(obj):
        count = 0
        for b in obj:
            if add_one(b):
                count += 1
        obj.write(bin_path)
        print(f"    slices updated: {count}")
    else:
        add_one(obj)
        obj.write(bin_path)
except Exception as e:
    print("    LIEF write error:", e)
    sys.exit(1)
print("    added:", lib_path)
PY
if ! python3 "$WORK/inject_lief.py" "$BIN" "$DYLIB_NAME"; then
    echo "    LIEF inject failed - trying insert_dylib"
    if command -v insert_dylib >/dev/null 2>&1; then
        insert_dylib --strip-codesig --inplace "@executable_path/$DYLIB_NAME" "$BIN"
    else
        echo "[fail] inject failed (LIEF + insert_dylib unavailable)"
        exit 1
    fi
fi

echo "[7/7] sign + repack"
if command -v ldid >/dev/null 2>&1; then
    if [ -f "$ENT" ]; then
        ldid -S"$ENT" "$BIN" || ldid -S "$BIN"
    else
        ldid -S "$BIN"
    fi
    ldid -S "$APP/$DYLIB_NAME"
    echo "    signed binary + dylib"
else
    echo "    [warn] ldid missing - ESign sẽ ký khi cài"
fi

rm -f "$OUT"
(cd "$WORK" && zip -qry "$OUT" Payload)
echo "[ok] $OUT"
