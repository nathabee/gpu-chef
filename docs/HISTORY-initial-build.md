# GPUChef

Linux Kernel and GPU Driver Development Project

Version: 0.1.0  
Started: 2026-12-27

## 1. Projektziel

GPUChef ist ein experimentelles Linux-Kernel-
und Grafiktreiber-Entwicklungsprojekt.

Das erste Ziel ist die Untersuchung der
Nouveau-Treiberprobleme einer NVIDIA GeForce 820M
(GF117M) auf einem HP 15 Notebook.

Anschließend sollen eigene Treiberkorrekturen,
reproduzierbare Kernel-Builds, Hardwaretests und
Performance-Benchmarks ermöglicht werden.

## 2. Entwicklungsumgebung

### Build Machine

- System: Fujitsu ESPRIMO E720
- Hostname: nathalie-UPC
- OS: Ubuntu 24.04.5 LTS
- CPU: Intel Core i5-4670K
- Physical cores: 4
- CPU threads: 4
- RAM: 32 GB DDR3
- Mainboard: Fujitsu D3221-A1
- BIOS: R1.47.0

### Target Machine

- System: HP 15 Notebook PC
- OS: Xubuntu 24.04 LTS
- CPU: Intel Core i3-4005U
- RAM: 8 GB
- Integrated GPU: Intel HD Graphics 4400
- Dedicated GPU: NVIDIA GeForce 820M
- PCI ID: 10de:1140
- GPU driver: nouveau
- Secure Boot: enabled

## 3. Kernel Source

Upstream repository:

https://git.launchpad.net/~ubuntu-kernel/ubuntu/+source/linux/+git/noble

Base branch:

    hwe-7.0-next--2026.12.28-1--auto

Base commit:

    020e2c62f036ac8a9493fd42a194d1b9ae5a8155

Original Ubuntu package version:

    7.0.0-61.61~24.04.1

Experimental GPUChef package version:

    7.0.0-999.61~24.04.1

Expected kernel name:

    7.0.0-999-generic

The original Linux and Ubuntu source tree is kept
separate from GPUChef-specific development tools.

## 4. Project Structure

    gpuchef/
    ├── README.md
    ├── scripts/
    │   ├── setup-deps.sh
    │   ├── prepare.sh
    │   ├── build.sh
    │   ├── clean.sh
    │   ├── sign.sh
    │   ├── deploy.sh
    │   └── test.sh
    ├── patches/
    ├── benchmarks/
    └── docs/

## 5. Scripts

### setup-deps.sh

Status: Planned

Installation of development dependencies.

Initial manual setup:

    sudo apt update
    sudo apt-get build-dep linux-hwe-7.0
    sudo apt install fakeroot llvm libncurses-dev dwarves

The Ubuntu deb-src repositories must be enabled.

This step is normally required only once per
development machine.

### prepare.sh

Status: Initial implementation proposed

Prepares a fresh experimental kernel build.

Responsibilities:

- Read the original kernel version.
- Define the experimental ABI.
- Update the active Ubuntu changelog.
- Generate Debian packaging metadata.
- Verify build dependencies.
- Protect existing compiled build files.

Read-only verification:

    ./gpuchef/scripts/prepare.sh --check

Prepare a fresh build:

    ./gpuchef/scripts/prepare.sh 999

The preparation step must not delete existing
compiled files without an explicit decision.

### build.sh

Status: Initial implementation

Compiles the kernel and creates Debian packages.

Responsibilities:

- Detect available CPU threads.
- Run the Ubuntu kernel build system.
- Generate kernel images and modules.
- Create DEB packages.
- Measure build execution time.
- Save timestamped build logs.
- Return the actual build exit status.

Usage:

    ./gpuchef/scripts/build.sh

Limit the number of parallel build jobs:

    JOBS=2 ./gpuchef/scripts/build.sh

The current build includes an experimental
packaging workaround for the optional Intel
iwlwifi DKMS backport package:

    do_iwlwifi=false
    do_iwlwifi_generic=false

This workaround does not intentionally modify
the Nouveau driver or the base kernel configuration.

Successful DEB package generation is not yet verified.

### clean.sh

Status: Planned

Explicitly removes generated build files.

Ubuntu command:

    fakeroot debian/rules clean

WARNING:

Cleaning removes previously compiled build
artifacts and may require a complete recompilation.

Never execute this command automatically before
retrying a packaging failure.

### sign.sh

Status: Planned

Prepares the experimental kernel for Secure Boot.

Responsibilities:

- Manage signing certificates.
- Sign the kernel image.
- Verify required signatures.
- Document certificate enrollment.

Private signing keys must never be committed
to Git or transferred without protection.

### deploy.sh

Status: Planned

Transfers the generated DEB packages to the
HP test laptop.

Responsibilities:

- Select required kernel packages.
- Verify checksums.
- Transfer packages.
- Prepare controlled installation.

The experimental kernel must NOT be installed
on the development machine.

Existing working kernels on the target machine
must remain available for recovery.

### test.sh

Status: Planned

Performs hardware and regression tests.

Planned tests:

- Kernel version verification
- Nouveau module loading
- NVIDIA GPU detection
- Intel GPU verification
- Kernel error analysis
- Reboot
- Shutdown
- Suspend and resume
- System stability
- GPU performance
- HDD versus SSD benchmarks

## 6. Build Workflow

    Development dependencies
              |
              v
    Source preparation and ABI configuration
              |
              v
    Compilation
              |
              v
    Linking
              |
              v
    Debian packaging
              |
              v
    Secure Boot signing
              |
              v
    Deployment to target machine
              |
              v
    Hardware and regression tests
              |
              v
    Analysis and driver improvements

Compilation:

    Source code -> Object files (.o)

Linking:

    Object files -> vmlinux, bzImage, modules (.ko)

Packaging:

    Kernel binaries -> Debian packages (.deb)

Deployment:

    Debian packages -> Target machine

## 7. First Build Reference

Date: 2026-12-27

Build machine: Intel Core i5-4670K

Parallel jobs: 4

CPU temperature: 66-70 degrees Celsius

Real build time:

    115m35.651s

CPU user time:

    354m47.211s

CPU system time:

    51m29.996s

Build artifacts:

    bzImage       17 MB
    vmlinux      486 MB
    nouveau.ko  compiled

Compilation: SUCCESS

Packaging: FAILED

Build exit status: 2

Packaging error:

    Unknown package:
    linux-modules-iwlwifi-7.0.0-999-generic

The compiled kernel and modules are available.
Packaging recovery is in progress.

The first build duration is not yet a complete
successful build benchmark.

## 8. Development Rules

- Keep GPUChef tools separate from upstream files.
- Document source modifications in Git.
- Preserve the original Ubuntu kernel.
- Do not use sudo for kernel compilation.
- Do not automatically clean an existing build.
- Do not commit generated binaries or signing keys.
- Keep build logs and benchmark results.
- Test one relevant change at a time.
- Preserve a working fallback kernel on the laptop.
- Do not modify the Nouveau driver until the
  initial reference kernel has been tested.


