#!/usr/bin/env bash
# Baut gpu_unlock.ko gegen den Kernel des Basis-Abbilds.
# Laeuft nur in der Wegwerf-Baustufe des Containerfile.
set -euo pipefail

AUSGABE="${1:?Zielordner fehlt}"
: "${GPU_UNLOCK_REPO:?}" "${GPU_UNLOCK_REF:?}" "${GPU_UNLOCK_IDS:?}"

KVER="$(rpm -q kernel-core --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort -V | tail -n1)"
KBUILD="/usr/lib/modules/${KVER}/build"
echo "Kernel: ${KVER}"

fehlt=()
for p in git gcc make; do command -v "$p" >/dev/null || fehlt+=("$p"); done
if ((${#fehlt[@]})); then dnf5 -y install "${fehlt[@]}"; fi

# Bazzite liefert kernel-devel selbst mit. Der zweite Weg ist nur ein Notnagel.
[[ -e "${KBUILD}/Makefile" ]] || dnf5 -y install "kernel-devel-${KVER}" || true
[[ -e "${KBUILD}/Makefile" ]] || { echo "FEHLER: kernel-devel fuer ${KVER} fehlt." >&2; exit 1; }

SRC="$(mktemp -d)"
git init -q "$SRC"
git -C "$SRC" fetch -q --depth 1 "$GPU_UNLOCK_REPO" "$GPU_UNLOCK_REF"
git -C "$SRC" checkout -q FETCH_HEAD
echo "gpu-unlock: $(cat "$SRC/VERSION") (${GPU_UNLOCK_REF})"

# Ohne passende Geraete-ID wuerde das Modul laden, aber still nichts tun.
for id in $GPU_UNLOCK_IDS; do
    grep -rqi --include='*.c' "\b${id}\b" "$SRC/kernel/gpu_unlock" ||
        { echo "FEHLER: Geraete-ID ${id} fehlt in diesem gpu-unlock-Stand." >&2; exit 1; }
done

make -C "$SRC/kernel/gpu_unlock" KDIR="$KBUILD"
KO="$SRC/kernel/gpu_unlock/gpu_unlock.ko"
MAGIC="$(modinfo -F vermagic "$KO" | cut -d' ' -f1)"
[[ "$MAGIC" == "$KVER" ]] || { echo "FEHLER: Modul ist fuer '${MAGIC}', nicht '${KVER}'." >&2; exit 1; }

install -Dm644 "$KO" "${AUSGABE}/gpu_unlock.ko"
echo "OK: gpu_unlock.ko fuer ${KVER} gebaut."
