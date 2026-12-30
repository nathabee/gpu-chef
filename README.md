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
