# Nouveau-Deltas

Hier werden geprüfte, GPU-Chef-spezifische Fermi-Patches gespeichert.
Arbeitsbasis: Build004. Reihenfolge und benötigte Vorpatches dokumentieren.
Externe Patches nicht blind übernehmen und keine bereits angewandten Deltas
ein zweites Mal anwenden. Es sind noch keine experimentellen Patches aktiviert.



## Planned Module Build Workflow

Status: under development.

All variants use the common GPU-Chef kernel ABI.

### Stock Nouveau

```bash
./nouveau/scripts/prepare.sh stock
./nouveau/scripts/build.sh stock
```

### nouveau-fix

```bash
./nouveau/scripts/prepare.sh nouveau-fix
./nouveau/scripts/build.sh nouveau-fix
```

### nouveau-dkms

```bash
./nouveau/scripts/prepare.sh nouveau-dkms
./nouveau/scripts/build.sh nouveau-dkms
```

### Driver deployment

See [N001 Deployment](docs/N001-DEPLOY.md).

### Patch management

See [Shared Patch Workflow](../docs/PATCH-WORKFLOW.md).