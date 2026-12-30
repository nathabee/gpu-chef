# GPU-Chef – Nouveau / Fermi GF117

Fermi-Chat: isolierte Treiberentwicklung (NVIDIA 820M, GF117M, PCI 10de:1140,
Subsystem 103c:2212). Allgemeiner Chat: gemeinsamer Kernel, ABI,
Signing-Infrastruktur, SATA, ACPI, Deployment.
Kein unabhängiger vollständiger Kernel-Build.

## Lokale Struktur

- upstream/nouveau-fix/: externer Git-Clone (nicht in GPU-Chef committen)
- work/: temporäre Treiberkopien
- build/: Modul-Build-Artefakte
- scripts/, docs/, tests/, config/: von GPU-Chef gepflegt, GitHub
- ../patches/nouveau/: geprüfte eigene Deltas relativ zum Kernel-Root

Upstream: https://github.com/xnderv/nouveau-fix
Das Projekt ist experimentell. Für GF117 muss die bislang unklare PMU- und
Speicher-Reclocking-Unterstützung separat untersucht werden.

## Vorprüfung

```bash
./nouveau/scripts/clone-upstream.sh --check
./nouveau/scripts/check-build-env.sh
```

Nach Review eines tatsächlich identifizierten Upstream-Commits (40 Zeichen):

```bash
./nouveau/scripts/clone-upstream.sh EXACT_REVIEWED_COMMIT_SHA
```

Der Platzhalter muss ersetzt werden. Das Skript holt genau einen Commit
shallow und führt kein fremdes Build- oder Installationsskript aus.
Die Commit-ID in der Dokumentation festhalten.

Es wird noch kein Modul kompiliert. Gemeinsame Zielversion ist
7.0.0-999-generic, Build004. Kernelartefakte liegen unter
gpuchef-kernel-test-7.0.0-61/debian/build/build-generic/.

## Integration

Stock-Nouveau zuerst separat bauen und auf ABI-Kompatibilität prüfen.
Dann externe Patches auf einer lokalen isolierten Kopie prüfen, nicht
direkt im gemeinsamen Worktree anwenden. Keine automatische PMU- oder
Speicher-Taktänderung auf GF117. Signatur und Modul-Rollback testen.
Geprüfte, normalisierte Patches in patches/nouveau/ versionieren. Die
gemeinsame Arbeitsbasis wird erst nach Abstimmung geändert.
