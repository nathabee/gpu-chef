# GPU-Chef N001 — Stock-Nouveau Deployment und Driver Selector

Stand: 30.12.2026. Nur Build004, 7.0.0-999-generic, amd64, HP 15 / GF117 10de:1140.
Ein Kernel, kein Austausch der originalen Paketdateien, kein Reboot durch die Skripte.

## 1. Entwicklungs-PC

Die Skripte benötigen das vorhandene gemeinsame `scripts/lib/reference.sh` und
`scripts/deploy/verify-packages.sh`. Sie ergänzen die gemeinsame Deployment-Infrastruktur
und verändern keine vorhandenen Kernel-Pakete, Schlüssel oder gemeinsamen Skripte.

Nach der erfolgreichen N001-Kompilierung im bereits bekannten Workspace:

```bash
cd ~/coding/github/gpu-chef
./nouveau/scripts/prepare-deploy.sh --check nouveau/work/N001-stock-WzFJwe
```

Der Check prüft den Referenzcommit, die drei bekannten Build004-Dateihashes,
die Paketmanifestdatei, die lokale Quelle gegen jeden Git-Blob, die Konfiguration,
alle 670 importierten Symbolversionen, Vermagic, Abhängigkeiten und Modalias-Liste.
Ein abweichender srcversion-Wert wird protokolliert, aber nicht mit Vermagic verwechselt.
Der Check erzeugt keine Signatur und kein dauerhaftes Deployment.

Wenn der Check erfolgreich war:

```bash
./nouveau/scripts/prepare-deploy.sh --create nouveau/work/N001-stock-WzFJwe
```

Das Skript verifiziert das lokale Schlüsselpaar. Es kopiert das rohe Modul, entfernt
DWARF-Debugdaten aus der Kopie (nicht dem Original), prüft anschließend BTF und
Symbolversionen, signiert mit dem in Build004 konfigurierten Digest über
`scripts/sign-file` und überprüft die angehängte CMS-Signatur gegen das vorhandene
öffentliche Zertifikat. Falls ein Schritt scheitert, wird kein fertiges Deployment
publiziert. Die tatsächliche Vertrauensentscheidung beim Laden trifft der Zielkernel.

Ergebnis:

```text
deploy/nouveau/N001/
├── modules/stock/nouveau.ko
├── gpuchef-boot.cert.der
├── reference/
├── scripts/select.sh
├── scripts/verify-signature.py
├── README.md
└── SHA256SUMS
```

Nur diesen Ordner auf den USB-Stick kopieren. Keine Schlüsseldatei kopieren.
Ein bereits vorhandener N001-Ordner wird nicht überschrieben; gegebenenfalls
vor einem neuen Versuch gezielt archivieren. Die bestehenden Build004-Pakete
bleiben vollständig unverändert.

## 2. HP-Laptop: zuerst nur prüfen

Den Ordner vom USB-Stick in einen neuen lokalen Ordner, z.B.
`~/gpuchef/nouveau-deploy/N001`, kopieren. Nicht die historischen Benchmarks
oder vorhandene Deployment-Verzeichnisse überschreiben. Dann:

```bash
cd ~/gpuchef/nouveau-deploy/N001
sha256sum --strict -c SHA256SUMS
bash scripts/select.sh --status
sudo bash scripts/select.sh --check stock
```

`--check` prüft unter anderem die PCI- und Subsystem-ID, das installierte
Build004-Modulpaket, den SHA256-Hash der tatsächlichen originalen Moduldatei,
Secure Boot, MOK-Eintragung, Vermagic, Symbolversionen und die CMS-Signatur.
Eine vorhandene alternative Kernel/Initramfs-Kombination muss erkannt werden.

**Vor --apply:** Im GRUB-Menü einen bekannten bootfähigen Rückfallweg
verifizieren. Für den Intel-Laptop kann auch Build004 mit vorübergehendem
Kernelparameter `module_blacklist=nouveau` als Rettungsweg geprüft werden.
Dabei bleibt Secure Boot aktiviert. Nicht allein auf die Existenz einer
Initramfs-Datei als Bootnachweis vertrauen. Wenn kein Rückfallweg bestätigt
ist, nicht installieren.

