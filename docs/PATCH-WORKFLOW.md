# GPU-Chef – Patch-Workflow für Kernel und Nouveau

## 1. Was ist ein Patch?

Ein Patch ist eine Textdatei mit dem Unterschied zwischen zwei Quellständen.
Er speichert die geänderten Dateipfade, hinzugefügte und entfernte Zeilen und
bei einem Git-Format-Patch auch Autor, Commit-Nachricht und weitere Metadaten.
Die unveränderten Dateien des Linux-Kernels müssen nicht in unserem GitHub
liegen.

GPU-Chef verwaltet zwei Sorten von Änderungen:

| Verzeichnis | Inhalt |
|---|---|
| `patches/kernel/` | Allgemeine Kernel-Änderungen (AHCI, ACPI usw.) |
| `patches/nouveau/` | Änderungen am Nouveau-Treiber relativ zum Kernel-Root |

Beide Verzeichnisse werden im gemeinsamen GitHub-Projekt
`nathabee/gpu-chef` versioniert. Die großen lokalen Kernel-Quellen,
der externe Nouveau-Clone und Build-Artefakte bleiben außerhalb des
Projekt-Git.

Die Reihenfolge der Patches muss zur gemeinsamen Kernelbasis passen.
Ein Patch-Name beschreibt eine Änderung, nicht einen neuen Kernel-Build.

## 2. Bestehende Referenz

- Kernel-Quellstand: `020e2c62f036ac8a9493fd42a194d1b9ae5a8155` (Ubuntu)
- GPU-Chef-Referenzcommit: `51512a652ba2030254811cb1a5467cce265b1a5d`
- Kernelrelease: `7.0.0-999-generic`, Build 004
- Vorhandener ABI-999-Patch: Nummer 0001 unter `patches/kernel/`
- Lokaler Kernel-Worktree: `gpuchef-kernel-test-7.0.0-61/`

Build 004 ist die funktionierende Referenz. Verändere oder bereinige seine
Build-Artefakte nicht für einen Patch-Export. Neue Entwicklung erfolgt in
einer dafür abgestimmten Arbeitsbasis; nie einen experimentellen Patch
blind auf den stabilen Worktree anwenden.

## 3. Skript installieren und Hilfe ansehen

Das Archiv ins Projekt-Hauptverzeichnis entpacken; es ergänzt nur das
Hilfsskript und diese Anleitung:

    cd ~/coding/github/gpu-chef
    chmod +x scripts/export-patch.sh
    ./scripts/export-patch.sh --help

Das Skript exportiert genau einen bereits vorhandenen Git-Commit. Es erstellt
keinen Commit selbst, startet keine Kompilierung, signiert nichts und wendet
keinen Patch auf die echten Quelldateien an. Ein bereits verwendeter
Patch-Nummernbereich im jeweiligen Verzeichnis wird nicht überschrieben.

## 4. Beispiel: allgemeine Kernel-Änderung

Angenommen, eine kleine AHCI-Änderung wurde in der für diesen Versuch
vorgesehenen Kernel-Arbeitsbasis entwickelt. Die folgenden Befehle sind ein
Beispiel für diesen späteren Fall – **nicht jetzt am stabilen Build 004
ausführen, wenn keine entsprechende Änderung vorliegt.**

Im Kernel-Repository:

    git status --short --untracked-files=no
    git diff -- drivers/ata/ahci.c
    git add -- drivers/ata/ahci.c
    git diff --cached --stat
    git commit -m "GPU-Chef: add AHCI diagnostic logging"
    git rev-parse HEAD

Der Commit enthält eine abgegrenzte Änderung. Keine generierten Dateien
oder Schlüssel hinzufügen; kein pauschales git add . im Kernel-Verzeichnis.

Jetzt im GPU-Chef-Hauptverzeichnis exportieren:

    cd ~/coding/github/gpu-chef
    ./scripts/export-patch.sh kernel HEAD 0002-ahci-diagnostics

HEAD bezeichnet hier den aktuellen Commit des **Kernel-Worktrees**, nicht
den Commit der GPU-Chef-Projektdokumentation. Wenn du nicht sicher bist,
verwende die oben ausgegebene vollständige Commit-ID anstelle von HEAD.

Die Datei entsteht unter `patches/kernel/0002-ahci-diagnostics.patch`.
Die Nummer ist ein Beispiel und muss im Verzeichnis noch frei sein. Liegt
die Änderung in einem anderen Kernel-Worktree, gib dessen Root explizit an:

    ./scripts/export-patch.sh kernel HEAD 0002-ahci-diagnostics --repo /pfad/zum/kernel-worktree

## 5. Beispiel: Nouveau-Änderung

Nouveau entwickelt seine Änderungen zunächst isoliert. Zwei Varianten sind
möglich.

### A. Separater Kernel-Worktree mit vollständigem Kernel-Pfadlayout

Der Nouveau-Commit enthält nur Änderungen innerhalb
`drivers/gpu/drm/nouveau/`. Nach dem Commit:

    ./scripts/export-patch.sh nouveau HEAD 0001-gf117-telemetry --repo /pfad/zum/isolierten/kernel-worktree

### B. Isolierte Git-Kopie nur des Nouveau-Treiberverzeichnisses

Falls der Fermi-Chat später eine eigenständige Git-Arbeitskopie des
unveränderten Treiberunterverzeichnisses anlegt, müssen deren Originaldateien
zunächst als Basis-Commit festgehalten werden. Beispiel eines späteren Pfads
(nicht automatisch angelegt):

    ./scripts/export-patch.sh nouveau HEAD 0001-gf117-telemetry --repo nouveau/work/N002 --driver-tree

