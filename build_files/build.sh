#!/usr/bin/env bash
# Setzt das fertige Modul ins Abbild ein, baut das initramfs neu und prueft es.
# Laeuft NUR beim Bau auf GitHub, nie auf dem eigenen PC.
set -euo pipefail

KO="${1:?Pfad zu gpu_unlock.ko fehlt}"
KVER="$(rpm -q kernel-core --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort -V | tail -n1)"
INITRAMFS="/usr/lib/modules/${KVER}/initramfs.img"

DRACUT=/usr/bin/dracut
[[ -x /usr/libexec/rpm-ostree/wrapped/dracut ]] && DRACUT=/usr/libexec/rpm-ostree/wrapped/dracut

VORHER="$(mktemp)"; NACHHER="$(mktemp)"
lsinitrd "$INITRAMFS" >"$VORHER"

install -Dm644 "$KO" "/usr/lib/modules/${KVER}/extra/gpu_unlock.ko"
depmod -a "$KVER"

# "05-" sortiert vor Bazzites 99-nvidia.conf: gpu_unlock muss vor nvidia laden.
cat >/usr/lib/dracut/dracut.conf.d/05-gpu-unlock.conf <<'CONF'
force_drivers+=" gpu_unlock "
CONF

# Gleiche Optionen wie Bazzites eigenes build-initramfs.sh, dazu ostree ausdruecklich.
# Hinweise auf fehlende gpu-unlock-Firmware sind hier normal, sie kommt vom PC.
DRACUT_NO_XATTR=1 "$DRACUT" --no-hostonly --kver "$KVER" --reproducible \
    --add "ostree fido2" --force "$INITRAMFS"
chmod 0600 "$INITRAMFS"

# --- Pruefung: lieber hier abbrechen als beim Booten ---
lsinitrd "$INITRAMFS" >"$NACHHER"
grep -q 'gpu_unlock\.ko' "$NACHHER" || { echo "FEHLER: gpu_unlock fehlt im initramfs." >&2; exit 1; }
# Was Bazzites eigenes initramfs zum Starten enthielt, muss auch das neue enthalten.
for muss in 'nvidia\.ko' 'ostree-prepare-root' 'fido2'; do
    if grep -q "$muss" "$VORHER" && ! grep -q "$muss" "$NACHHER"; then
        echo "FEHLER: ${muss} ist beim Neubau des initramfs verloren gegangen." >&2; exit 1
    fi
done
CONF="$(grep -oE '[^ ]*cmdline\.d/[^ ]*force_drivers\.conf' "$NACHHER" | head -n1 || true)"
[[ -n "$CONF" ]] || { echo "FEHLER: Liste der Vorab-Treiber fehlt im initramfs." >&2; exit 1; }
REIHE="$(lsinitrd -f "$CONF" "$INITRAMFS" |
    sed -n 's/^rd\.driver\.pre=//p' | grep -nxE 'gpu_unlock|nvidia' || true)"
echo "Ladereihenfolge im initramfs:"
echo "${REIHE:-(keine)}"
[[ "$(head -n1 <<<"$REIHE")" == *:gpu_unlock ]] ||
    { echo "FEHLER: gpu_unlock wird nicht vor nvidia geladen." >&2; exit 1; }
rm -f "$VORHER" "$NACHHER"
echo "OK: Abbild enthaelt gpu_unlock fuer ${KVER}."
