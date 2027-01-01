# GPU-Chef — GF117 thermal sensor research

**Status:** N004 initial hardware measurements, 2027-01-01.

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

The local Ubuntu source history stops at its grafted upstream commit; it does not identify the original introduction or rationale of this gate. A nonzero raw temperature register does not demonstrate that the gate is wrong.

## 3. Existing evidence of sensor activity

N002 (nouveau-fix) produced two useful snapshots before any intentional reclocking:

| Register | Snapshot 1 | Snapshot 2 |
| --- | --- | --- |
| 0x20008 | 0xc00836b4 | 0xc0083682 |
| 0x2000c | 0x00009c40 | 0x00009c40 |
| 0x20400 | 0x0000002f | 0x0000002d |

Using the documented PTHERM field names, 0x20008 indicates the enable bit set, the force-temperature bit clear and a changing raw ADC field (0x36b4 to 0x3682). The calibration-mode register does not indicate the documented software slope/offset override bits or disable bit being set. This is evidence consistent with an active sensor using the hardware-calibration path. It does not validate the accuracy of that calibration or establish that GF117 supports every documented field in the same way.

The N002 raw register reads are not a controlled comparison of the N004 boot and must not be used to calculate temperature accuracy across variants.

## 4. Next diagnostic work (proposed N004 revision)

1. Retain all original safety decisions and thermal behavior.
2. Collect the neighboring factory fuse corrections and the effective/base calibration coefficients using the existing driver access path.
3. Record ADC and temperature register samples at defined GPU active states. Check for invalid reads, bus faults, forced-temperature mode, plausible trends and repeatability.
4. Investigate whether the GF117 platform uses another internal sensor mechanism or an external thermal path. Inspect the GPU's VBIOS thermal/GPIO/I2C tables and known historical driver implementations; do not assume the presence of a specific external sensor.
5. Compare against an independently credible GPU-specific temperature reference if available. CPU and ACPI values alone are insufficient to establish GPU measurement accuracy.
6. Preserve the pre-reset N004 observations for comparison if a separate platform-firmware investigation performs a controlled reset.

Additional register fields (such as the alternate temperature registers named in the GF119-and-later database) require a chipset applicability review before adding reads to GF117. Do not force sensor enablement, invent calibration constants, bypass the fuse condition, change fan control or alter hardware thermal protections.

The fuse semantics are documented by reverse engineering; the explanation for the observed 0 on this exact device remains open. See the shared [hardware initialization investigation](../../docs/HARDWARE-INITIALIZATION.md#2-different-kinds-of-persistent-and-runtime-state) for the distinction between fuse storage and firmware setup defaults. No BIOS reset is expected to reprogram a genuinely permanent fuse, although it may alter the surrounding hardware state and the observed readout.

Do not approve GPU or DDR3 reclocking solely on the basis of these diagnostic samples.

## 5. References

- [Envytools PFUSE documentation](https://envytools.readthedocs.io/en/latest/hw/bus/pfuse.html).
- [Envytools PTHERM documentation](https://envytools.readthedocs.io/en/latest/hw/pm/ptherm.html).
- [Pinned PFUSE register database](https://github.com/envytools/envytools/blob/f102b82381f3f11cee113d16374c87091db039d9/rnndb/bus/pfuse.xml).
- [Pinned PTHERM register database](https://github.com/envytools/envytools/blob/f102b82381f3f11cee113d16374c87091db039d9/rnndb/pm/ptherm.xml).

Source and measurements: GPU-Chef Build 004 commit `51512a652ba2030254811cb1a5467cce265b1a5d`, reported N002 and N004 laptop journals. No new measurement or hardware change is performed by this document.
