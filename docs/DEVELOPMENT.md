# GPU-Chef: Entwicklungs- und Deployment-Prozess

Stand: 30.12.2026 — Workflow-Update 0.2.0.

## 1. Projekt und Zuständigkeiten

Es gibt genau ein eigenes GitHub-Repository: `nathabee/gpu-chef`.
GitHub enthält die von uns gepflegten Skripte, Dokumente, Quellcode-Referenzen,
Konfigurationen und Patches. Der Linux-Kernel wird aus dem existierenden
Ubuntu-Repository bezogen. Das externe Nouveau-Projekt wird nur lokal
geklont. Es entstehen keine zwei unabhängigen GPU-Chef-Kernel.

| Bereich | Verantwortlichkeit |
|---|---|
| Allgemeine Kernel-Entwicklung | SATA/AHCI, ACPI, Boot, Build-Konfiguration, Paketierung und Signierung |
| Nouveau/Fermi | GF117, Reclocking, GPU-Performance, isolierte Modulversuche |
| Gemeinsame Schnittstelle | Ein Kernel-Quellstand, eine ABI, ein Build-Verzeichnis, überprüfte Modul- und Paket-Signaturen |

## 2. Struktur und Git-Regeln

```text
gpu-chef/
├── README.md
├── .gitignore
├── scripts/                       # GitHub: Entwicklung
│   ├── lib/reference.sh            # Pinned Build004 reference
│   ├── capture-build004.sh
│   ├── setup-deps.sh
│   ├── prepare.sh
│   ├── build.sh
│   ├── sign.sh
│   ├── deploy.sh
│   ├── test.sh
│   ├── clean.sh
│   └── deploy/                    # GitHub: Originale der Laptop-Skripte
├── docs/                          # GitHub: eigene Dokumentation
├── patches/
│   ├── kernel/                    # GitHub: allgemeine Kernel-Deltas
│   └── nouveau/                   # GitHub: Fermi-Deltas
├── nouveau/                       # GitHub: README, scripts, docs, tests, config
│   ├── upstream/nouveau-fix/      # Lokal: externer Clone
│   ├── work/                     # Lokal: isolierte Treiberexperimente
│   └── build/                    # Lokal: Modul-Build-Ausgaben
├── ubuntu-kernel-noble-hwe-7.0/    # Lokal: Ubuntu-Git-Repository
├── gpuchef-kernel-test-7.0.0-61/  # Lokal: verknüpfter Kernel-Worktree
├── packages/                      # Lokal: *.deb je Build
├── keys/                          # Lokal und privat
├── logs/                          # Lokal
├── benchmarks/                    # Lokal: Rohdaten
└── deploy/
    ├── gpu-chef/                   # USB-Ordner, automatisch erzeugt
    └── archive/                   # Ältere lokale Deployments
```

Die bestehenden Kernel-Verzeichnisse werden nicht umbenannt oder gelöscht.
Das frühere lokale `data/` darf während der Umstellung bestehen bleiben;
neue Auslieferungen werden unter `deploy/gpu-chef/` erzeugt. Die tatsächliche
Skriptstruktur im gelieferten Archiv verwendet bereits `scripts/deploy/`,
nicht `scripts/laptop/`. Nur die Kopien auf dem USB-Stick heißen `scripts/`.

Leere generierte Verzeichnisse werden nicht in Git benötigt. Die Skripte
legen diese mit `mkdir -p` an. Git ignoriert bereits versionierte Dateien
nicht automatisch; gegebenenfalls alte Platzhalter gezielt mit
`git rm --cached` entfernen (lokale Dateien bleiben erhalten).

## 3. Verbindliche Referenz Build004

