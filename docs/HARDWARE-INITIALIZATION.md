# GPU-Chef — Hardware initialization and firmware investigation

**Status:** Research hypothesis and controlled test plan, 2027-01-01.  
**Scope:** HP 15-r102ng platform, SATA/AHCI, system BIOS, EC, ACPI and shared GPU initialization questions.

See [development](DEVELOPMENT.md), [laptop](LAPTOP.md), and [validation](VALIDATION.md) for the existing project infrastructure. GF117-specific thermal evidence and register interpretation are maintained in [GF117 thermal research](../nouveau/docs/GF117-THERMAL.md).

## 1. Reference platform

| Item | Reference |
| --- | --- |
| Notebook | HP 15-r102ng, K1H38EA#ABD |
| Mainboard | Compal ZS050 LA-A992P Rev. 1.0 |
| System BIOS | F.23, 2014-09-19 |
| Processor / integrated GPU | Intel Core i3-4005U / HD Graphics 4400 |
| Discrete GPU | NVIDIA GeForce 820M, GF117M, PCI ID 10de:1140, subsystem 103c:2212 |
| GPU PCI address / VBIOS | 0000:09:00.0 / 75.17.7f.00.04 |
| Storage | Acer SA100 480 GB SSD; optical drive removed |
| OS | Xubuntu 24.04.5 LTS |
| Kernel | Build 004, 7.0.0-999-generic |
| Reference source | 51512a652ba2030254811cb1a5467cce265b1a5d |
| Secure Boot | Enabled; lockdown integrity |

Build 004 and its signed reference packages must remain unchanged. The two research areas use the same kernel baseline and deployment infrastructure.

## 2. Different kinds of persistent and runtime state

A register is an access interface, not necessarily a writable storage cell. The origin, access type, lifetime, reset domain and initialization owner of each value must be identified before interpreting it.

| State | Typical origin | What a BIOS setup defaults operation may change |
| --- | --- | --- |
| Physical hardware and programmed eFuses | Silicon manufacture, factory configuration, board wiring | Does not rewire hardware or restore physically programmed fuses |
| System BIOS executable firmware | Platform flash memory | Normally does not rewrite the firmware image |
| UEFI setup/NVRAM configuration | OEM defaults and saved configuration | May restore some settings; exact scope is model/firmware-specific |
| GPU VBIOS | Option ROM or platform-supplied image | Normally not reflashed; execution or selection may vary with boot configuration |
| EC state and configuration | Embedded controller firmware, runtime state and possibly nonvolatile data | May change indirectly; an EC/power reset is a separate operation |
| PCI config and MMIO state | Silicon reset defaults, firmware and OS/driver initialization | Can change indirectly when initialization is repeated with different inputs |
| OS and driver configuration | Storage, boot parameters, modules and userspace | Not restored by a BIOS setup reset |

A warm reboot, full shutdown/power cycle, BIOS setup defaults, EC reset, firmware recovery/reflash and OS reinstall are different experiments. Do not combine them in the first comparison. Do not clear Secure Boot keys, reset TPM ownership, flash a BIOS, or write device registers as part of this plan.

