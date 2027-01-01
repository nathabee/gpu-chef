# N004 — GF117 thermal diagnostics

[Overview](../README.md) | [Build](BUILD.md) | [Validation](VALIDATION.md)

## Scope and rationale

Use the unchanged Build 004 source as the starting point for our own
driver. The N002 and N003 comparison results are recorded in
[validation](VALIDATION.md#performance-reference). Neither provided a
demonstrated default-settings performance gain.

N002 boot snapshots reported register 0x020400 as 0x2f and 0x2d (47 and
45 decimal). The GF117 device table selects the GF119 thermal implementation,
which uses g84_temp_get(). This function reads 0x020400 only if
nvkm_fuse_read(device->fuse, 0x1a8) equals 1. The raw register values are
consistent with temperatures, but the initial N004 measurements confirmed
a zero fuse and did not establish temperature accuracy.

The original hwmon visibility callback hides the temperature attributes
when the thermal object or attr_get callback is missing, or when
nvkm_therm_temp_get() returns a negative value.

## Maintained local patch

[0001-gf117-thermal-diagnostics.patch](../../patches/nouveau/0001-gf117-thermal-diagnostics.patch)
is maintained in place against Build 004; Git tracks its history. See
[thermal research](GF117-THERMAL.md) for measurements and register meanings.
It contains two focused changes:

- At the existing G84 sensor setup, retain the original fuse read and
  conditional setup. On chipset 0xd7, log the fuse value and read register
  0x020400 once for diagnostics. If the validity fuse is zero, additionally
  log the two neighboring calibration fuse offsets and five documented
  PTHERM registers. Read them once per existing sensor setup invocation.
  The existing log format remains unchanged for the hardware collector.
  A plausible raw value is never accepted as a valid temperature.
  Inspect the kernel journal for new bus faults.
- At hwmon temperature visibility evaluation, retain the original
  short-circuit and return values. For the input attribute and first
  channel, report the presence of the thermal object and attr_get
  callback, and the result of the existing temperature read (or
  -ENODEV if skipped).

No change is made to clock selection, voltage, fan policy, performance
states, PMU firmware or DDR3 timings. The sensor fuse gate is not bypassed.
The normal initialization still performs its existing register writes;
the added PTHERM accesses are reads. The existing fuse accessor
briefly changes access-control registers and restores them; it does not
program fuses.
The patch does not expose a new sysfs or debugfs interface and does not
disable Secure Boot.

The first build completed in approximately 3 min 4 s on the development
computer. All 670 imported symbol CRCs matched Build 004, with no added or
removed imports and unchanged aliases and dependencies. That build booted
with Secure Boot enabled and exposed the original fuse-gated temperature
failure. The calibration extension also compiled in approximately 3 min 3 s, with
all 670 imported symbol CRCs matching Build 004 and unchanged imports,
aliases and dependencies. It was signed, deployed and boot-tested under
Secure Boot with srcversion `231DB93F0B3E5E6D57A8676`. The resulting
calibration observations and unresolved interpretation are in the
[thermal research](GF117-THERMAL.md#n004-calibration-extension-hardware-results). The build tooling checked the initial patch against the
exact Build 004 commit before compilation.
Follow [N004 in the build guide](BUILD.md#n004--gpu-chef-thermal-diagnostics).
Do not use a forced apply if the expected source differs.

The [shared selector](SELECTOR.md) supports the N004 variant. It
checks the actual srcversion, the exact 670-import set and the source tree
against the local patch before packaging.
Do not install an unsigned module or bypass signature checking.

## Evidence to collect after approved deployment

On the laptop, confirm the running variant through the shared selector.
Then collect:

```bash
sudo journalctl -b -k --no-pager | grep -E 'GPU-Chef N004|nouveau.*FAULT'
```

Check whether temperature attributes exist under the GPU's hwmon
directory. Record CPU/ACPI temperatures separately from GPU measurements.

| Condition | Interpretation |
|---|---|
| fuse_ok=0 | Existing sensor validity gate rejects this fuse value; do not bypass it |
| therm=0 | No thermal object available at visibility evaluation |
| attr_get=0 | The expected thermal attribute callback is absent |
| therm=1, attr_get=1, ret negative | Existing thermal read failed |
| ret nonnegative | The existing temperature path returned a value; check its plausibility, visibility and behavior over runtime suspend/resume |

The logged raw value is diagnostic even when fuse_ok=0. A plausible value
alone is not evidence that the sensor is valid or safe for reclocking.
If logging is absent, investigate whether the corresponding initialization
or hwmon visibility callback ran (including registration failure).

## Analysis TODO

- [x] Compile, sign and boot N001; restore original.
- [x] Compile, sign, boot and benchmark both external comparison variants.
- [x] Identify the thermal register, fuse gate and hwmon visibility checks.
- [x] Apply and compile the local diagnostic patch against Build 004.
- [x] Verify the module ABI (670 matched imports).
- [x] Sign/deploy the initial N004 through the shared selector.
- [x] Collect initial fuse state and hwmon visibility evidence, before and after BIOS setup defaults.
- [x] Compile, sign, boot and collect the calibration extension logs from the same N004 patch.
- [x] Review the existing thermal source and trace the upstream fuse-gate history.
- [x] Inspect registered hwmon/I2C topology and saved board VBIOS offline; see [VBIOS findings](GF117-THERMAL.md#vbios-and-board-topology-offline-2027-01-01).
- [ ] Review exact Build 004 GF117 voltage and GF100 clock implementations against the VBIOS PWM indication and populated P-states; no voltage or clock modification.
- [ ] Verify sensor validity, calibration and runtime PM; identify the correct temperature path.
- [ ] Record current core, shader and memory clocks using a verified read-only
      path; VBIOS P-state table values have been decoded offline.
- [ ] Trace existing PRIVRING faults and GF117 PMU mapping/firmware requirements.
- [ ] Review controlled GPU state transitions only after reliable thermal,
      clock and voltage evidence; keep DDR3 reclocking a separate task.

The remaining release gates are maintained in
[validation](VALIDATION.md#research-and-release-criteria).