| Eigenschaft | Wert |
|---|---|
| Upstream | https://git.launchpad.net/~ubuntu-kernel/ubuntu/+source/linux/+git/noble |
| Upstream-Ref | hwe-7.0-next--2026.12.28-1--auto |
| Ubuntu-Ausgangscommit | 020e2c62f036ac8a9493fd42a194d1b9ae5a8155 |
| Eigener Build004-Commit | 51512a652ba2030254811cb1a5467cce265b1a5d |
| Lokaler Branch | gpuchef-test-7.0.0-61 |
| Ubuntu-Paketversion | 7.0.0-61.61~24.04.1 |
| GPU-Chef-Paketversion | 7.0.0-999.61~24.04.1 |
| Ziel-Kernelrelease | 7.0.0-999-generic |
| Architektur | amd64 |
| GCC auf Entwicklungs-PC | 13.3.0 (Ubuntu 13.3.0-6ubuntu2~24.04.2) |
| Kbuild-Ausgabe | debian/build/build-generic/ |
| Nouveau | CONFIG_DRM_NOUVEAU=m |
| Signierte Referenzpakete | packages/build004-signed/ |

Das Kernel-Repository und der Worktree teilen dieselbe Git-Objektdatenbank.
Build004 wurde auf dem HP-15-Laptop mit Secure Boot getestet und beseitigte
das ursprüngliche Nouveau-Problem mit dem Ubuntu-Kernel -56. Die vorhandenen
Build-Artefakte und Pakete bleiben als Referenz erhalten.

Der alte README-Stand befindet sich in HISTORY-initial-build.md.
Dessen historische Buildfehler und TODOs sind nicht der aktuelle Status.

## 4. Einmalig auf dem originalen Entwicklungs-PC sichern

```bash
cd ~/coding/github/gpu-chef
./scripts/prepare.sh --check
./scripts/capture-build004.sh
```

Das Capture-Skript liest den existierenden Worktree und exportiert:

- `patches/kernel/0001-experimental-abi-999.patch` aus dem echten Commit.
- `docs/build004/kernel.config` aus dem tatsächlichen Build.
- `docs/build004/source-tree.txt` (Git tree ID).
- `docs/build004/build-artifact-SHA256SUMS.txt` (Hashes von config, Module.symvers und utsrelease.h).
- `docs/build004/package-SHA256SUMS.txt` (Hashes der signierten Referenzpakete).

Keine privaten Schlüssel werden kopiert. Die Fingerprints ersetzen die
lokalen Build-Artefakte nicht. Prüfe Konfiguration und Patch vor einem
Commit, insbesondere lokale Schlüsselpfade. Die manuelle Reparatur des
linux-modules-Pakets für Build004 ist noch nicht vollständig reproduziert;
der Capture-Vorgang kann sie nicht nachträglich aus dem Quellcode ableiten.

```bash
git add docs/build004 patches/kernel
git diff --cached --stat
git commit -m "Record the Build004 kernel source and configuration"
git push
```

## 5. Neues Entwickler-System: Clone und Quellen vorbereiten

Nur auf einem neuen Verzeichnis bzw. neuen Rechner; nicht auf den
existierenden 37-GB-Worktree anwenden.

```bash
git clone https://github.com/nathabee/gpu-chef.git
cd gpu-chef
./scripts/setup-deps.sh --check
# Nach Prüfung, bei tatsächlich fehlenden Paketen:
./scripts/setup-deps.sh --apply
./scripts/prepare.sh --init
./scripts/prepare.sh --check
./scripts/prepare.sh 999
```

- Ubuntu deb-src muss für die passenden Build-Abhängigkeiten verfügbar sein.
  Die Abhängigkeiten heutiger Ubuntu-Pakete können vom historischen Stand
  abweichen; dpkg-checkbuilddeps überprüft die generierte debian/control.
- --init benötigt den vorher erstellten echten Build004-Patch und die
  aufgezeichnete Source-Tree-ID. Bei fehlenden Dateien stoppt es.
- Der Clone ist auf `--depth=1 --single-branch --no-tags` begrenzt und
  verifiziert den pinned Commit. Sollte der Ref nicht mehr erreichbar oder
  verändert sein, stoppt die Anleitung statt eine andere Version zu bauen.
- Die Patch-Rekonstruktion kann aufgrund eines neuen Committer-Zeitstempels
  eine andere Commit-ID ergeben; die Git-Tree-ID muss identisch sein.
- --init ist keine Aktualisierung oder automatische Reparatur eines
  bestehenden Clones. Es lädt nicht die gesamte Linux-Historie.
