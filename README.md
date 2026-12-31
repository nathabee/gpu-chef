# GPU-Chef

![Status](https://img.shields.io/badge/STATUS-IN_DEVELOPMENT-E67E22?style=for-the-badge)
![Linux Kernel](https://img.shields.io/badge/LINUX-KERNEL_7.0-34495E?style=for-the-badge)
![Nouveau](https://img.shields.io/badge/NOUVEAU-FERMI-76B900?style=for-the-badge)

> [!IMPORTANT]
> **Work in Progress — Coming Soon**
>
> Experimental Linux kernel and GPU optimization project.
> Currently under active development and hardware validation.
> First validated public release coming soon.

---

# GPU-Chef



Linux kernel, Nouveau/Fermi graphics and hardware performance experiments.
Project repository: https://github.com/nathabee/gpu-chef

Version: project workflow 0.2.0 (30 December 2026).
Build004 is the working reference, not a new binary release.

## Start here

- [Development guide](docs/DEVELOPMENT.md): clone, capture source, prepare, build, sign, deploy, install.
- [Laptop instructions](docs/LAPTOP.md): installation and rollback, Secure Boot, benchmarks.
- [Nouveau development](nouveau/README.md): common kernel ABI, isolated Fermi experiments.
- [Original project documentation](docs/HISTORY-initial-build.md): historical notes, not current instructions.

Developer quick check (no build, installation or download):

```bash
./scripts/prepare.sh --check
./scripts/build.sh --check
./scripts/test.sh build004
./scripts/deploy.sh --check build004
```

On the original developer PC first capture the exact reference with
`./scripts/capture-build004.sh` and review/commit its outputs.
Then create a USB delivery with `./scripts/deploy.sh --create build004`.

The Ubuntu kernel source/worktree and generated packages stay local. The
root repository contains scripts, documentation, recorded source references,
and reviewed patches. Private signing keys never go into Git or USB deployment.


## Nouveau / Fermi Development

GPU-Chef supports isolated Nouveau module development
using a single shared kernel and ABI.

Planned driver variants:

- Stock Nouveau
- xnderv/nouveau-fix
- Twilight0/nouveau-dkms
- GPU-Chef custom Nouveau

See [Nouveau Development](nouveau/README.md)
for source preparation, module compilation, patch management,
signing, deployment and driver selection.

## scripts 

- scripts/ enthält die Werkzeuge für den Entwicklungs-PC.
- scripts/deploy/ enthält die Werkzeuge, die auf den USB-Stick und anschließend auf den Laptop übertragen werden.
- scripts/lib/ enthält die gemeinsam verwendeten Funktionen und Referenzkonfigurationen.
Für die Nouveau-Entwicklung behalten wir jedoch dieselbe Struktur innerhalb von nouveau/, damit die Verantwortlichkeiten unserer beiden Entwicklungsbereiche getrennt bleiben.


gpu-chef/
├── scripts/                       # Allgemeine Kernel-Entwicklung
│   ├── build.sh
│   ├── sign.sh
│   ├── deploy.sh
│   ├── export-patch.sh
│   ├── lib/
│   │   └── reference.sh           # Gemeinsame Kernel-Referenz
│   └── deploy/                    # Allgemeine Laptop-Werkzeuge
│       ├── install.sh
│       ├── benchmark.sh
│       └── rollback.sh
│
├── nouveau/                       # Unsere Fermi-Entwicklung
│   ├── scripts/
│   │   ├── check-build-env.sh
│   │   ├── clone-upstream.sh
│   │   ├── prepare-deploy.sh      # NEU: Entwicklungs-PC
│   │   └── deploy/
│   │       ├── select.sh          # NEU: Laptop
│   │       └── verify-signature.py
│   ├── docs/
│   │   └── N001-DEPLOY.md
│   ├── tests/
│   │   └── test-n001-signature.sh
│   └── work/
│
└── deploy/                        # Gemeinsame Auslieferungen
    ├── gpu-chef/                   # Vollständiges Kernel-Deployment
    └── nouveau/
        └── N001/                  # Nouveau-Modul-Deployment