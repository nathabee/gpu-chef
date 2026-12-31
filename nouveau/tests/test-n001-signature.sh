#!/usr/bin/env bash
# Synthetic fixture only; no real driver, no real key, no root operations.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../scripts/deploy" && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
cd "$T"
printf '\177ELFsynthetic-module-test' > payload
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj '/CN=N001 test only' -keyout key.pem -out cert.pem 2>/dev/null
openssl x509 -in cert.pem -outform DER -out cert.der
openssl cms -sign -binary -in payload -signer cert.pem -inkey key.pem -outform DER -out sig.der -nocerts -noattr -md sha256
python3 - <<'PY'
import pathlib, struct
payload = pathlib.Path('payload').read_bytes()
sig = pathlib.Path('sig.der').read_bytes()
end = struct.pack('>8BI', 0,0,2,0,0,0,0,0,len(sig)) + b'~Module signature appended~\n'
pathlib.Path('valid.ko').write_bytes(payload + sig + end)
pathlib.Path('tampered.ko').write_bytes(payload[:-1] + b'x' + sig + end)
pathlib.Path('unsigned.ko').write_bytes(payload)
PY
python3 "$HERE/verify-signature.py" valid.ko cert.der
if python3 "$HERE/verify-signature.py" tampered.ko cert.der; then
    echo 'ERROR: tampered fixture accepted' >&2; exit 1
fi
if python3 "$HERE/verify-signature.py" unsigned.ko cert.der; then
    echo 'ERROR: unsigned fixture accepted' >&2; exit 1
fi
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj '/CN=Different test' -keyout wrong.key -out wrong.pem 2>/dev/null
openssl x509 -in wrong.pem -outform DER -out wrong.der
if python3 "$HERE/verify-signature.py" valid.ko wrong.der; then
    echo 'ERROR: wrong certificate accepted' >&2; exit 1
fi
echo 'PASS: valid, tampered, unsigned and wrong-certificate fixtures'