- Das aufgezeichnete kernel.config ist zunächst eine Vergleichsreferenz;
  Ubuntu erzeugt die Paketkonfiguration über sein Build-System. Ein
  exakter Konfigurationsvergleich vor einer Freigabe und ein erneuter
  vollständiger Build auf dem echten Entwicklungsrechner sind noch nötig.
- Die privaten Schlüssel sind absichtlich nicht in Git. Bei einem neuen
  Rechner muss der berechtigte Nutzer die gesicherten Schlüssel separat
  einrichten (oder einen neuen Schlüssel erzeugen und sicher enrollen).

## 6. Build und Signierung

### Ohne Kompilieren testen (empfohlen auf dem jetzigen PC)

```bash
./scripts/prepare.sh --check
./scripts/build.sh --check
./scripts/sign.sh --check
./scripts/test.sh build004
```

Die Checks laden nichts herunter, installieren keine Pakete und verändern
die bestehende Build004-Umgebung nicht. --check kann bei fehlenden
Abhängigkeiten fehlschlagen, ohne selbst apt auszuführen.

### Tatsächliche Kompilierung

Das bestehende Ubuntu-Verfahren aus den gelieferten Skripten bleibt erhalten:

```bash
fakeroot debian/rules clean do_lmm=true do_linux_main_modules_depends=false
DEB_BUILD_OPTIONS="parallel=4" fakeroot debian/rules binary do_lmm=true do_linux_main_modules_depends=false
```

Nur in einem vorbereiteten, dafür vorgesehenen Worktree ausführen.
NICHT manuell clean auf Build004 starten. Die Wrapper schützen bestehende
Build-Dateien; das historische clean.sh ist jetzt bewusst nur informativ.

```bash
# Erst auf einem frisch vorbereiteten Build-Arbeitsverzeichnis:
JOBS=4 ./scripts/build.sh --build build005
```

build.sh fordert einen neuen Paketordner und kopiert nur während dieses
Builds neu erzeugte DEB-Dateien aus dem Elternverzeichnis, die zur
Paketversion des Changelogs passen. Build004 ist als Output-ID reserviert.
Logdateien erhalten eindeutige Namen. --resume ist nur nach ausdrücklicher
Entscheidung für einen inkrementellen Build erlaubt: Es kann die alten
Objektdateien im Worktree verändern. Vorher Capture und Backup.

**build005 ist eine Build-ID, keine neue ABI.** Wenn ein geänderter Kernel
parallel zum bisherigen Kernel installiert werden soll, zunächst eine
neue ABI bewusst vorbereiten und prüfen. Gleiche ABI/Paketversion kann
eine bestehende Installation ersetzen: nicht unbesehen installieren.

Die frühere Paketierungsanpassung (do_lmm=true /
do_linux_main_modules_depends=false und manuelle Kontrolle/Repack des
linux-modules-Pakets) bleibt zu validieren. Die Skripte entfernen keine
Paketabhängigkeiten automatisch. Ein erzeugter Build gilt erst nach
Paketprüfungen, apt-Simulation und Hardwaretest als erfolgreich.

```bash
./scripts/sign.sh build005
./scripts/test.sh build005
```

sign.sh verwendet den ursprünglichen sbsign/sbverify- und fakeroot-Ablauf,
prüft PEM/DER-Konsistenz, aktualisiert den DEB-internen MD5-Checksum-Eintrag,
schreibt SHA256SUMS und überschreibt keinen vorhandenen signierten Build.
Das signierte PE-Kernelimage steckt absichtlich im ursprünglichen
linux-image-unsigned-...-Paketnamen.
Kernel-/Nouveau-Modulsignierung ist eine eigene Aufgabe (siehe Abschnitt 8).
Keine Abschaltung von Secure Boot.

## 7. USB-Deployment und Laptop

```bash
./scripts/deploy.sh --check build004
./scripts/deploy.sh --create build004
tree -L 3 deploy/gpu-chef
```

Es entsteht ein USB-fertiger Ordner mit allen signierten Paketen aus der
ausgewählten Build-ID, öffentlichem DER-Zertifikat, geprüftem SHA256SUMS,
Laptop-Skripten, eigenen Markdown-Dokumenten und leeren lokalen Log-/
Benchmark-Verzeichnissen. Keine Schlüssel, keine Kernelquellen, keine
Hersteller-PDFs und keine Rohlogs werden kopiert.