Die MOK-Prüfung alleine garantiert nicht, dass die Build004-Kernel-Keyrings
das Zertifikat tatsächlich für Module akzeptieren. Das ist Gegenstand des
N001-Hardwaretests.

## 3. Wechsel auf N001

Erst nach Prüfung der Ausgabe:

```bash
sudo bash scripts/select.sh --apply stock
```

Explizit mit `stock` bestätigen. Das Skript sichert die bestehende Initramfs
und ggf. die bisherige verwaltete Modulvariante unter
`/var/backups/gpuchef/nouveau/7.0.0-999-generic/`.

Es legt ausschließlich
`/lib/modules/7.0.0-999-generic/updates/gpuchef/nouveau.ko` an,
prüft die neue Auflösung mit modinfo nach depmod, regeneriert die Initramfs
und kontrolliert den Nouveau-Pfad darin, falls enthalten. Bei einem
festgestellten Fehler versucht es, die vorige Auswahl und die gesicherte
Initramfs wiederherzustellen. Ein Stromausfall oder ein fehlgeschlagener
Rollback erfordert manuelle Wiederherstellung. **Bei einem Fehler nicht rebooten.**

Das Paketmodul im kernel/-Verzeichnis wird nicht verändert. Kein modprobe -r,
kein Live-Treibertausch und kein automatischer Neustart.

Erst nach erfolgreicher Ausgabe manuell rebooten.

## 4. Nach dem Neustart

```bash
uname -r
mokutil --sb-state
cat /sys/kernel/security/lockdown
cat /proc/sys/kernel/tainted
bash scripts/select.sh --status
sudo journalctl -b -k --no-pager | grep -Ei 'nouveau|module verification|signature|lockdown'
DRI_PRIME=pci-0000_09_00_0 glxinfo -B
```

modinfo -n zeigt die Auswahl auf der Festplatte; /sys/module/nouveau/srcversion
zeigt die tatsächlich geladene Variante, sofern vom Kernel exportiert.
Der neue externe Build kann den Out-of-tree-Taint setzen, auch bei gültiger
Signatur. Nicht als Secure-Boot-Fehler interpretieren, aber dokumentieren.
Danach Referenzbenchmarks, Runtime-PM, Suspend, Reboot und Shutdown validieren.

## 5. Original wieder auswählen

```bash
sudo bash scripts/select.sh --check original
sudo bash scripts/select.sh --apply original
```

Explizit mit `original` bestätigen. Nur die verwaltete Override-Datei wird
entfernt, depmod und update-initramfs laufen erneut. Nach erfolgreicher
Ausgabe manuell rebooten. Das Skript erlaubt diesen Rückwechsel auch aus
einem alternativen Kernel auf demselben HP, sofern Build004 installiert ist.

### Manueller Notfallweg

Falls Build004 wegen des Testmoduls nicht startet: in GRUB den geprüften
Alternativkernel oder Build004 mit `module_blacklist=nouveau` wählen. Sobald
das System läuft, das obige Restore-Skript verwenden. Falls das Skript
nicht verfügbar ist, nur den bekannten Override entfernen und den
Modulindex/Initramfs explizit für Build004 neu erzeugen:

```bash
sudo rm -f /lib/modules/7.0.0-999-generic/updates/gpuchef/nouveau.ko
sudo depmod -a 7.0.0-999-generic
sudo update-initramfs -u -k 7.0.0-999-generic
modinfo -k 7.0.0-999-generic -n nouveau
```

Nur manuell neu starten, wenn der originale Paketmodulpfad angezeigt wird
und die Regenerierung erfolgreich war. Bei einem Fehler das gespeicherte
Initramfs-Backup verwenden und Ursache klären.

## 6. Weitere Varianten

Der Selector ist bewusst zunächst auf `stock` und `original` beschränkt.
Nouveau-fix und nouveau-dkms dürfen erst nach Review, Portierung auf das
exakte Build004-ABI, separater Kompilierung und Signatur als weitere
Auswahloptionen freigegeben werden. Keine direkten Upstream-Installer
ausführen. Keine Änderungen an P-States oder der GF117-PMU mit N001.

Nur Skripte, Dokumentation und Tests in Git übernehmen; generierte Pakete,
Module, Schlüssel und lokale Build-Artefakte bleiben privat/lokal.