Hier wird der erste unveränderte Basis-Commit nicht exportiert.
Stattdessen exportiert das Skript einen anschließenden Änderungscommit und
normalisiert die Dateipfade so, dass sie relativ zum Linux-Kernel-Root sind.
Die Patch-Datei gehört dann unter `patches/nouveau/`.

Diese Variante setzt voraus, dass die isolierte Git-Basis wirklich aus
unserem gemeinsamen Kernel stammt. Das Skript kann die inhaltliche
Übereinstimmung mit Build 004 nicht allein beweisen.

Bei gemischten Kernel-/Nouveau-Commits stoppt das Skript, statt Änderungen
automatisch zu trennen. Falls eine Änderung wirklich mehrere Subsysteme
berührt, muss die Integration gemeinsam geplant werden. Das Fremdprojekt
`nouveau/upstream/nouveau-fix/` ist kein Kernel-Root und soll nicht als
unsere eigene Änderung exportiert werden.

## 6. Patch prüfen und in GPU-Chef speichern

Nach dem Export die Datei ansehen:

    git status --short -- patches/
    less patches/kernel/0002-ahci-diagnostics.patch

Die Zeilen mit Minus sind entfernt, die mit Plus hinzugefügt. Der Mail-Header
zeigt Autor und Commit-Nachricht. Keine Schlüssel, Zugangsdaten, privaten
Logs oder unerwünschten personenbezogenen Daten veröffentlichen.

Das Hilfsskript prüft automatisch die Anwendbarkeit gegen den tatsächlichen
Parent-Commit in einem temporären Git-Index. Bei der driver-only-Variante
wird für diese Prüfung der zusätzlich erzeugte Kernel-Pfadpräfix entfernt.
Die temporäre Prüfung verändert nicht den echten Index.

Nach erfolgreichem Review:

    git add -- patches/kernel/0002-ahci-diagnostics.patch
    git diff --cached --stat
    git commit -m "Track AHCI diagnostics patch"
    git push origin main

Bei Nouveau entsprechend den Pfad unter `patches/nouveau/` verwenden.

Die Skriptprüfung erkennt typische private Schlüsselmarker und einige
unerwünschte Dateiendungen. Sie ersetzt nicht die manuelle Geheimnisprüfung.
Ein Patch kann z. B. frühere gelöschte Geheimnisse, Benutzernamen oder
lokale Pfade enthalten.

## 7. Später einen Patch anwenden

Nur in einer sauberen, abgestimmten Kernel-Arbeitskopie auf der passenden
Basis (dem Parent-Stand bzw. nach den notwendigen vorherigen Patches).
Nicht auf den bereits gepatchten Referenz-Worktree anwenden, und nicht
ungeprüft in der lokalen Build004-Umgebung ausführen.

    cd /pfad/zum/frischen-kernel-worktree
    git status --short
    git apply --check /home/nathabee/coding/github/gpu-chef/patches/kernel/0002-ahci-diagnostics.patch

Erst wenn der Check erfolgreich ist, die Änderung tatsächlich übernehmen:

    git am /home/nathabee/coding/github/gpu-chef/patches/kernel/0002-ahci-diagnostics.patch

git am übernimmt die Änderung einschließlich Commit-Nachricht und Autor und
erzeugt einen Commit in der Ziel-Arbeitskopie. Der neue Commit-Hash muss
nicht exakt dem Original entsprechen. Bei einem fehlgeschlagenen git am
in dieser Test-Arbeitskopie:

    git am --abort

Nouveau-Patches haben ebenfalls Kernel-Root-Pfade und werden in einer
entsprechend vorbereiteten Kernel-Arbeitskopie angewendet.

## 8. Was bedeutet ein erfolgreicher Patch-Test?

| Prüfung | Aussage |
|---|---|
| Export | Ein Commit wurde als Patch gespeichert |
| Check gegen Parent | Der Patch ist auf der ursprünglichen Basis anwendbar |
| Check gegen Integrationsbasis | Der Patch passt auf den tatsächlich vorgesehenen Quellstand |
| Kompilierung | Der geänderte Code baut erfolgreich |
| Hardwaretest | Die Änderung funktioniert auf dem Zielgerät unter den getesteten Bedingungen |

Die letzten drei Schritte sind separate Prüfungen. Der Patch-Export beweist
weder ABI-Kompatibilität noch Secure-Boot-Vertrauen noch sichere
GPU-Takt-/Spannungswechsel.

Für beide Bereiche gilt: kleine abgegrenzte Änderungen, nachvollziehbare
Commit-Nachrichten, eigene Patch-Nummern je Bereich, dokumentierte
Abhängigkeiten, keine Duplikate. Mehrere Commits werden in ihrer
Abhängigkeitsreihenfolge einzeln exportiert, nicht als unkontrollierter
Gesamt-Diff zwischen beliebigen Kernelständen.

## 9. Validierungsstand dieses Hilfsskripts

Erfolgreich geprüft am 30.12.2026 mit kleinen künstlichen Git-Repositories:

- Bash-Syntax und normaler Kernel-Patch-Export.
- Nouveau-Patch aus einem Kernel-Root und aus einem driver-only-Repository.
- Normalisierte Nouveau-Pfade: Patch im passenden Kernel-Root angewendet
  und Ergebnis mit der geänderten isolierten Datei verglichen.
- Export eines Binär-Patches mit Git-Binary-Diff.
- Ablehnung bereits vergebener Patch-Nummern.
- Ablehnung falscher oder gemischter Teilprojekt-Commits.
- Ablehnung eines Commits mit einer Datei der Endung .key.
- Echte staged/unstaged Änderungen bleiben beim Export erhalten.

Der vollständige GPU-Chef-Worktree auf deinem PC wurde dafür nicht
verwendet oder verändert; der lokale Einsatz ist der nächste Test.
Eine erneute Kompilierung ist dafür nicht notwendig.
