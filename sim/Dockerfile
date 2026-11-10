# Runtime for the wow-ui-sim Linux release, which needs glibc 2.43 and ICU 78;
# Debian stable is too old. x86-64 only: on Apple Silicon it runs under
# emulation, which is fine for load tests.
FROM --platform=linux/amd64 archlinux:latest
RUN pacman -Syu --noconfirm --disable-sandbox icu alsa-lib openssl openssl-3 \
        vulkan-swrast mesa fontconfig ttf-dejavu \
    && pacman -Scc --noconfirm
