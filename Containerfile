# Bazzite plus Kernelmodul gpu_unlock.
# Die NVIDIA-Firmware ist absichtlich NICHT enthalten (Lizenz, oeffentliches Abbild).
# Sie wird auf dem eigenen PC erzeugt: pc/gpu-unlock-pc.sh
ARG BASE_IMAGE=ghcr.io/ublue-os/bazzite-nvidia-open:stable

# --- 1. Modul gegen genau den Kernel des Basis-Abbilds bauen (wird verworfen) ---
FROM ${BASE_IMAGE} AS modulbau
ARG GPU_UNLOCK_REPO
ARG GPU_UNLOCK_REF
ARG GPU_UNLOCK_IDS
COPY build_files/modul.sh /tmp/modul.sh
RUN GPU_UNLOCK_REPO="${GPU_UNLOCK_REPO}" \
    GPU_UNLOCK_REF="${GPU_UNLOCK_REF}" \
    GPU_UNLOCK_IDS="${GPU_UNLOCK_IDS}" \
    bash /tmp/modul.sh /ausgabe

FROM scratch AS ctx
COPY build_files/build.sh /build.sh
COPY --from=modulbau /ausgabe/gpu_unlock.ko /gpu_unlock.ko

# --- 2. Fertiges Abbild: Bazzite + Modul + neues initramfs ---
FROM ${BASE_IMAGE}
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=tmpfs,dst=/tmp \
    bash /ctx/build.sh /ctx/gpu_unlock.ko
RUN bootc container lint
