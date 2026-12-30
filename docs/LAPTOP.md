# GPU-Chef — USB-Installation auf dem HP 15 Notebook

Stand: 30.12.2026. Nur der Ziel-Laptop erhält den experimentellen Kernel.

## 1. Bereitstellung

Auf dem Entwicklungs-PC `./scripts/deploy.sh --create build004` oder mit einer
neuen, vollständig signierten Build-ID ausführen. Kopiere den Ordner
`deploy/gpuchef/` auf den USB-Stick. Der Leaf-Ordner heißt bewusst weiter
gpuchef, damit die vorhandenen Laptop-Pfade kompatibel bleiben.

Wenn auf dem Laptop bereits ~/gpuchef mit historischen Benchmarks liegt,
keinen vorhandenen Ordner blind überschreiben. Kopiere das neue Deployment
in einen separaten Ordner, beispielsweise ~/gpuchef-build004-test.
Die Skripte verwenden relative Pfade zu ihrem Projektordner. Backups der
alten Messdaten behalten.

## 2. Checks und Installation

Im kopierten Ordner:

```bash
chmod +x scripts/*.sh
./scripts/verify-packages.sh
./scripts/install.sh --check
```

Die Prüfung validiert SHA256SUMS (Integrität, nicht Authentizität allein),
Paketnamen, Versionen, Secure Boot, bei aktiviertem Secure Boot die
PE-Signatur und das bereits enrollte öffentliche Zertifikat.
Falls sbsigntool fehlt: `sudo apt install sbsigntool`.
MOK-Zustand kann bei Berechtigungsfehlern zusätzlich mit
`sudo mokutil --test-key packages/gpuchef-boot.cert.der` geprüft werden.
Bei einem nicht enrollten Schlüssel stoppen und die Zertifikatsidentität
prüfen. Secure Boot nicht deaktivieren.

Nur wenn die APT-Simulation erfolgreich ist und der neue Kernel tatsächlich
installiert werden soll:

```bash
./scripts/install.sh --apply
```

Das Skript prüft das HP-Zielmodell und einen anderen vorhandenen Kernel mit
Initramfs, erfordert Bestätigung, installiert nur Image und passende Module
mit apt --no-remove und startet nicht automatisch neu. Header und Tools
können nach Bedarf aus demselben Build separat installiert werden.
Eine weitere bootfähige Installation ist trotzdem vorab im GRUB-Menü zu
verifizieren. Gleichnamige Kernelpakete können Build004 ersetzen.
Keine experimentelle Variante mit derselben ABI darüber installieren.

## 3. Nach dem Neustart

```bash
uname -r
mokutil --sb-state
cat /proc/sys/kernel/tainted
./scripts/test.sh
./scripts/benchmark.sh boot ssd "dvd-removed-$(date +%Y%m%d-%H%M%S)"
./scripts/benchmark.sh gpu-intel ssd "dvd-removed-$(date +%Y%m%d-%H%M%S)"
./scripts/benchmark.sh gpu-nvidia ssd "dvd-removed-$(date +%Y%m%d-%H%M%S)"
```

GLX-Benchmarks in der grafischen Sitzung ausführen. Für CPU-Software-Rendering
separat llvmpipe verwenden. GPU-Manager-Maskierung und GRUB-Zeiten dokumentieren.
Nicht verschiedene Kernel/Storage/Temperatur- und Mesa-Bedingungen verwechseln.

## 4. Rollback

```bash
./scripts/rollback.sh
```

Das Skript zeigt die erkannten Kernel-/Initramfs-Paare und die manuellen
GRUB-Schritte. Es entfernt absichtlich keinen Kernel und rebootet nicht.
Im GRUB-Menü unter Advanced options for Ubuntu einen bekannten
funktionierenden Kernel wählen. Build004 bleibt der Referenzkernel;
ein neuer experimenteller Kernel darf ihn nicht verdrängen.
