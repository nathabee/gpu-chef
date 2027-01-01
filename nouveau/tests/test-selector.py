#!/usr/bin/env python3
"""Exercise a relocated copy of the selector with a synthetic system and certificates."""
from pathlib import Path
import hashlib
import os
import shutil
import struct
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent.parent / "scripts" / "deploy"
REL = "7.0.0-999-generic"
VER = "7.0.0-999.61~24.04.1"
COMMIT = "51512a652ba2030254811cb1a5467cce265b1a5d"
variants = {"stock": (670, "A"*23), "nouveau-fix": (679, "B"*23),
            "nouveau-dkms-fermi-core": (682, "C"*23), "gpuchef-diagnostics": (670, "E"*23)}
original_src = "D"*23


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(data)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def cmd(args, **kw):
    return subprocess.run(args, check=True, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, text=True, **kw)


with tempfile.TemporaryDirectory(prefix="gpuchef-selector-test-") as tmp:
    t = Path(tmp)
    root = t / "bundle"
    sysroot = t / "system"
    modroot = sysroot / "lib/modules" / REL
    override = modroot / "updates/gpuchef/nouveau.ko"
    original = modroot / "kernel/drivers/gpu/drm/nouveau/nouveau.ko.zst"
    boot = sysroot / "boot"
    initrd = boot / f"initrd.img-{REL}"
    write(original, "original")
    write(initrd, f"usr/lib/modules/{REL}/kernel/drivers/gpu/drm/nouveau/nouveau.ko.zst\n")
    initrd_original = initrd.read_bytes()
    write(boot / "vmlinuz-7.0.0-56-generic", "fallback")
    write(boot / "initrd.img-7.0.0-56-generic", "fallback")
    write(boot / "grub/grub.cfg", "linux /vmlinuz quiet splash\n")
    write(sysroot / "sys/class/dmi/id/product_name", "HP 15 Notebook PC\n")
    for field, value in {"vendor":"0x10de", "device":"0x1140",
                         "subsystem_vendor":"0x103c", "subsystem_device":"0x2212"}.items():
        write(sysroot / "sys/bus/pci/devices/0000:09:00.0" / field, value+"\n")
    write(sysroot / "sys/kernel/security/lockdown", "none [integrity] confidentiality\n")
    write(sysroot / "sys/module/nouveau/srcversion", original_src+"\n")
    write(sysroot / "proc/sys/kernel/tainted", "0\n")
    write(sysroot / "proc/cmdline", "BOOT_IMAGE=test quiet splash\n")
    ref = root / "reference"
    all_versions = [f"0x{i+1:08x}\tsymbol_{i:04d}\n" for i in range(683)]
    write(ref / "Module.symvers", "".join(x.rstrip()+"\tvmlinux\tEXPORT_SYMBOL\n" for x in all_versions))
    write(ref / "original.modversions", "".join(all_versions[:670]))
    write(ref / "original.sha256", f"{sha(original)}  {original.name}\n")
    write(ref / "original.srcversion", original_src+"\n")
    write(ref / "source-commit", COMMIT+"\n")
    write(ref / "vermagic", REL+" SMP modversions\n")
    write(ref / "original.alias", "pci:v000010DE\n")
    write(ref / "original.depends", "ttm\n")
    write(ref / "variants.tsv", "variant\tsrcversion\timports\n"+"".join(
        f"{v}\t{src}\t{n}\n" for v,(n,src) in variants.items()))
    cert = root / "gpuchef-boot.cert.der"
    key = t / "key.pem"
    pem = t / "cert.pem"
    cmd(["openssl","req","-x509","-newkey","rsa:2048","-nodes","-days","1",
         "-subj","/CN=selector test","-keyout",str(key),"-out",str(pem)])
    cmd(["openssl","x509","-in",str(pem),"-outform","DER","-out",str(cert)])
    fp = cmd(["openssl","x509","-inform","DER","-in",str(cert),"-noout",
              "-fingerprint","-sha256"]).stdout.strip().split("=")[1].replace(":","")
    for v,(n,src) in variants.items():
        # N003 has one removed import and 13 new ones, like the real build.
        version_lines = all_versions[1:683] if v=="nouveau-dkms-fermi-core" else all_versions[:n]
        write(ref / f"{v}.modversions", "".join(version_lines))
        payload = t / "payload"
        payload.write_bytes(b"\x7fELF"+v.encode()+b"\n")
        sigfile = t / "sig"
        cmd(["openssl","cms","-sign","-binary","-in",str(payload),
             "-signer",str(pem),"-inkey",str(key),"-outform","DER",
             "-out",str(sigfile),"-nocerts","-noattr","-md","sha256"])
        data = sigfile.read_bytes()
        dest = root / "modules" / v / "nouveau.ko"
        dest.parent.mkdir(parents=True)
        dest.write_bytes(payload.read_bytes()+data+
                         struct.pack(">8BI",0,0,2,0,0,0,0,0,len(data))+
                         b"~Module signature appended~\n")
    scripts=root/"scripts"; scripts.mkdir()
    for name in ("verify-signature.py","check-abi.py"):
        shutil.copyfile(HERE/name,scripts/name)
    # Relocate the test copy ONLY. Production code has no writable path overrides.
    selector=(HERE/"select-variants.sh").read_text()
    replacements = {
        "SYS=/sys":f"SYS={sysroot}/sys", "PROC=/proc":f"PROC={sysroot}/proc",
        "BOOT=/boot":f"BOOT={boot}", 'MODROOT="/lib/modules/$REL"':f'MODROOT="{modroot}"',
        "LOCKDIR=/run/lock":f"LOCKDIR={sysroot}/run/lock",
        'BACKUP_ROOT="/var/backups/gpuchef/nouveau/$REL"':f'BACKUP_ROOT="{sysroot}/backups"',
        "SYMVERS_HASH=3558c2fc3a439b3f8806533559bb9d5bfb12efb7751f62ed32e2d44999cd941c":
            f"SYMVERS_HASH={sha(ref/'Module.symvers')}",
        "CERT_FP=72FAD92AD9133099C6597411441D0F3DD4511ABA398EE2DE7D8359B95B5E21CE":f"CERT_FP={fp}",
        "[[ $EUID -eq 0 ]]":"[[ $EUID -eq $(id -u) ]]",
    }
    for old,new in replacements.items():
        assert selector.count(old)==1, old
        selector=selector.replace(old,new)
    select=scripts/"select.sh"; write(select,selector)
    write(root/"README.md","synthetic fixture")
    def manifest():
        write(root/"SHA256SUMS","".join(f"{sha(p)}  {p.relative_to(root)}\n"
            for p in sorted(root.rglob("*")) if p.is_file() and p.name!="SHA256SUMS"))
    manifest()
    binpath=t/"bin"; binpath.mkdir()
    mock=r'''#!/usr/bin/env python3
import os,sys,pathlib
from pathlib import Path
name=Path(sys.argv[0]).name
a=sys.argv[1:]
r=Path(os.environ["BUNDLE"]); m=Path(os.environ["MODROOT"]); b=Path(os.environ["BOOT"])
rel="7.0.0-999-generic"
override=m/"updates/gpuchef/nouveau.ko"
orig=m/"kernel/drivers/gpu/drm/nouveau/nouveau.ko.zst"
def variant(p):
    data=Path(p).read_bytes()
    if data==b"original": return "original"
    return data[4:].split(b"\n",1)[0].decode()
def src(v):
    return {"original":"D","stock":"A","nouveau-fix":"B","nouveau-dkms-fermi-core":"C","gpuchef-diagnostics":"E"}[v]*23
if name=="uname": print(rel)
elif name=="dpkg": print("amd64")
elif name=="dpkg-query": print("7.0.0-999.61~24.04.1")
elif name=="mokutil":
    if a==["--sb-state"]: print("SecureBoot enabled")
    else:
        print(a[1]+(" is NOT enrolled" if os.environ.get("BAD_MOK") else " is already enrolled"))
        sys.exit(1)
elif name=="modinfo":
    if "-n" in a: print(override if override.exists() else orig)
    else:
        v=variant(a[-1]); vals={"name":"nouveau","srcversion":src(v),"vermagic":rel+" SMP modversions","alias":"pci:v000010DE","depends":"ttm","signer":"selector test"}
        if "-F" in a: print(vals[a[a.index("-F")+1]])
        else:
            for k,val in vals.items(): print(k+": "+val)
elif name=="modprobe":
    if a==["-c"]:
        if os.environ.get("CUSTOM_OPTIONS"): print("options nouveau config=NvClkMode=auto")
    else: print((r/"reference"/(variant(a[-1])+".modversions")).read_text(),end="")
elif name=="systemctl": sys.exit(1)
elif name=="depmod": pass
elif name=="update-initramfs":
    p=b/f"initrd.img-{rel}"
    p.write_text("bad partial initramfs\n" if os.environ.get("FAIL_INITRD") else "usr/lib/modules/"+rel+"/"+("updates/gpuchef/nouveau.ko" if override.exists() else "kernel/drivers/gpu/drm/nouveau/nouveau.ko.zst")+"\n")
    if os.environ.get("FAIL_INITRD"): sys.exit(1)
elif name=="lsinitramfs": print(Path(a[0]).read_text(),end="")
else: sys.exit("Unexpected command "+name)
'''
    for name in ["uname","dpkg","dpkg-query","mokutil","modinfo","modprobe",
                 "systemctl","depmod","update-initramfs","lsinitramfs"]:
        f=binpath/name; write(f,mock); f.chmod(0o755)
    env={**os.environ,"PATH":str(binpath)+":"+os.environ["PATH"],"BUNDLE":str(root),
         "MODROOT":str(modroot),"BOOT":str(boot)}
    def run(args,success=True,confirmation="",**extra):
        p=subprocess.run(["bash",str(select),*args],input=confirmation+"\n",text=True,
                         capture_output=True,env={**env,**extra})
        assert (p.returncode==0)==success, (args,p.returncode,p.stdout,p.stderr)
        return p.stdout+p.stderr

    assert "Running variant: original" in run(["--status"])
    for v in variants:
        run(["--check",v])
    assert not override.exists() and initrd.read_bytes()==initrd_original
    print("PASS: all candidates check; positive MOK message with exit 1 accepted; no system changes")
    assert "MOK enrollment not confirmed" in run(["--check","stock"],False,BAD_MOK="1")
    assert "Custom Nouveau modprobe options detected" in run(["--check","nouveau-dkms-fermi-core"],False,CUSTOM_OPTIONS="1")
    assert "requires --experimental" in run(["--apply","nouveau-fix"],False)
    assert "requires --experimental" in run(["--apply","gpuchef-diagnostics"],False)
    assert "Custom Nouveau modprobe options detected" in run(["--check","gpuchef-diagnostics"],False,CUSTOM_OPTIONS="1")
    run(["--apply","nouveau-dkms-fermi-core","--experimental"],False,confirmation="cancel")
    assert not override.exists()
    print("PASS: rejection of bad MOK, custom options, missing opt-in and cancelled confirmation")
    run(["--apply","stock"],confirmation="stock")
    assert override.read_bytes()==(root/"modules/stock/nouveau.ko").read_bytes()
    previous=initrd.read_bytes()
    assert "Previous selection and initramfs restored" in run(["--apply","nouveau-dkms-fermi-core","--experimental"],False,confirmation="nouveau-dkms-fermi-core",FAIL_INITRD="1")
    assert override.read_bytes()==(root/"modules/stock/nouveau.ko").read_bytes()
    assert initrd.read_bytes()==previous
    print("PASS: switch to stock; previous override and initramfs restored after simulated failure")
    run(["--apply","nouveau-dkms-fermi-core","--experimental"],confirmation="nouveau-dkms-fermi-core")
    assert override.read_bytes()==(root/"modules/nouveau-dkms-fermi-core/nouveau.ko").read_bytes()
    run(["--apply","nouveau-fix","--experimental"],confirmation="nouveau-fix")
    assert override.read_bytes()==(root/"modules/nouveau-fix/nouveau.ko").read_bytes()
    # N004 must preserve the previous module/initramfs on a failed switch.
    previous=initrd.read_bytes()
    assert "Previous selection and initramfs restored" in run(
        ["--apply","gpuchef-diagnostics","--experimental"],False,
        confirmation="gpuchef-diagnostics",FAIL_INITRD="1")
    assert override.read_bytes()==(root/"modules/nouveau-fix/nouveau.ko").read_bytes()
    assert initrd.read_bytes()==previous
    out=run(["--apply","gpuchef-diagnostics","--experimental"],confirmation="gpuchef-diagnostics")
    assert override.read_bytes()==(root/"modules/gpuchef-diagnostics/nouveau.ko").read_bytes()
    assert "On-disk selection: gpuchef-diagnostics" in out
    assert "Running variant: original" in out  # No simulated reboot yet.
    write(sysroot/"sys/module/nouveau/srcversion",variants["gpuchef-diagnostics"][1]+"\n")
    assert "Running variant: gpuchef-diagnostics" in run(["--status"])
    print("PASS: N004 switch, simulated failure recovery and running variant identification")
    # Corrupted sibling must not prevent returning to the packaged original.
    bad=root/"modules/stock/nouveau.ko"
    bad.write_bytes(b"corrupted")
    run(["--check","nouveau-fix"],False)
    run(["--apply","original"],confirmation="original")
    assert not override.exists() and initrd.read_bytes()==initrd_original
    assert sha(original)==(ref/"original.sha256").read_text().split()[0]
    print("PASS: all experimental switches; transport damage rejected; original rollback still works")
    # Rehashed tampered signature and mismatching CRC are separately rejected.
    payload=root/"modules/nouveau-fix/nouveau.ko"
    data=payload.read_bytes()
    payload.write_bytes(data+b"x")
    manifest()
    out=run(["--check","nouveau-fix"],False)
    assert "Signature verification failed" in out
    # A bad CRC cannot pass even if the manifest has been regenerated.
    verf=ref/"nouveau-dkms-fermi-core.modversions"
    verf.write_text("".join(sorted(verf.read_text().replace(
        "0x00000002","0xdeadbeef",1).splitlines(keepends=True))))
    manifest()
    assert "ABI verification failed" in run(["--check","nouveau-dkms-fermi-core"],False)
    print("PASS: tampered signature and invalid CRC rejected despite regenerated manifest")
    # N004 must match the original import set exactly, not only its count.
    verf=ref/"gpuchef-diagnostics.modversions"
    verf.write_text("".join(all_versions[1:671]))
    manifest()
    assert "differs from the original import set" in run(["--check","gpuchef-diagnostics"],False)
    print("PASS: N004 rejects a different import set with 670 valid CRCs")
    print("All tests used a synthetic system; no real kernel or privileged operations.")
