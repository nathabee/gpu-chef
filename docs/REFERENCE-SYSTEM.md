# GPU-Chef — Independent reference test system

[Roadmap](TODO.md) | [Laptop guide](LAPTOP.md) |
[NVIDIA reference analysis](../nouveau/docs/NVIDIA-REFERENCE.md)

Status: proposed, 1 January 2027. No disk resizing or second installation
has been performed as part of this plan.

## Objective

Observe the original NVIDIA driver on the same GF117 GPU, and compare the
results with the preserved GPU-Chef system. An ordinary virtual machine
without direct GPU access cannot provide an equivalent hardware reference.

The current candidate is Xubuntu/Ubuntu 22.04 LTS with its 5.15 GA kernel
and the distribution's NVIDIA 390.157 packages. Ubuntu publishes both
[nvidia-driver-390](https://packages.ubuntu.com/jammy/nvidia-driver-390)
and [linux-modules-nvidia-390-generic](https://packages.ubuntu.com/jammy/linux-modules-nvidia-390-generic).
The actual installable package/kernel combination and Optimus operation
must be checked in the chosen environment. Using a newer HWE kernel merely
because it is offered is not part of this reference plan.

## Storage and boot options

| Option | Role |
|---|---|
| Existing SSD, separate Linux root partition | Preferred candidate if free space, backups and recovery are adequate |
| External bootable SSD or suitable USB storage | Alternative if partitioning the internal SSD is undesirable |
| Original 750 GB HDD in the optical-drive caddy | Future option; not a prerequisite because SATA2 is currently unavailable |

The existing Acer SA100 SSD is approximately 447 GiB. Reserving about
60--80 GiB for the reference system is a planning estimate, not an instruction
to resize anything. Measure actual occupied/free space and allow sufficient
capacity for logs and the original system first. The two Linux roots must
remain separate; the existing EFI system partition may be shared if its
contents and boot configuration are protected.

## First step: read-only inventory on the laptop

From the existing working boot:

```bash
lsblk -o NAME,PATH,SIZE,FSTYPE,FSAVAIL,FSUSE%,MOUNTPOINTS
df -hT / /boot/efi
findmnt /
findmnt /boot/efi
sudo parted -l
sudo efibootmgr -v
mokutil --sb-state
uname -r
```

Also record the operating boot entry and Nouveau selection using the
existing [laptop](LAPTOP.md) and
[selector](../nouveau/docs/SELECTOR.md) procedures. Keep this inventory local.

## Installation approval gates

Before any partition changes:

- Verify an independent backup of the existing system/data and a usable
  recovery medium. Preserve the signed Build 004 packages, boot configuration,
  existing EFI contents and project logs.
- Confirm the exact target disk, partition table, filesystem, available
  capacity and any encryption or volume-management arrangement.
- Prepare the chosen ISO from an official source, verify its published
  checksum, and boot it in UEFI mode. A live session is useful for inventory;
  persistent driver tests require suitable writable storage.
- Review the intended partition operations before applying them. Do not resize
  a mounted root filesystem. Shrinking a filesystem/partition is not risk-free.
- Use only the agreed new root space. Never select whole-disk erase or format
  the existing Xubuntu root or existing EFI partition.
- Plan for both Ubuntu-family installers potentially using the same
  `EFI/ubuntu` directory and modifying boot entries. Preserve the known-good
  EFI/GRUB configuration and ensure the signed custom kernel remains bootable.
- Keep Secure Boot and the existing MOK trust intact. Do not disable signature
  checks or clear platform keys merely to obtain trace access.

No destructive partitioning or bootloader commands are specified until the
actual layout and backup/recovery steps have been reviewed.

## Reference qualification

After the independently approved installation:

1. Verify that both roots can be booted and that the original Xubuntu root,
   Build 004 and fallback are still accessible with Secure Boot enabled.
2. On the reference root, confirm kernel version, NVIDIA module identity,
   signatures/trust, PCI identity and the device's bound driver before testing.
3. Check basic NVIDIA reporting and actual rendering on the target GPU.
   Optimus support is not guaranteed by a matching PCI ID alone.
4. Proceed with the [NVIDIA reference observation plan](../nouveau/docs/NVIDIA-REFERENCE.md).
5. Return to the preserved GPU-Chef system and verify its baseline again.

The legacy reference is a controlled engineering environment, not a new
GPU-Chef production kernel or a replacement for the existing operating system.
Avoid unrelated workloads and unnecessary network exposure during tests.
