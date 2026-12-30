# Validierungsstatus 0.2.0

Erstellung und Prüfung mit den vom Nutzer am 30.12.2026 bereitgestellten
Originalskripten; keine Verbindung zu seinem lokalen Entwicklungs-PC.

Erfolgreich geprüft:
- bash -n für alle Shell-Skripte.
- prepare.sh --check und build.sh --check mit einem künstlichen lokalen Git-Kernel-Repository.
- Der Schutz vor einer Vorbereitung mit vorhandenen debian/build-Artefakten.
- clean.sh löscht das Build-Verzeichnis nicht.
- test.sh und deploy.sh --check mit künstlichen, nur für den Test erzeugten DEB-Paketen.
- deploy.sh --create erzeugt die USB-Ordnerstruktur und executable Laptop-Skripte.
- Zweites Deployment bewahrt das vorherige Deployment und dessen Logs im Archiv auf.
- Manipulierte Datei wird durch die SHA256-Prüfung abgelehnt.
- Root-.gitignore ignoriert beispielhafte Schlüssel, Kernelquellen,
  generierte Pakete sowie lokale data-/deploy-/Nouveau-Upstream-Verzeichnisse.

Nicht überprüft: Zugriff auf den historischen Launchpad-Ref, echter
Build004-Capture, vollständiger Linux-Kernelbuild, Ubuntu-Paket-Repack,
tatsächliche sbsign-Operation, Secure-Boot/MOK-Installationsvorgang,
Hardwaretests und separate Nouveau-Modulkompilierung. Kein binäres
Testpaket, Zertifikat oder Schlüssel ist in diesem Update enthalten.

Das Update übernimmt die vier zuvor vorhandenen Laptop-Analyse-Skripte
unverändert. Der Build- und Signier-Kern aus den ursprünglichen Skripten
wurde erhalten und durch Prüfungen/Ausgabeordner ergänzt. Vor einer
realen Build-/Installationsaktion ist die jeweilige Prüffunktion auszuführen.
