#!/usr/bin/env bash
# gpu-unlock auf dem eigenen Bazzite-PC pruefen, einrichten und wieder entfernen.
# Aufruf ohne sudo:  bash pc/gpu-unlock-pc.sh <pruefen|firmware|aktivieren|status|entfernen>
set -euo pipefail

BASIS="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../gpu-unlock.env
source "$BASIS/gpu-unlock.env"

AUSGABE="$BASIS/ausgabe"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/gpu-unlock-pc"
NV=610.43.03
FW_BASIS=/etc/gpu-unlock
FW="$FW_BASIS/fw/gpu-unlock/$NV"
KARG_FW="firmware_class.path=$FW_BASIS/fw"
KARG_AN="gpu_unlock.targets=all"
MODUL="/usr/lib/modules/$(uname -r)/extra/gpu_unlock.ko"
# Nur diese vier Dateien braucht die RTX-30-Familie (GA102 bis GA106).
DATEIEN=(booter_load_ga102.bin gsp_boot_ga102.bin gsp_boot_desc_ga102.bin gsp_ga10x.bin)

NV_SRC="NVIDIA-kernel-module-source-$NV"
NV_RUN="NVIDIA-Linux-x86_64-$NV-no-compat32.run"
# Pruefsummen aus packaging/rpm/gpu-unlock.spec von gpu-unlock 2.0.0
SHA_SRC=7e118923c7a23edc36114d63273a46e3e04e9af98695a42203e7ac2dfe9fc1dc
SHA_RUN=e084451db730a6df29d3d74f655749c4d236e3c945f7d94b5205e84318fe2f90

abbruch() { echo "ABBRUCH: $*" >&2; exit 1; }
karte() { lspci -nn -d 10de: | grep -E 'VGA|3D' || true; }
karte_ok() {
    local id liste
    liste="$(karte)"
    for id in $GPU_UNLOCK_IDS; do
        if grep -qi "10de:${id#0x}" <<<"$liste"; then return 0; fi
    done
    return 1
}
secureboot_aus() {
    local sb
    sb="$(mokutil --sb-state 2>&1 || true)"
    grep -qiE "SecureBoot disabled|doesn't support Secure Boot|EFI variables are not supported" <<<"$sb"
}
# Erst einlesen, dann suchen: "befehl | grep -q" kann mit pipefail faelschlich scheitern.
im_status() { # Suchmuster [Optionen fuer rpm-ostree status]
    local muster="$1" st
    shift
    st="$(rpm-ostree status "$@")"
    grep -q "$muster" <<<"$st"
}
lockdown_aus() { ! grep -qE '\[(integrity|confidentiality)\]' /sys/kernel/security/lockdown 2>/dev/null; }

pruefen() {
    mkdir -p "$AUSGABE"
    local datei="$AUSGABE/diagnose.txt" p
    {
        echo "== Datum";            date -Is
        echo "== Kernel";           uname -r
        echo "== Abbild";           rpm-ostree status 2>&1 || true
        echo "== Secure Boot";      mokutil --sb-state 2>&1 || true
        echo "== Lockdown";         cat /sys/kernel/security/lockdown 2>&1 || true
        echo "== Grafikkarte";      karte
        echo "== NVIDIA-Treiber";   cat /proc/driver/nvidia/version 2>&1 || true
        echo "== Kernel-Parameter"; cat /proc/cmdline
        echo "== Modul im Abbild";  ls -l "$MODUL" 2>&1 || true
        echo "== Firmware";         ls -l "$FW" 2>&1 || true
        echo "== Kernel-Header";    ls -d "/usr/lib/modules/$(uname -r)/build/Makefile" 2>&1 || true
        echo "== dracut nvidia";    cat /usr/lib/dracut/dracut.conf.d/99-nvidia.conf 2>&1 || true
        echo "== Platz";            df -h /boot /var 2>&1 || true
        echo "== Programme"
        for p in git curl python3 tar xz zstd sha256sum; do
            command -v "$p" || echo "FEHLT: $p"
        done
        echo "== Log";              journalctl -k -b --no-pager 2>/dev/null | grep -i gpu_unlock || echo "(keine Eintraege)"
    } >"$datei"
    echo "Gespeichert: $datei"
    karte_ok       && echo "[ok] Karte wird unterstuetzt" || echo "[!!] Karte nicht in der Liste ($GPU_UNLOCK_IDS)"
    secureboot_aus && echo "[ok] Secure Boot ist aus"     || echo "[!!] Secure Boot ist an oder unklar"
    lockdown_aus   && echo "[ok] Kernel-Lockdown ist aus" || echo "[!!] Kernel-Lockdown ist an, das Modul wuerde nicht laden"
}

laden() { # URL Datei SHA256
    if [[ -f "$2" ]] && sha256sum -c --status <<<"$3  $2"; then echo "Schon da: ${2##*/}"; return; fi
    echo "Lade ${2##*/} ..."
    curl -fL --proto '=https' --progress-bar -o "$2.teil" "$1"
    sha256sum -c --status <<<"$3  $2.teil" || { rm -f "$2.teil"; abbruch "Pruefsumme von ${2##*/} stimmt nicht."; }
    mv "$2.teil" "$2"
}