Eine frühere Auslieferung wird nicht überschrieben; sie wird unter
deploy/archive/ gesichert. Der USB-Stick wird weder automatisch gemountet
noch formatiert oder beschrieben. Kopiere ausschließlich deploy/gpu-chef
auf den USB-Stick. Fortsetzung: [LAPTOP.md](LAPTOP.md).

## 8. Nouveau / Fermi Workflow

Siehe [Nouveau README](../nouveau/README.md).
Die externe Repository-Version muss vor der Verwendung dokumentiert
und gepinnt werden. Es wird nicht automatisch in den Linux-Kernel gemergt.

- Originaler gemeinsamer Treiber: gpuchef-kernel-test-7.0.0-61/drivers/gpu/drm/nouveau/.
- Referenz-Build: debian/build/build-generic/ mit .config, Module.symvers,
  include/generated/utsrelease.h.
- Erst eine unveränderte Stock-Nouveau-Modulkompilierung als Referenz
  erfolgreich nachweisen. Kernel-Header/Symbolversionen müssen exakt passen.
- Kein separates Full-Kernel-Build-Projekt. Temporäre isolierte
  Treiberkopien unter nouveau/work/ sind für den Modulvergleich erlaubt.
- Externe experimentelle Patches prüfen, nicht blind ausführen. Eigene
  übernommene Deltas werden in patches/nouveau/ abgelegt.
- Geprüfte Deltas nur nach Abstimmung in die gemeinsame Arbeitsbasis
  anwenden. Keine Änderung zweimal anwenden; die Patchreihenfolge
  dokumentieren. GPU-Firmware/PMU/Reclocking nur nach Hardware-Freigabe.
- Modul-Signierung unter Secure Boot separat testen. Die PE-Zertifizierung
  des Images allein beweist nicht, dass die Kernelsignaturpolitik dieselbe
  MOK für .ko-Dateien akzeptiert. Originalmodul und fallback boot erhalten.

## 9. IDE und Git-Schutz

VS Code hat in beiden Kernel-Arbeitsverzeichnissen am 30.12.2026
gleichzeitig einen fetch --dry-run gestartet. Die Git-Worktrees teilen
eine Datenbank; die Fetch-Prozesse wurden beendet und zwei unvollständige
tmp_pack-Dateien von zusammen rund 4,8 GB entfernt. Keine automatische
Bereinigung der regulären Packdateien nötig.

Im Projekt-Hauptverzeichnis (.vscode/settings.json, nicht unter .git!)
bestehende Einstellungen ergänzen:

```json
{
  "git.autofetch": false,
  "git.autoRepositoryDetection": false,
  "git.ignoredRepositories": [
    "/home/nathabee/coding/github/gpu-chef/ubuntu-kernel-noble-hwe-7.0",
    "/home/nathabee/coding/github/gpu-chef/gpuchef-kernel-test-7.0.0-61",
    "/home/nathabee/coding/github/gpu-chef/nouveau/upstream/nouveau-fix"
  ]
}
```

Pfade bei anderen Rechnern anpassen. VS Code neu laden. Quelle:
https://code.visualstudio.com/docs/sourcecontrol/overview
Die Einstellung wird lokal gespeichert und ist nicht Teil dieses Updates.
Kein automatisches full fetch, gc, prune oder clean.

## 10. Offene Abnahme vor produktiver Nutzung

- [ ] Capture des echten Build004-Patches/Hashes auf dem Entwicklungs-PC.
- [ ] Restore aus einem frischen Clone mit dem gepinnten Upstream-Ref.
- [ ] Vollständiger echter Kernelbuild und Vergleich der Kernel-Konfiguration.
- [ ] Historische Modul-DEB-Abhängigkeiten und manuelle Repack-Schritte verifizieren.
- [ ] Neue signierte Pakete und apt-Simulation auf dem Zielgerät prüfen.
- [ ] Rollback via GRUB anhand eines tatsächlich bootfähigen Alternativeintrags prüfen.
- [ ] Stock-Nouveau-Modul separat bauen und Secure-Boot-Vertrauen validieren.
