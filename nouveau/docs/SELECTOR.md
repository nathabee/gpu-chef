# Shared Nouveau driver selector

[Back to Nouveau overview](../README.md) · [Build guide](BUILD.md) · [Validation](VALIDATION.md)

This extends the separately tested [N001 stock deployment](N001-DEPLOY.md)
to the four existing module builds. It does not create another kernel
or another module variant. The original N001 deployment remains available
independently.

## 1. Prepare on the development computer

From the repository root, use the existing shared Build 004 deployment
(`deploy/gpu-chef/BUILD-ID` must be `build004`) and the four already
compiled workspaces. The module builder is not invoked.

```bash
python3 nouveau/tests/test-selector.py
./nouveau/scripts/prepare-selector.sh --check
```

The stock workspace defaults to `nouveau/work/N001-stock-WzFJwe`.
An optional second argument selects a different existing stock workspace
(see [BUILD.md](BUILD.md)). The experimental workspaces must be
`N002-nouveau-fix`, `N003-fermi-core` and `N004-gpuchef-diagnostics`.

The check validates the shared reference, package manifests, tracked
source/provenance checks, module hashes, reference symbol CRCs
(670/679/682/670), unchanged aliases and dependencies, BTF, vermagic and
distinct source versions. For N004 it also reconstructs Build 004 plus the
local diagnostic patch in a private Git index and compares the resulting
source tree. It checks that the original public
certificate matches the Build 004 reference fingerprint. No signing
or deployment occurs during this check.

After a successful check, move the existing selector outside the USB
deployment tree (if present), retaining it as a backup:

```bash
mkdir -p deploy/archive
if [[ -d deploy/gpu-chef/nouveau/selector ]]; then
    backup="$(mktemp -d deploy/archive/selector-before-N004-XXXXXX)" &&
    mv -T deploy/gpu-chef/nouveau/selector "$backup/selector"
fi
```

Then run:

```bash
./nouveau/scripts/prepare-selector.sh --create
```

If creation fails, keep the old selector backup; do not overwrite or
remove it. No kernel module on the laptop has been changed by packaging.

Enter the existing local signing passphrase when prompted. The script
signs stripped copies of the four modules with the existing key,
verifies their CMS signatures, and publishes them together atomically.
Raw build artifacts, private keys, kernel packages and the old N001
deployment are not modified or copied to the USB stick.

Output:

```text
deploy/gpu-chef/nouveau/
├── N001/                         # Previous deployment, unchanged if present
└── selector/
    ├── modules/
    │   ├── stock/nouveau.ko
    │   ├── nouveau-fix/nouveau.ko
    │   ├── nouveau-dkms-fermi-core/nouveau.ko
    │   └── gpuchef-diagnostics/nouveau.ko
    ├── reference/
    ├── scripts/
    │   ├── select.sh
    │   ├── check-abi.py
    │   └── verify-signature.py
    ├── gpuchef-boot.cert.der
    ├── SHA256SUMS
    └── README.md
```

An existing `selector/` destination is never overwritten. Archive it
explicitly before preparing another one. Copy the new selector subtree
to the existing `gpu-chef/nouveau/` directory on the USB stick/laptop.
Archive the old laptop selector before copying so old and new manifests
are not mixed.
For a first deployment consult the shared
[development guide](../../docs/DEVELOPMENT.md).
Do not overwrite historical laptop benchmarks.

## 2. First check on the laptop

```bash
cd ~/gpu-chef/nouveau/selector
sha256sum --strict -c SHA256SUMS
bash scripts/select.sh --status
sudo bash scripts/select.sh --check gpuchef-diagnostics
```

The check requires the reference laptop PCI/subsystem IDs, original
Build 004 package and module hash, target kernel, lockdown, Secure Boot
and previously enrolled certificate. A successful CMS signature check
does not by itself establish kernel trust or hardware safety.

The selector recognizes the positive MOK enrollment message even when
mokutil returns a nonzero exit status. It refuses to proceed when
enrollment is not confirmed.

Experimental selections are refused when custom Nouveau module/boot
options or the external nouveau-dynclockd service are detected. This is
a guard for the initial default-mode test, not a guarantee of harmless
register initialization. Do not start a governor, manually select a
P-state, add LAB options or change the GRUB command line for this test.

## 3. Select a driver for the next boot

**Before applying anything, verify an actually bootable alternate GRUB
entry or Build 004 with Nouveau temporarily blacklisted.** See the
[N001 recovery procedure](N001-DEPLOY.md#5-switch-back-to-the-original-packaged-module).

The two external comparison builds have already booted and completed
a benchmark. The next test is N004, which starts from Build 004 and
adds only the [local thermal diagnostics](N004-DIAGNOSTICS.md).
An additional MMIO read is present, so the first boot remains experimental.
Do not enable reclocking.

```bash
sudo bash scripts/select.sh --apply gpuchef-diagnostics --experimental
```

Type the exact variant name when prompted. The tested N001 mechanism
for backup, managed override, depmod, initramfs regeneration and recovery
is reused; the separate module/ABI/signature checks are extended to each
variant. The currently running driver is not unloaded. On success
review the output and reboot manually. On failure **do not reboot**
until recovery has been confirmed.

All choices:

| Name | Purpose | Apply command |
|---|---|---|
| `original` | Packaged Build 004 driver | `sudo bash scripts/select.sh --apply original` |
| `stock` | Separately built stock driver (N001) | `sudo bash scripts/select.sh --apply stock` |
| `nouveau-fix` | N002 experimental comparison | `sudo bash scripts/select.sh --apply nouveau-fix --experimental` |
| `nouveau-dkms-fermi-core` | N003 reduced experimental comparison | `sudo bash scripts/select.sh --apply nouveau-dkms-fermi-core --experimental` |
| `gpuchef-diagnostics` | N004 local thermal diagnostics | `sudo bash scripts/select.sh --apply gpuchef-diagnostics --experimental` |

For each command, run `--check NAME` first.

After boot, run `--status` and the diagnostic checks in section 4 of
[N001 deployment](N001-DEPLOY.md#4-verify-the-running-driver). Use
[validation](VALIDATION.md) for recording benchmark evidence. The on-disk
selection and running srcversion are displayed separately. For N004, collect
[thermal logs](N004-DIAGNOSTICS.md#evidence-to-collect-after-approved-deployment)
before running an extended benchmark.

## 4. Rollback

Return to the original driver after the comparison:

```bash
sudo bash scripts/select.sh --check original &&
sudo bash scripts/select.sh --apply original
```

Confirm by entering `original` and reboot manually after success.
The original selection validates the original packaged module separately,
so a damaged experimental module in the bundle does not prevent this
rollback. If the bundle itself is unavailable, the
[N001 manual recovery path](N001-DEPLOY.md#manual-recovery) still applies.
No Secure Boot changes are required.

## 5. Verification scope

The selector regression test executes a relocated copy on a temporary
synthetic system, exercising the real signature and CRC checks with
synthetic keys and modules. It covers check-only behavior, positive MOK
output with nonzero status, invalid MOK, custom boot options, missing
experimental opt-in, cancelled confirmation, switches, simulated
initramfs failure/restore, corrupted artifacts, and original rollback.
It does not run privileged operations or compile any real module.

The expanded N004 selector and import check have synthetic coverage. N004
signing, installation and hardware validation remain to be performed
on the development computer and laptop. No automatic reclocking
experiment is authorized by the selector.
