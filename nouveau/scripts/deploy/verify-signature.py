#!/usr/bin/env python3
"""Verify a Linux module's appended CMS signature against exactly one cert."""
import pathlib
import struct
import subprocess
import sys
import tempfile

MAGIC = b"~Module signature appended~\n"

def main():
    if len(sys.argv) != 3:
        raise ValueError("Usage: verify-signature.py module.ko cert.der")
    module, cert = map(pathlib.Path, sys.argv[1:])
    size = module.stat().st_size
    with module.open("rb") as f, tempfile.TemporaryDirectory() as td:
        tail_len = 12 + len(MAGIC)
        if size <= tail_len:
            raise ValueError("Module is too short")
        f.seek(-tail_len, 2)
        tail = f.read(tail_len)
        if tail[12:] != MAGIC:
            raise ValueError("No Linux module signature trailer")
        algo, hash_id, id_type, signer_len, key_id_len, p1, p2, p3, sig_len = struct.unpack(">8BI", tail[:12])
        if id_type != 2 or any((algo, hash_id, signer_len, key_id_len, p1, p2, p3)):
            raise ValueError("Unsupported module signature format")
        payload_len = size - tail_len - sig_len
        if not (0 < sig_len <= 1024 * 1024 and payload_len > 4):
            raise ValueError("Invalid signature length")
        f.seek(payload_len)
        sig = pathlib.Path(td) / "signature.der"
        sig.write_bytes(f.read(sig_len))
        payload = pathlib.Path(td) / "payload"
        f.seek(0)
        if f.read(4) != b"\x7fELF":
            raise ValueError("Expected uncompressed ELF module")
        f.seek(0)
        with payload.open("wb") as out:
            remaining = payload_len
            while remaining:
                chunk = f.read(min(1024 * 1024, remaining))
                if not chunk:
                    raise ValueError("Truncated module")
                out.write(chunk)
                remaining -= len(chunk)
        pem = pathlib.Path(td) / "cert.pem"
        subprocess.run(["openssl", "x509", "-inform", "DER", "-in", str(cert), "-out", str(pem)], check=True)
        subprocess.run(["openssl", "cms", "-verify", "-binary", "-inform", "DER", "-in", str(sig), "-content", str(payload), "-certfile", str(pem), "-nointern", "-noverify", "-out", "/dev/null"], check=True)
        print("CMS signature verified against supplied certificate (not a kernel trust test).")

if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit(f"Signature verification failed: {exc}")