# Erzeugt die Firmware nur im Cache-Ordner. Braucht kein sudo, aendert nichts am System.
firmware() {
    local p d
    for p in git curl python3 tar xz zstd; do command -v "$p" >/dev/null || abbruch "$p fehlt."; done
    mkdir -p "$CACHE"
    laden "https://download.nvidia.com/XFree86/NVIDIA-kernel-module-source/$NV_SRC.tar.xz" "$CACHE/$NV_SRC.tar.xz" "$SHA_SRC"
    laden "https://download.nvidia.com/XFree86/Linux-x86_64/$NV/$NV_RUN" "$CACHE/$NV_RUN" "$SHA_RUN"

    rm -rf "$CACHE/quelle" "$CACHE/nv" "$CACHE/fertig"
    mkdir -p "$CACHE/nv" "$CACHE/fertig"
    git init -q "$CACHE/quelle"
    git -C "$CACHE/quelle" fetch -q --depth 1 "$GPU_UNLOCK_REPO" "$GPU_UNLOCK_REF"
    git -C "$CACHE/quelle" checkout -q FETCH_HEAD
    tar -xf "$CACHE/$NV_SRC.tar.xz" -C "$CACHE/nv"
    # Der NVIDIA-Installer wird nur ausgelesen, nicht ausgefuehrt.
    python3 "$CACHE/quelle/firmware/extract_gsp.py" "$CACHE/$NV_RUN" "$CACHE/fertig"
    python3 "$CACHE/quelle/firmware/extract_boot_assets.py" "$CACHE/nv/$NV_SRC" "$CACHE/fertig"
    for d in "${DATEIEN[@]}"; do [[ -s "$CACHE/fertig/$d" ]] || abbruch "$d wurde nicht erzeugt."; done
    rm -rf "$CACHE/nv"
    echo "OK: Firmware liegt in $CACHE/fertig (noch nicht installiert)."
}

aktivieren() {
    local d
    [[ -f "$MODUL" ]] || abbruch "Das laufende System enthaelt das Modul nicht. Erst auf das eigene Abbild umstellen und neu starten."
    karte_ok || abbruch "Karte nicht in der Liste ($GPU_UNLOCK_IDS)."
    secureboot_aus || abbruch "Secure Boot ist an oder unklar. Das Modul ist nicht signiert."
    lockdown_aus || abbruch "Kernel-Lockdown ist an. Das Modul wuerde nicht laden."
    if im_status 'Initramfs: regenerate' -b; then
        abbruch "Lokale initramfs-Erzeugung ist an. Bitte erst klaeren (rpm-ostree initramfs --disable)."
    fi
    for d in "${DATEIEN[@]}"; do [[ -s "$CACHE/fertig/$d" ]] || abbruch "Firmware fehlt. Erst 'firmware' ausfuehren."; done

    sudo install -d -m 755 "$FW"
    for d in "${DATEIEN[@]}"; do sudo install -m 644 "$CACHE/fertig/$d" "$FW/"; done
    sudo rpm-ostree initramfs-etc --track="$FW_BASIS"
    sudo rpm-ostree kargs --append-if-missing="$KARG_FW" --append-if-missing="$KARG_AN"
    echo
    echo "Vorgemerkt. PC ganz ausschalten (nicht nur neu starten), einschalten, dann 'status'."
}

status() {
    local ok=1 log d
    log="$(journalctl -k -b --no-pager 2>/dev/null | grep 'gpu_unlock' || true)"
    if [[ -f "$MODUL" ]]; then echo "[ok] Modul im Abbild"; else echo "[!!] Modul fehlt im Abbild"; ok=0; fi
    if grep -q "gpu_unlock.targets=" /proc/cmdline; then echo "[ok] Kernel-Parameter aktiv"; else echo "[!!] Kernel-Parameter fehlt"; ok=0; fi
    for d in "${DATEIEN[@]}"; do [[ -s "$FW/$d" ]] || { echo "[!!] Firmware fehlt: $d"; ok=0; }; done
    if im_status "InitramfsEtc:.*$FW_BASIS" -b; then echo "[ok] Firmware im initramfs"; else echo "[!!] Firmware nicht im initramfs"; ok=0; fi
    if grep -q 'gpu_unlock: unlocked$' <<<"$log"; then echo "[ok] Karte wurde beim Start freigeschaltet"; else echo "[!!] Keine Freischaltung im Log"; ok=0; fi
    mkdir -p "$AUSGABE"
    { date -Is; uname -r; echo "${log:-(keine Eintraege)}"; } >"$AUSGABE/status.txt"
    if ((ok)); then echo "ERGEBNIS: aktiv"; else echo "ERGEBNIS: nicht aktiv (Log: $AUSGABE/status.txt)"; return 1; fi
}

entfernen() {
    sudo rpm-ostree kargs --delete-if-present="$KARG_AN" --delete-if-present="$KARG_FW"
    if im_status "InitramfsEtc:.*$FW_BASIS"; then
        sudo rpm-ostree initramfs-etc --untrack="$FW_BASIS"
    fi
    sudo rm -rf "$FW_BASIS"
    echo "Entfernt, wirksam nach dem naechsten Neustart. Das Modul im Abbild bleibt ohne Parameter untaetig."
}

((EUID)) || abbruch "Bitte ohne sudo starten, das Skript fragt selbst danach."
case "${1:-}" in
    pruefen|firmware|aktivieren|status|entfernen) "$1" ;;
    *) echo "Aufruf: bash pc/gpu-unlock-pc.sh <pruefen|firmware|aktivieren|status|entfernen>" >&2; exit 64 ;;
esac
