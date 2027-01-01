#!/usr/bin/env python3
"""Port the exact xnderv clock patch preimage to Build004.

Do not change the intended patched code. The local kernel already has the
separate 'err' variables for voltage and fan-speed lowering. Only the deleted
lines and old-side coordinates of the affected base.c hunk are adjusted.
Two P-state validation hunks are removed only if their full postimages
are already present in Build004 (strict reverse checks).
"""
import re
import subprocess
import sys
from pathlib import Path


def port(text):
    start_marker = "--- a/nvkm/subdev/clk/base.c\n+++ b/nvkm/subdev/clk/base.c\n"
    if text.count(start_marker) != 1:
        raise ValueError("Unexpected clock file section")
    start = text.index(start_marker)
    end = text.find("\n--- a/", start + len(start_marker))
    if end == -1:
        end = len(text)
    else:
        end += 1
    section = text[start:end]
    header = "@@ -184,34 +419,78 @@\n"
    if section.count(header) != 1:
        raise ValueError("Unexpected clock hunk header")
    hstart = section.index(header)
    hend = section.find("\n@@ ", hstart + len(header))
    if hend == -1:
        hend = len(section)
    else:
        hend += 1
    hunk = section[hstart:hend]
    old = (
        '-\t\tret = nvkm_volt_set_id(volt, cstate->voltage,\n'
        '-\t\t\t\t       pstate->base.voltage, clk->temp, -1);\n'
        '-\t\tif (ret && ret != -ENODEV)\n'
        '-\t\t\tnvkm_error(subdev, "failed to lower voltage: %d\\n", ret);\n'
    )
    new = (
        '-\t\tint err = nvkm_volt_set_id(volt, cstate->voltage,\n'
        '-\t\t\t\t\t   pstate->base.voltage, clk->temp, -1);\n'
        '-\n'
        '-\t\tif (err && err != -ENODEV)\n'
        '-\t\t\tnvkm_error(subdev, "failed to lower voltage: %d\\n", err);\n'
    )
    old_fan = (
        '-\t\tret = nvkm_therm_cstate(therm, pstate->fanspeed, -1);\n'
        '-\t\tif (ret && ret != -ENODEV)\n'
        '-\t\t\tnvkm_error(subdev, "failed to lower fan speed: %d\\n", ret);\n'
    )
    new_fan = (
        '-\t\tint err = nvkm_therm_cstate(therm, pstate->fanspeed, -1);\n'
        '-\n'
        '-\t\tif (err && err != -ENODEV)\n'
        '-\t\t\tnvkm_error(subdev, "failed to lower fan speed: %d\\n", err);\n'
    )
    if hunk.count(old) != 1 or hunk.count(old_fan) != 1:
        raise ValueError("Unexpected lower-voltage/fan preimage")
    adapted = (hunk.replace(old, new).replace(old_fan, new_fan)
               .replace(header, "@@ -184,36 +419,78 @@\n"))

    def side(h, signs):
        return "".join(line[1:] for line in h.splitlines(keepends=True)
                       if line.startswith(signs))

    # The additions and shared context must remain byte-identical.
    if side(hunk, ("+", " ")) != side(adapted, ("+", " ")):
        raise ValueError("Unexpected change to the intended patched code")
    if len(side(adapted, ("-", " ")).splitlines()) != 36:
        raise ValueError("Unexpected old-side line count")
    if len(side(adapted, ("+", " ")).splitlines()) != 78:
        raise ValueError("Unexpected new-side line count")

    # Later old-side offsets shift by the two blank lines already in Build004.
    # New-side offsets remain untouched.
    tail = re.sub(r"(?m)^@@ -(\d+)(,\d+)? \+", 
                  lambda m: f"@@ -{int(m[1]) + 2}{m[2] or ''} +",
                  section[hend:])
    return text[:start] + section[:hstart] + adapted + tail + text[end:]


def omit_existing_pstate(text, src):
    """The two exact P-state validation hunks are already in Build004."""
    marker = "--- a/nvkm/subdev/clk/base.c\n+++ b/nvkm/subdev/clk/base.c\n"
    if text.count(marker) != 1:
        raise ValueError("Unexpected clock file section")
    start = text.index(marker)
    end = text.find("\n--- a/", start + len(marker))
    end = len(text) if end == -1 else end + 1
    section = text[start + len(marker):end]
    hunks = re.split(r"(?m)(?=^@@ )", section)
    expected = {"@@ -475,6 +1079,7 @@": 1,
                "@@ -482,12 +1087,14 @@": 2}
    seen = set()
    shift = 0
    kept = []
    actual = (src / "drivers/gpu/drm/nouveau/nvkm/subdev/clk/base.c").read_text()
    for hunk in hunks:
        if not hunk:
            continue
        header = hunk.splitlines()[0]
        if header in expected:
            if header in seen:
                raise ValueError("Duplicate P-state hunk")
            post = "".join(line[1:] for line in hunk.splitlines(keepends=True)
                           if line.startswith(("+", " ")))
            if actual.count(post) != 1:
                raise ValueError("P-state postimage is not uniquely present: " + header)
            check = subprocess.run(
                ["git", "-C", str(src), "apply", "--reverse", "--check",
                 "--index", "-p1", "--directory=drivers/gpu/drm/nouveau", "-"],
                input=marker + hunk, text=True, capture_output=True)
            if check.returncode:
                raise ValueError("P-state reverse check failed: " + check.stderr)
            seen.add(header)
            shift += expected[header]
            print("Already present (exact postimage + reverse check): " + header)
            continue
        if not hunk.startswith("@@ "):
            raise ValueError("Unexpected hunk data")
        if shift:
            hunk = re.sub(r"^@@ -(\d+)(,\d+)? \+",
                          lambda m: f"@@ -{int(m[1]) + shift}{m[2] or ''} +",
                          hunk, count=1)
        kept.append(hunk)
    if seen != set(expected) or shift != 3:
        raise ValueError("Unexpected P-state hunk selection")
    return text[:start] + marker + "".join(kept) + text[end:]


def main():
    if len(sys.argv) != 4:
        sys.exit("Usage: port-n002-clock.py ORIGINAL.patch ADAPTED.patch SRC")
    source, dest, src = map(Path, sys.argv[1:])
    if source.resolve() == dest.resolve() or dest.exists() or dest.is_symlink():
        sys.exit("Refusing to overwrite the original or an existing adapted patch")
    text = source.read_bytes().decode("utf-8")
    try:
        result = omit_existing_pstate(port(text), src.resolve())
    except ValueError as exc:
        sys.exit(f"N002 port refused: {exc}")
    with dest.open("xb") as f:
        f.write(result.encode("utf-8"))
    print("N002 port v2: error-handling preimage adapted; verified existing P-state fix retained.")


if __name__ == "__main__":
    main()
