# Bazzite mit gpu-unlock (RTX 3060)

Eigenes Bazzite-Abbild mit dem Kernelmodul [gpu-unlock](https://github.com/Zagitta/gpu-unlock) 2.0.0.
GitHub baut das Modul passend zum jeweiligen Bazzite-Kernel. Die dazugehörige
NVIDIA-Firmware wird auf dem eigenen PC erzeugt und landet nicht im öffentlichen Abbild.

**Nutzen laut Projekt:** Bildgenerierung (ComfyUI, FP16/BF16) etwa 30–55 % schneller,
GGUF-Modelle in llama.cpp 0–15 %, Spiele unverändert.

**Voraussetzung:** Secure Boot ist aus. Das Modul ist nicht signiert. Spiele, die
Easy Anti-Cheat Linux v2 verlangen, laufen damit nicht.

Alle Befehle im Ordner `bazzite-gpu-unlock` ausführen, das Skript immer **ohne** sudo.

## 1. PC prüfen

```
bash pc/gpu-unlock-pc.sh pruefen
```

Ändert nichts am System. Alle drei Zeilen müssen `[ok]` zeigen. In
`ausgabe/diagnose.txt` steht unter „Abbild“ das aktuelle Bazzite. Ist es nicht
`bazzite-nvidia-open:stable`, muss `BASE_IMAGE` in `.github/workflows/build.yml`
angepasst werden.

## 2. Firmware erzeugen

```
bash pc/gpu-unlock-pc.sh firmware
```

Lädt zwei NVIDIA-Pakete (mehrere hundert MB), prüft die Prüfsummen und legt vier Dateien
in `~/.cache/gpu-unlock-pc` ab. Installiert noch nichts.

## 3. Abbild auf GitHub bauen

1. Auf GitHub ein leeres, öffentliches Repo `bazzite-gpu-unlock` anlegen.
2. Hochladen:
   ```
   git init -b main
   git add .
   git commit -m "Erststand"
   git remote add origin https://github.com/Bambusbjoern/bazzite-gpu-unlock.git
   git push -u origin main
   ```
3. Der Bau startet von selbst (Reiter „Actions“). Er bricht ab, wenn das Modul nicht
   zum Kernel passt oder nicht vor dem NVIDIA-Treiber geladen würde.
4. Danach im GitHub-Profil unter „Packages“ das Paket `bazzite-gpu-unlock` auf
   **public** stellen.

## 4. Auf das eigene Abbild umstellen

Erst das jetzige, funktionierende System als Rückweg festhalten:

```
sudo ostree admin pin 0
rpm-ostree rebase ostree-unverified-registry:ghcr.io/bambusbjoern/bazzite-gpu-unlock:stable
systemctl reboot
```

`pin 0` meint den obersten Eintrag in `rpm-ostree status`. Das muss der mit dem Punkt (●)
sein, also das laufende System. Sonst vorher neu starten.

Nach dem Neustart ist noch nichts freigeschaltet. Erst testen, ob alles normal läuft.

## 5. Freischalten

```
bash pc/gpu-unlock-pc.sh aktivieren
```

Danach den PC ganz ausschalten und wieder einschalten. Der Bildschirm kann beim Start
kurz schwarz bleiben. Dann:

```
bash pc/gpu-unlock-pc.sh status
```

Am Ende muss `ERGEBNIS: aktiv` stehen.

## Rückweg

- **Nur die Freischaltung entfernen:** `bash pc/gpu-unlock-pc.sh entfernen`, neu starten.
- **PC startet nicht richtig:** im Startmenü (GRUB) den älteren Eintrag wählen.
- **Zurück zum normalen Bazzite:** erst `entfernen`, dann
  ```
  rpm-ostree rebase ostree-image-signed:docker://ghcr.io/ublue-os/bazzite-nvidia-open:stable
  systemctl reboot
  ```
- **Festgehaltenes System wieder freigeben:** Nummer in `rpm-ostree status` abzählen
  (oben ist 0), dann `sudo ostree admin pin --unpin NUMMER`.

## Updates

GitHub baut jeden Montag neu, der PC holt sich das Ergebnis über die normalen
Bazzite-Updates. Zwei Dinge im Blick behalten:

- Schlägt ein Bau fehl, bleibt der PC auf dem alten Stand und bekommt **auch keine
  Sicherheitsupdates**. GitHub schickt dann normalerweise eine Mail.
- GitHub schaltet Zeitpläne in öffentlichen Repos nach 60 Tagen ohne Aktivität ab. Dann
  unter „Actions“ wieder einschalten.

Neuere gpu-unlock-Version: `GPU_UNLOCK_REF` in `gpu-unlock.env` ändern, hochladen, danach
`firmware` und `aktivieren` erneut ausführen. Braucht die neue Version andere Firmware,
muss auch das PC-Skript angepasst werden.

## Was getestet ist

Ohne echten Bazzite-Rechner geprüft: Modul 2.0.0 kompiliert (Kernel 7.0), Ladereihenfolge
im initramfs, Abbruch bei Fehlern, Ablauf des PC-Skripts mit nachgestellten Befehlen.

**Noch nicht getestet:** Bau gegen den aktuellen Bazzite-Kernel, Erzeugen der Firmware,
Freischaltung auf der echten Karte.

Der Weg über Firmware in `/etc` und Kernel-Parameter stammt aus
[bazzite-dx-silver-goggles](https://github.com/nklowns/bazzite-dx-silver-goggles). Dort läuft
er mit gpu-unlock 1.0.0 auf einer RTX 3060 Laptop.
