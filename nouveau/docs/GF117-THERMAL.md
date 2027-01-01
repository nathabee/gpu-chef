# GPU-Chef — GF117 thermal sensor research

**Status:** N004 calibration extension boot-tested and board VBIOS reviewed offline, 2027-01-01; sensor validity unresolved.

[Overview](../README.md) | [N004 implementation](N004-DIAGNOSTICS.md) | [Validation](VALIDATION.md) | [Shared hardware and firmware investigation](../../docs/HARDWARE-INITIALIZATION.md)

## 1. Observed behavior

On the project HP 15-r102ng, the GeForce 820M (GF117/NVD7, 10de:1140, subsystem 103c:2212) renders correctly with Nouveau. CPU core/package temperature and three ACPI thermal zones are exposed, but their values are not proof of the discrete GPU's temperature. A separate Intel HD 4400 temperature reading has not been identified.

N004, based on the unchanged Build 004 driver with diagnostic instrumentation only, was compiled and booted successfully under Secure Boot. Running srcversion: `BCB4706F9E1844CC6FD2BE3`. The module is out-of-tree; taint 4096 was observed.

| Time (2027-01-01, local laptop journal) | Fuse offset 0x1a8 | MMIO 0x20400 | Existing temperature result |
| --- | --- | --- | --- |
| 16:24:47 | 0x00000000 | 0x0000002c (44 decimal) | -19 / ENODEV at hwmon visibility |
| 16:25:43 | 0x00000000 | 0x00000027 (39 decimal) | Not separately reported |
| 16:26:57 | 0x00000000 | 0x00000027 (39 decimal) | Not separately reported |

The driver had both its thermal object and attribute callback at the initial visibility check. Its existing fuse gate rejected the value; this explains why the corresponding temperature attribute was hidden. The register samples are plausible, but they are **not validated GPU temperatures**.

### BIOS setup-defaults control experiment

The same kernel, N004 srcversion and Secure Boot state were retained.
The diagnostics collector recorded the following first samples:

| Observation | Before setup defaults | After setup defaults |
| --- | --- | --- |
| PFUSE 0x1a8 | 0x00000000 | 0x00000000 |
| PTHERM 0x20400 | 0x0000002c (44) | 0x00000036 (54) |
| Existing hwmon result | -19 / ENODEV | -19 / ENODEV |
| AHCI reported port map | 0x1 | 0x1 |

The reset did not change the fuse result or restore GPU hwmon temperature
visibility. CPU and ACPI temperatures were also higher after the reset,
but these readings were not simultaneous with the GPU register samples
and cannot validate GPU temperature accuracy. The unchanged fuse result
does not rule out every firmware or driver initialization issue.
The private snapshots remain under the project's ignored logs directory.

## 2. Register and source reference

Envytools' PFUSE/PTHERM documentation and register database provide a reverse-engineered reference, not a complete GF117 vendor specification. The pinned register database revision used for this interpretation is `f102b82381f3f11cee113d16374c87091db039d9`.

| Address / offset | Name | Interpretation |
| --- | --- | --- |
| PFUSE 0x1a0 | TEMP_CAL_SLOPE_MUL_OFFSET | Factory slope correction |
| PFUSE 0x1a4 | TEMP_CAL_OFFSET_MUL_OFFSET | Factory offset correction |
| PFUSE 0x1a8 | TEMP_CAL_OK | Whether the internal sensor should be used |
| PTHERM MMIO 0x20008 | SENSOR_RAW | 15-bit ADC value and control fields |
| PTHERM MMIO 0x2000c | SENSOR_CALIB_0 | Calibration mode and control fields |
| PTHERM MMIO 0x20010 | SENSOR_SW_CALIB | Software coefficients |
| PTHERM MMIO 0x20014 | SENSOR_HW_CALIB_0 | Effective hardware coefficients |
| PTHERM MMIO 0x2001c | SENSOR_HW_CALIB_1 | Base hardware coefficients |
| PTHERM MMIO 0x20400 | TEMP_HIGH | Integer temperature register |
| PTHERM MMIO 0x20444 | TEMP_LOW | Fractional temperature register; verify applicability |

The first three addresses are **fuse offsets**, not absolute MMIO register addresses. On the GF100-style fuse accessor used by GF117, the driver controls the fuse-access window and reads at 0x21100 plus the offset (for 0x1a8 this is 0x212a8). The accessor temporarily changes access-control registers and restores them while holding its lock; it is not a fuse-programming function. Do not bypass this accessor using raw userspace MMIO.

