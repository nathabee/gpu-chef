# N001 — Stock Nouveau deployment and driver selection

[Back to Nouveau overview](../README.md) · [Build guide](BUILD.md)

This procedure applies to the unchanged Build 004 source built as an
external module for the reference HP laptop. It is not a deployment
procedure for the experimental N002 or N003 drivers. For the new
comparison workflow, see the [shared driver selector](SELECTOR.md).

## 1. Prepare the deployment on the development computer

From the repository root, use the actual N001 workspace containing a
completed stock module build. The following path is the original tested
workspace; substitute the stock rebuild directory described in the
[build guide](BUILD.md#2-choose-a-variant) if producing a fresh stock build.

```bash
./nouveau/scripts/prepare-deploy.sh --check nouveau/work/N001-stock-WzFJwe
```

The check compares the reference artifact hashes, package manifest,
configuration, tracked source blobs, 670 imported symbol CRCs, vermagic,
dependencies and aliases. A different srcversion is reported separately.
This mode neither signs a module nor creates the deployment.

If the check succeeds:

```bash
./nouveau/scripts/prepare-deploy.sh --create nouveau/work/N001-stock-WzFJwe
```

The script verifies the local signing key and certificate, copies the
module, removes DWARF debug information from the copy, checks BTF and
symbol versions, signs using the Build 004 digest and verifies the
attached CMS signature against the public certificate. Use the existing
local key and its passphrase; do not include credentials in commands,
logs or project Git. The original module and reference packages are
untouched. CMS verification does not by itself prove kernel trust.

The produced directory is:

```text
deploy/gpu-chef/nouveau/N001/
├── modules/stock/nouveau.ko
├── gpuchef-boot.cert.der
├── reference/
├── scripts/select.sh
├── scripts/verify-signature.py
├── README.md
└── SHA256SUMS
```

Create the common kernel deployment first using the
[shared development guide](../../docs/DEVELOPMENT.md).
Then add the Nouveau deployment as described here. Recreating the common
deployment later can archive the combined directory. The N001 creation
script also refuses to overwrite an existing N001 directory; explicitly
archive it before creating another.

Copy the combined `deploy/gpu-chef/` folder to the USB stick and merge
or copy it carefully to `~/gpu-chef/` on the laptop, retaining historical
benchmarks and prior deployments. Never copy the private signing key.
For an already installed Build 004 system, only the new N001 subtree is
needed for a driver-only test.

## 2. Verify on the laptop

```bash
cd ~/gpu-chef/nouveau/N001
sha256sum --strict -c SHA256SUMS
bash scripts/select.sh --status
sudo bash scripts/select.sh --check stock
```

The selector verifies the device identity, installed reference module,
package and module hashes, Secure Boot, MOK enrollment, vermagic,
symbol versions, signature and the presence of an alternative kernel
with its initramfs.

**Known selector issue:** the initially published version of
`nouveau/scripts/deploy/select.sh` aborts when `mokutil --test-key`
returns a nonzero exit status even if its output confirms that the
certificate is already enrolled. The tested laptop used a corrected
selector and regenerated manifest. Before distributing a new deployment,
verify that the repository script handles that case and still rejects
unconfirmed enrollment. If the check fails, stop and correct the source
workflow; do not re-enroll an already trusted certificate, disable Secure
Boot or bypass the integrity checks.

**Before applying:** verify an actually bootable fallback in GRUB.
An alternative kernel and initramfs on disk are not proof that they boot.
On this Intel/NVIDIA system, a previously verified Build 004 boot with
the temporary parameter `module_blacklist=nouveau` can also be a recovery
path. Keep Secure Boot enabled. Do not proceed without a working fallback.

## 3. Select N001 for the next boot

After successful verification:

```bash
sudo bash scripts/select.sh --apply stock
```

Confirm by entering `stock`. The selector saves the previous initramfs
and any managed override under
`/var/backups/gpuchef/nouveau/7.0.0-999-generic/`.

It adds only the managed module:

```text
/lib/modules/7.0.0-999-generic/updates/gpuchef/nouveau.ko
```

The legacy `gpuchef` component in this system path is intentional; the
USB and laptop project directory is named `gpu-chef`. The packaged
`kernel/drivers/gpu/drm/nouveau/nouveau.ko.zst` remains intact.

The selector runs depmod, regenerates the target initramfs and verifies
the selected path. In case of a detected failure it attempts recovery
from its backups. If any step fails, do not reboot until the previous
selection and initramfs have been recovered. There is no live module
unload and no automatic reboot.

Reboot manually after reviewing a successful result.

## 4. Verify the running driver

After reboot:

```bash
uname -r
mokutil --sb-state
sudo cat /sys/kernel/security/lockdown
cat /proc/sys/kernel/tainted
bash scripts/select.sh --status
glxinfo -B
DRI_PRIME=pci-0000_09_00_0 glxinfo -B
sudo journalctl -b -k --no-pager | \
    grep -Ei 'nouveau|module verification|signature|lockdown'
```

The on-disk selection displayed by modinfo is distinct from the version
currently loaded in the kernel. Use the running srcversion and the
[validation reference values](VALIDATION.md#n001--hardware-validation)
to distinguish the two. The external module can set the out-of-tree
taint flag despite having an accepted signature.

Run the benchmarks and stability checks in [validation](VALIDATION.md).

## 5. Switch back to the original packaged module

```bash
sudo bash scripts/select.sh --check original &&
sudo bash scripts/select.sh --apply original
```

Confirm with `original`. This removes the managed override and rebuilds
the module index and initramfs. Reboot manually only after the operation
has completed successfully, then repeat the running-driver checks.

### Manual recovery

If Build 004 fails to boot, select the previously verified fallback in
GRUB. Run the normal original-driver selection when possible.
If the selector is unavailable, the following commands restore only the
known managed override for the target release; check that this is the
GPU-Chef-managed file before removing it.

```bash
sudo rm -f /lib/modules/7.0.0-999-generic/updates/gpuchef/nouveau.ko
sudo depmod -a 7.0.0-999-generic &&
sudo update-initramfs -u -k 7.0.0-999-generic &&
modinfo -k 7.0.0-999-generic -n nouveau
```

The original package module path must be shown and all commands must
succeed before rebooting. If recovery fails, use the saved initramfs
backup and investigate before continuing.

## 6. Experimental variants

The current tested selector supports `stock` and `original` only.
Do not place N002 or N003 modules in the stock slot or run an upstream
installer as a substitute for reviewed deployment support. See the
[release criteria](VALIDATION.md#research-and-release-criteria).

Repository-relative links in this guide are intended for the source
repository; a standalone deployment may not contain the linked pages.