For NVIDIA PFUSE, see [GF117 thermal research](../nouveau/docs/GF117-THERMAL.md#2-register-and-source-reference). An observed fuse value can depend on whether the access path is functioning correctly. A changed readout after a reset would warrant investigation; it would not itself establish that the physical fuse had been rewritten.

## 3. SATA evidence and interpretation

The board has a main SATA connection and a physically identified Slimline SATA connector formerly occupied by a HLDS GU90N DVD drive. The exact mapping of that connector to a chipset/HBA port must still be confirmed. The optical drive previously made mechanical noises under Windows, but a working second SATA port has not been documented.

| Observation | Value |
| --- | --- |
| AHCI PCI device | 0000:00:1f.2 (vendor/device ID to capture again) |
| AHCI version | 1.3 |
| Kernel report | 1/2 ports implemented (port mask 0x1) |
| ata1 | SATA link up 6.0 Gbps |
| ata2 | DUMMY |
| PCI config PCS (0x92, 16-bit) | 0x8101 |
| PCI config SCLKGC (0x94, 32-bit) | 0x0e000183 |
| PCI config SCLKGC2 (0x98, 32-bit) | 0x21dc0220 |

The behavior was observed on kernels 6.8.0-163, 7.0.0-56 and Build 004. No manual AHCI register changes or BIOS update have been performed. A BIOS setup-defaults experiment was subsequently completed; see below.

### BIOS setup-defaults control experiment (2027-01-01)

The laptop booted the same Build 004 and N004 diagnostic module after
restoring BIOS setup defaults. Secure Boot remained enabled. The shared
hardware diagnostic snapshots reported the same PCS value (0x8101) and
effective AHCI port map (0x1); the GF117 fuse gate was also unchanged.
This did not resolve either observed issue. Variable ACPI hashes,
temperatures and journal counts do not establish a common cause.

Use the [shared diagnostics](HARDWARE-DIAGNOSTICS.md) for capture procedures
and the [GF117 thermal report](../nouveau/docs/GF117-THERMAL.md) for GPU
measurements. The experiment is a completed control, not a reason to repeat
BIOS resets.

### 3.1 Where is the second port?

AHCI 1.3.1 specifies the global host registers relative to the AHCI MMIO base (ABAR). These offsets are **not** offsets in PCI configuration space.

| Register | Offset relative to ABAR | Purpose |
| --- | --- | --- |
| CAP | 0x00 | Host capabilities, including port-count field NP |
| PI | 0x0c | Bit mask of ports exposed to software |
| Port 0 register block | 0x100 | First HBA port |
| Port 1 register block | 0x180 | Second HBA port, if available |

If physical connectors map to ports 0 and 1 and both are exposed, PI would contain bits 0 and 1 (0x3). A mask of 0x1 exposes port 0 only. CAP.NP and PI describe different properties: a controller can support more port slots than the platform exposes. The AHCI specification expressly permits this.

Do not infer that the connector is electrically functional or assigned to port 1 solely from the presence of the socket or the Linux label ata2. Do not read or write the port-specific register block of an unavailable port. Do not force PI to 0x3.

The observed kernel port map may be an effective driver map rather than the untouched firmware value. Compare the initial hardware CAP/PI at the beginning of AHCI probe with the saved and effective map after existing driver quirks. Inspect `ahci_save_initial_config()`, `ahci_intel_pcs_quirk()` and `ata_dummy_port_ops` in the pinned kernel. Any added kernel instrumentation belongs to the general GPU-Chef development workflow.

The chipset-specific MAP/PCS/SCLKGC/SCLKGC2 interpretation must use the exact controller identity and the Mobile 4th Generation Intel Core Processor Family I/O datasheet, not a desktop PCH or newer chipset register map. MAP/PCS are separate from AHCI PI.

## 4. Hypotheses, not diagnoses

| Possibility | Evidence / next discriminator |
| --- | --- |
| Original OEM port policy, board routing or hardware limitation | Confirm controller identity, physical traces/board documentation and a working identical platform |
| Changed or stale firmware settings | Completed setup-defaults comparison did not change the observed SATA port map; investigate other causes |
| Firmware initialization bug or power-management interaction | Compare early CAP/PI/PCI state, boot modes and existing ACPI/EC evidence |
| Linux driver quirk or incorrect register interpretation | Compare initial hardware read with effective driver state and historical code |
| Failed optical drive or physical link | Test a known-good compatible device separately after establishing port exposure |
| GPU sensor/firmware behavior | Investigate independently in the Fermi area; no demonstrated causal link to SATA |
| Unauthorized software or firmware modification | Possible in principle; no project evidence specifically indicates malware. Investigate independently if there are concrete integrity indicators |

Persistent firmware modification can survive OS reinstallation or SSD replacement. A BIOS setup defaults operation restores settings rather than verifying or replacing every firmware byte and is not a malware-removal procedure. Secure Boot validates the applicable boot trust chain; it does not prove that all platform firmware and register values are correct.

The unexpected SATA map and GF117 fuse readout are not indicators of compromise by themselves. There is no confirmed earlier good SATA or NVIDIA thermal baseline to establish a historical change. Do not conclude that the values were modified merely because they differ from our desired values.

## 5. Controlled investigation sequence

The setup-defaults experiment in steps 6--8 has already been completed.
Use the [project roadmap](TODO.md#4-sata2-ahci-and-platform-firmware) for
remaining work. A separate [reference Linux environment](REFERENCE-SYSTEM.md)
is planned independently of SATA2.

1. Preserve the current stable kernel, original Nouveau module, signed packages, logs and a verified boot fallback. Record date, exact hardware and connected devices.
2. Collect current firmware version, all relevant BIOS setup options (photographs if necessary), UEFI boot mode/order, Secure Boot status, existing MOK trust and ACPI tables. Preserve sensitive inventory locally; review before publishing.
3. Record SATA initial/effective map and PCI config registers; capture the same GF117 diagnostic measurements before any firmware intervention. Record the active module and GPU runtime-power state.
4. Repeat measurements on a normal reboot and separately on a full shutdown/startup under the same conditions. Do not infer a complete EC power reset from a normal restart.
5. Inspect historical drivers (approximately 2014–2018) and OEM documentation. Use an isolated, trusted live system only if useful and bootable with Secure Boot; protect the existing installed system. A separately approved reference root may be installed according to the linked reference-system plan. Retain the same hardware configuration. Do not use an unsupported legacy system for regular online activity.
6. If the owner approves and the recovery path has been verified, restore only BIOS setup defaults using the OEM setup interface. First confirm how to restore the previous boot and Secure Boot settings if defaults change them. Do not clear keys or flash firmware. Make this the only variable changed.
7. Boot the same Build 004 and diagnostic module. Recheck Secure Boot/MOK, kernel identity, device mapping, GPU rendering, thermal readings and boot/shutdown behavior. Restore the previous setup if the reference system is degraded.
8. Compare results and decide which subsystem needs further research. A port-map change supports a firmware/state dependency but does not establish a common GPU cause or malicious modification. Unchanged values cannot exclude every firmware issue.
9. Only review targeted driver changes after the relevant hardware access, safety and rollback assumptions have been established.

### 5.1 Read-only baseline commands

Run on the laptop, from a normal working boot. These commands do not change device register values; setup/firmware screenshots and any additional driver-level instrumentation are separate.

```bash
cd ~/gpu-chef
mkdir -p logs
STAMP=$(date +%Y%m%d-%H%M%S)
sudo -v
{
    date -Is
    uname -r
    cat /proc/cmdline
    mokutil --sb-state
    sudo cat /sys/kernel/security/lockdown
    sudo dmidecode -s bios-version
    sudo dmidecode -s bios-release-date
    sudo efibootmgr -v
    lspci -nnk -s 00:1f.2
    lspci -nnk -s 09:00.0
    echo "PCI config: MAP PCS SCLKGC SCLKGC2"
    sudo setpci -s 00:1f.2 90.w 92.w 94.l 98.l
    sudo journalctl -b -k --no-pager |
        grep -Ei 'ahci|ata[0-9]+:|GPU-Chef N004|nouveau.*FAULT'
    cat /sys/bus/pci/devices/0000:09:00.0/power/runtime_status
    if [ -f /sys/module/nouveau/srcversion ]; then
        cat /sys/module/nouveau/srcversion
    fi
    sensors
} 2>&1 | tee "logs/hardware-baseline-${STAMP}.log"
```

The `setpci` arguments above have no assignment operator and are reads only.
The exact controller identity must be checked before interpreting the offsets.
This snapshot does not collect the raw pre-probe AHCI PI register or directly
verify firmware integrity. Avoid raw physical-memory workarounds under lockdown.
Collect the full kernel journal separately if needed for timeline analysis.

Review logs before publishing: boot entries, command line and platform inventory may contain machine-specific identifiers.

## 6. Ownership and acceptance criteria

- General development: SATA/AHCI, BIOS, EC, ACPI, shared kernel and deployment.
- Nouveau development: GF117 thermal diagnostics, clocks, PMU, voltage and GPU/VRAM reclocking. See the [Nouveau overview](../nouveau/README.md).
- Maintain one shared GPU-Chef kernel; use reproducible isolated Nouveau module builds and separately tracked patches. The separate historical Linux reference does not create another maintained GPU-Chef kernel.
- No new high-power GPU state until the thermal measurement and operating limits are appropriately validated.
- Record negative results and unexpected values without forcing the anticipated result.

Open questions: Does a known-good identical HP board report a different SATA map? Is the DVD connector wired to the expected HBA port? Is the GPU's internal temperature path valid on this GF117? Does firmware configuration affect either observed state? No common cause has been established.

## 7. References

- [Intel, Serial ATA AHCI 1.3.1 specification](https://www.intel.com/content/dam/www/public/us/en/documents/technical-specifications/serial-ata-ahci-spec-rev1-3-1.pdf), sections 3.1.1, 3.1.4 and 10.1.1.
- [Intel, Mobile 4th Generation Core Processor Family I/O datasheet, document 329003-003](https://www.intel.com/content/dam/www/public/us/en/documents/datasheets/4th-gen-core-family-mobile-i-o-datasheet.pdf), sections 5.15.3 and 11.1.24–11.1.27.
- [NIST SP 800-193, Platform Firmware Resiliency Guidelines](https://csrc.nist.gov/pubs/sp/800/193/final).
- [Envytools, PFUSE](https://envytools.readthedocs.io/en/latest/hw/bus/pfuse.html) and [PTHERM](https://envytools.readthedocs.io/en/latest/hw/pm/ptherm.html) — reverse-engineering documentation, not a complete NVIDIA GF117 manufacturer specification.

Hardware values and test history are from GPU-Chef's reported laptop measurements. The exact HP F.23 defaults behavior and the cause of the anomalies have not been independently established.