The pinned source chooses `gf119_therm_new` and `gf100_fuse_new` for the GF117 device. The relevant paths under `drivers/gpu/drm/nouveau/` are:

- `nvkm/engine/device/base.c` (GF117 device table).
- `nvkm/subdev/fuse/gf100.c` (fuse accessor).
- `nvkm/subdev/therm/gf119.c` (GF119 thermal callbacks).
- `nvkm/subdev/therm/g84.c` (sensor setup and temperature gate).
- `nouveau_hwmon.c` (attribute visibility).

`g84_temp_get()` accepts the internal temperature register only when `nvkm_fuse_read(device->fuse, 0x1a8) == 1`. The same condition controls the standard sensor setup in `g84_sensor_setup()`.

The local Ubuntu history is shallow. The upstream history resolves the origin of the gate:

- [2014 sensor setup correction](https://github.com/torvalds/linux/commit/c5b4865e20d47b7ebc1ad78602b744e0b4307224): a calibrated NV92 sensor could be forced to report zero by default software settings. The correction was explicitly conditional on a valid calibration fuse.
- [2014 validity gate](https://github.com/torvalds/linux/commit/3a405258b2baa71e8f042f0b55392d40e3f99f3e): Martin Peres introduced the exact fuse-equals-one test to prevent exposure of non-calibrated internal readings, merged for Linux 3.18. It intentionally replaced the unconditional register read. The commit does not establish whether the GF117 offset is correct.
- [2019 GF117 speedo correction](https://github.com/torvalds/linux/commit/fc782242749fa4235592854fafe1a1297583c1fb): Ilia Mirkin corrected the GF117-specific speedo fuse offset to 0x3a8, using the existing Fermi fuse-read mechanism. This correction is already represented by the GF117 device table's `gf117_volt_new` selection. It is precedent for a chip-specific offset difference, not evidence that the thermal offsets are wrong.

The current N004 source binds `device->pri` to the device's BAR0 resource in
`nvkm/engine/device/base.c`; `nvkm_rd32` accesses that mapping in
`include/nvkm/core/device.h`. The PTHERM reads therefore originate in the
NVIDIA device's register aperture, not the Intel GPU or CPU. This establishes
the addressed device, not the accuracy or identity of the physical sensor
behind the register.

The GF100 fuse accessor reads 0x21100 plus the offset, with access-control
writes restored under a lock. No evidence currently justifies changing that
mechanism or scanning for alternative fuse addresses.

## 3. Existing evidence of sensor activity

N002 (nouveau-fix) produced two useful snapshots before any intentional reclocking:

| Register | Snapshot 1 | Snapshot 2 |
| --- | --- | --- |
| 0x20008 | 0xc00836b4 | 0xc0083682 |
| 0x2000c | 0x00009c40 | 0x00009c40 |
| 0x20400 | 0x0000002f | 0x0000002d |

Using the documented PTHERM field names, 0x20008 indicates the enable bit set, the force-temperature bit clear and a changing raw ADC field (0x36b4 to 0x3682). The calibration-mode register does not indicate the documented software slope/offset override bits or disable bit being set. This is evidence consistent with an active sensor using the hardware-calibration path. It does not validate the accuracy of that calibration or establish that GF117 supports every documented field in the same way.

The N002 raw register reads are not a controlled comparison of the N004 boot and must not be used to calculate temperature accuracy across variants.

### N004 calibration extension: hardware results

Running srcversion `231DB93F0B3E5E6D57A8676`, Build 004, Secure Boot
enabled, 2027-01-01. The NVIDIA renderer remained functional according to
the preceding diagnostic tests. These samples were produced by the existing
sensor setup path, not by a controlled load test.

| Register / fuse offset | 19:04:58 | 19:05:34 |
| --- | --- | --- |
| PFUSE 0x1a0 / 0x1a4 / 0x1a8 | 0 / 0 / 0 | 0 / 0 / 0 |
| PTHERM 0x20400 | 0x2d (45) | 0x2a (42) |
| PTHERM 0x20008 | 0xc0083689 | 0xc0083652 |
| PTHERM 0x2000c | 0x00009c40 | 0x00009c40 |
| PTHERM 0x20010 | 0x00000000 | 0x00000000 |
| PTHERM 0x20014 | 0x05f803b6 | 0x05f803b6 |
| PTHERM 0x2001c | 0x058e0375 | 0x058e0375 |
| Existing hwmon result | -19 / ENODEV | Not separately reported |

Under the pinned reverse-engineered field definitions, the ADC field changes
from 0x3689 to 0x3652, the sensor enable bit is set and the forced-temperature
bit is clear. The calibration disable and software override bits are clear.
The effective slope field is 950 and the base field is 885 (difference +65);
the effective offset field is 1528 and the base field is 1422 (difference
+106). Both differences are nonzero while the two read fuse corrections are
zero. This is inconsistent with a literal application of the documented
base-plus-fuse relation to these samples. It is not proof of an incorrect
fuse read, a correct temperature, or a particular alternative offset. The
field definitions and the origin of the effective coefficients on GF117
remain to be established. The journal includes the known 0x6013d4 PRIVRING
fault; it provides no proof of an additional fault caused by the new reads.

### Thermal consumers and alternative sensor paths

The reviewed N004 archive contains the GF117 device table, fuse, thermal,
VBIOS and I2C implementations, plus hwmon. In `nvkm/subdev/therm/gf119.c`,
GF117 uses the G84 temperature callback and software threshold polling.
In `therm/temp.c`, the alarm callback schedules the next one-second poll
only if the temperature callback returns a nonnegative value. In
`therm/base.c`, automatic fan management is rejected when the callback
reports an invalid sensor. An unconditional success return would therefore
change thermal behavior, not just make a value appear in `sensors`.
This does not establish whether hardware or embedded-controller protection
is active.

The existing `therm/ic.c` path also checks the VBIOS DCB external-device
table (`bios/extdev.c`) for LM89-compatible or ADT7473 monitoring chips,
with a fallback probe list when the VBIOS permits it. Detected clients use
separate I2C hwmon drivers. That path does not replace the internal
`g84_temp_get()` callback. The VBIOS thermal table (`bios/therm.c`) contains
software calibration fields and thermal thresholds; older NV40/NV50
callbacks use those coefficients directly, but G84/GF119 does not.
The actual board VBIOS has now been reviewed offline (see below).

The external [Twilight0 Maxwell fallback](https://github.com/Twilight0/nouveau-dkms/blob/4e0e7702b55de75100bde2c944cef90219ec223b/patches/0030-drm-nouveau-maxwell1-therm-fuse-fallback.patch)
reports a similar symptom on a GM108 board. It changes the GM107-family
callback to accept plausible register values even with a zero fuse; that
patch is not in the Fermi-core series and does not establish GF117
calibration or safe thermal behavior. Do not port it on that basis.

### VBIOS and board topology (offline, 2027-01-01)

The cached NVIDIA VBIOS was exported from the running driver's read-only
`/sys/kernel/debug/dri/2/vbios.rom` interface, after associating card2 with
PCI device 0000:09:00.0. No firmware flash or direct ROM access was needed.
The local backup `backups/vbios/GF117-75.17.7f.00.04.rom` is not a Git artifact.

- SHA256: `86e815f6563f3c06990284a2b0fa60096740a72ff27d67e36649278ddef26fdb`
- Dump size 57,344 bytes; the first PCI ROM image declares 56,832 bytes.
- ROM signature 55 aa, PCIR at 0x188, vendor 10de, device 1140.
- The legacy image checksum and the full dump's byte sum modulo 256 are zero.
- BIT directory at 0x1a4; BIT B version 2 reports 75.17.7f.00.04.
- These checks establish structural consistency, not authenticity or complete
  functional correctness.

The following fields were decoded offline using the supplied Build 004/N004
VBIOS parser source; unknown tags were retained without guessing:

| Table | ROM offset | Observed content |
| --- | --- | --- |
| BIT P (v2, length 0x48) | 0x0299 | Power management table pointers |
| Thermal (v0x24) | 0xa452 | 14 entries, 3 bytes each |
| Thermal devices (BIT P + 0x14) | None | Null pointer |
| DCB external devices (v0x40) | 0x8ba0 | Eight unused entries; no identified external monitor |
| DCB I2C (v0x40) | 0x89fd | Bus entries 3 and 5 are populated |
| DCB GPIO (v0x41) | 0x8a4a | No normal fan PWM (0x09) or tachometer (0x3d) entries |

Thermal table entries, in hexadecimal byte order:
`01 e0 00`, `49 09 00`, `01 00 00`, `49 06 00`,
`00 00 00`, `47 04 01`, then eight `ff 00 00` entries.
The reviewed parser does not decode tags 0x47 and 0x49. No recognized
0x10–0x13 software calibration coefficient entries or usual explicit
threshold entries were found. This does not establish that the board
lacks hardware calibration or thermal protection.

The laptop enumerates `hwmon5` as nouveau, with its device symlink resolving
to PCI 0000:09:00.0; CPU `coretemp` and ACPI `acpitz` belong to separate
devices. The NVIDIA adapters bus-0003 and bus-0005 correspond to the VBIOS
I2C entries; no external I2C sensor client appeared in that enumeration.
Do not actively probe those buses. Firmware/EC-managed cooling is not
excluded by these observations. No validated GPU-specific temperature
reference has yet been obtained.

### Additional VBIOS findings relevant to future reclocking

The performance table at 0x91e5 (v0x40) contains two populated P-state IDs,
0x07 and 0x0f, plus two unused 0xff entries. The table frequencies below
use the upstream GF100 clock-domain mapping (GPC domain index 3, memory
index 5, GPC/core display divisor 2). The local clock constructor review is recorded below.

| VBIOS P-state | GPC domain | Core display convention | Memory domain | Voltage-map ID |
| --- | ---: | ---: | ---: | --- |
| 0x07 | 324 MHz | 162 MHz | 405 MHz | 9 |
| 0x0f | 1250 MHz | 625 MHz | 1001 MHz | 7 |

These are firmware table values, not measured frequencies or approved
transition targets.

The voltage table at 0x9ad5 (v0x50, flag byte 0x03) selects
`NVBIOS_VOLT_PWM` in the reviewed `bios/volt.c` parser.
The GPIO table also contains tag 0x81 (`DCB_GPIO_VID_PWM`) on line 11.
This is a concrete reason to inspect the GF117 voltage backend before
considering any reclocking: the public upstream
[GF117 implementation](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/nouveau/nvkm/subdev/volt/gf117.c)
uses GPIO VID callbacks rather than direct PWM voltage callbacks, while
the [generic voltage implementation](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/nouveau/nvkm/subdev/volt/base.c)
handles PWM differently from discrete VID entries. The
[GK104 implementation](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/nouveau/nvkm/subdev/volt/gk104.c)
has a distinct PWM path, but its hardware registers must not be assumed
compatible with GF117. These upstream references are not a substitute
for checking the exact Build 004 source.

### Exact Build 004 voltage and clock review (2027-01-01)

The reported local source confirms that `volt/gf117.c` supplies discrete
GPIO VID callbacks, `volt/base.c` handles PWM table limits separately from
VID entries, and `volt/gpio.c` can only read VID lines present in the VID
mask. The PWM table does not supply a discrete VID lookup here. This explains
why the existing backend cannot identify a voltage for the board; it does
not imply zero physical voltage. In `clk/gf100.c`, the constructor passes
false for `allow_reclock`.

A one-time boot with `nouveau.debug=volt=debug` produced:

```text
volt: min: 900000uv max: 1150000uv
volt: speedo 69e
volt: current voltage unknown
```

These bounds are parsed limits, not measurements or permission to apply
either value. The nonzero speedo read shows that an existing fuse access can
return a nonzero value on this GPU; it cannot establish the validity of the
other thermal fuse offsets.

The VBIOS GPIO entry at ROM offset 0x8a87 contains
`0b 81 5c 80 4f`. It specifies line 11, function 0x81 and selector
0x5c with the PWM flag set. The
[NVIDIA DCB 4.x specification](https://nvidia.github.io/open-gpu-doc/DCB/DCB-4.x-Specification.html)
identifies the function as PWM serial VID voltage control. The local GK104
backend selects a PWM implementation when both the BIOS voltage type and
GPIO mapping agree, but its register pair 0x20340/0x20344 must not be assumed
usable on GF117. The
[pinned Envytools PTHERM definition](https://github.com/envytools/envytools/blob/f102b82381f3f11cee113d16374c87091db039d9/rnndb/pm/ptherm.xml)
describes that PWM_VID register area from GK104 onward.

The local GF119 PWM GPIO-routing code suggests another candidate register
area (0x00e114/0x00e118). These address literals also occur in apparent
initialization instructions in the saved VBIOS. This is not proof of
script execution or register accessibility on GF117. In the N002 boot
snapshot both addresses were reported as unavailable; source inspection of
the external instrumentation showed that such a result follows a detected
bus fault and acknowledgment of its status. It is not a reading of zero.

Do not copy the probe or the GK104 PWM setter, suppress errors, or attempt
more blind register reads. The next step is the independent
[original NVIDIA reference investigation](NVIDIA-REFERENCE.md).
No voltage measurement, voltage change, PWM modification, P-state request
or thermal override was performed or is authorized by these findings.

## 4. Calibration investigation in the maintained N004 patch

1. Retain all original safety decisions and thermal behavior.
2. The existing [local patch](../../patches/nouveau/0001-gf117-thermal-diagnostics.patch) now includes two additional fuse reads (0x1a0 and 0x1a4) and five PTHERM reads (0x20008, 0x2000c, 0x20010, 0x20014 and 0x2001c), only on GF117 when the validity fuse reports zero. The normal initialization, fuse condition and original diagnostic messages are retained. The extension passed the Build 004 build/ABI, signing and initial boot checks; sensor qualification remains open. No additional temperature format or undocumented register is read.
3. The registered hwmon/I2C topology and the cached VBIOS have been
   reviewed offline; see the findings above. Preserve the private ROM
   and its hash. Do not actively scan I2C buses, wake the GPU for raw
   register reads, or change power management.
4. Review the exact Build 004 GF117 voltage backend and GF100 clock
   constructor against the board's PWM voltage indication and performance
   table. Resolve the calibration evidence separately. A future source
   change requires a concrete hypothesis; no new module variant or
   compilation is needed for this source review.
5. Compare against an independently credible GPU-specific temperature reference if available. CPU and ACPI values alone are insufficient to establish GPU measurement accuracy.
6. Preserve both existing BIOS setup-defaults snapshots and compare the new journal against the same Build 004 baseline.

Additional register fields (such as the alternate temperature registers named in the GF119-and-later database) require a chipset applicability review before adding reads to GF117. Do not force sensor enablement, invent calibration constants, bypass the fuse condition, change fan control or alter hardware thermal protections.

The fuse semantics are documented by reverse engineering; the explanation for the observed 0 on this exact device remains open. See the shared [hardware initialization investigation](../../docs/HARDWARE-INITIALIZATION.md#2-different-kinds-of-persistent-and-runtime-state) for the distinction between fuse storage and firmware setup defaults. No BIOS reset is expected to reprogram a genuinely permanent fuse, although it may alter the surrounding hardware state and the observed readout.

Interpret the new samples without changing the hardware:

- Check whether the documented effective hardware coefficients agree
  with the base coefficients plus the corresponding factory corrections.
  Decode the fields and signed corrections only after checking raw reads
  and chipset applicability; an agreement does not prove calibration accuracy.
- Check sensor enable, forced-temperature mode, calibration disable,
  and software-override fields. All-ones or otherwise implausible values
  and any new MMIO faults require investigation, not a guessed correction.
- If the internal validity flag remains zero, investigate the historical
  motivation for the gate and VBIOS/I2C sensor paths before proposing a fix.
  Do not simply accept an internal sensor because it produces plausible values.

Do not approve GPU or DDR3 reclocking solely on the basis of these diagnostic samples.

## 5. References

- [Envytools PFUSE documentation](https://envytools.readthedocs.io/en/latest/hw/bus/pfuse.html).
- [Envytools PTHERM documentation](https://envytools.readthedocs.io/en/latest/hw/pm/ptherm.html).
- [Pinned PFUSE register database](https://github.com/envytools/envytools/blob/f102b82381f3f11cee113d16374c87091db039d9/rnndb/bus/pfuse.xml).
- [Pinned PTHERM register database](https://github.com/envytools/envytools/blob/f102b82381f3f11cee113d16374c87091db039d9/rnndb/pm/ptherm.xml).

Source and measurements: GPU-Chef Build 004 commit `51512a652ba2030254811cb1a5467cce265b1a5d`, reported N002 and N004 laptop journals and the supplied N004 source archive. No new measurement or hardware change is performed by this document.
