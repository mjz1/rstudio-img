# 4.6.1, not 4.6: rocker/rstudio:4.6 moved to Ubuntu 26.04 (see the check below).
ARG R_VERSION=4.6.1

FROM rocker/rstudio:${R_VERSION}

# Set shell to use pipefail for safer pipe operations
SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# Fail fast, and say why, on a base distro this file has not been ported to.
# Several steps are distro-specific (NVIDIA's CUDA apt repo, the Posit deb
# codename mapping), and on an unknown distro they fail with an unrelated-looking
# apt error -- rocker/rstudio:4.6 moving to 26.04 "resolute" surfaced as
# "cuda-cudart-12-9 has no installation candidate".
RUN . /etc/os-release && \
    case "${VERSION_CODENAME}" in \
      jammy|noble) ;; \
      *) echo "Unsupported base distro '${VERSION_CODENAME}'. Pin R_VERSION to a jammy/noble rocker tag, or port the CUDA and RStudio deb steps." >&2; exit 1 ;; \
    esac

# hadolint ignore=DL3008
RUN apt-get update -qq && apt-get install -y --no-install-recommends \
    automake \
    bowtie2 \
    bwidget \
    cargo \
    cmake \
    coinor-libclp-dev \
    dcraw \
    default-jdk \
    gdal-bin \
    git \
    gsfonts \
    haveged \
    imagej \
    imagemagick \
    jags \
    libapparmor-dev \
    libarchive-dev \
    libcairo2-dev \
    libcurl4-openssl-dev \
    libfftw3-dev \
    libfontconfig1-dev \
    libfreetype6-dev \
    libfribidi-dev \
    libgdal-dev \
    libgeos-dev \
    libgit2-dev \
    libgl1-mesa-dev \
    libglib2.0-dev \
    libglpk-dev \
    libglu1-mesa-dev \
    libgmp3-dev \
    libgpgme11-dev \
    libgsl0-dev \
    libharfbuzz-dev \
    libhdf5-dev \
    libhiredis-dev \
    libicu-dev \
    libimage-exiftool-perl \
    libjpeg-dev \
    libjq-dev \
    libleptonica-dev \
    libmagic-dev \
    libmagick++-dev \
    libmpfr-dev \
    libmysqlclient-dev \
    libnetcdf-dev \
    libnode-dev \
    libopenmpi-dev \
    libpng-dev \
    libpoppler-cpp-dev \
    libpq-dev \
    libproj-dev \
    libprotobuf-dev \
    libquantlib0-dev \
    librsvg2-dev \
    libsasl2-dev \
    libsecret-1-dev \
    libsndfile1-dev \
    libsodium-dev \
    libsqlite3-dev \
    libssh2-1-dev \
    libssl-dev \
    libtesseract-dev \
    libtiff-dev \
    libudunits2-dev \
    libwebp-dev \
    libxft-dev \
    libxml2-dev \
    libxslt-dev \
    libzmq3-dev \
    make \
    ocl-icd-opencl-dev \
    pandoc \
    pari-gp \
    perl \
    pkg-config \
    protobuf-compiler \
    python3 \
    rustc \
    saga \
    tcl \
    tesseract-ocr-eng \
    texlive \
    tk \
    tk-dev \
    tk-table \
    unixodbc-dev \
    zlib1g-dev \
    build-essential \
    curl \
    wget \
    less \
    vim \
    libssh-dev \
    && R CMD javareconf \
    && rm -rf /var/lib/apt/lists/*

# System CUDA runtime library (libcudart). Small (~5 MB) and shipped in every
# image, because R torch needs it and the driver alone does not suffice.
#
# What we learned (correcting an earlier assumption): --nv binds only the host
# *driver* (libcuda.so). It does NOT provide the CUDA *runtime* (libcudart).
# PyTorch's libtorch bundles a hash-mangled copy (libcudart-<hash>.so.12), but
# mlverse's liblantern.so -- the R torch bridge -- links the plain soname
# `libcudart.so.12` and loads it from the system via ldconfig. Without a system
# libcudart, `cuda_is_available()` is FALSE on a GPU node even though nvidia-smi
# works. This is exactly how rocker's (now retired) CUDA images worked: system
# CUDA runtime, found via ldconfig; see rocker-org/ml.
#
# Both current majors are installed so a cu12x torch build (needs libcudart.so.12)
# or a future cu13x build (libcudart.so.13) is covered; a newer cudart of a major
# is backward-compatible with all its builds, so exact minor versions do not
# matter. torch bundles its own cuBLAS/cuDNN, so those are deliberately NOT
# installed here -- they would be ~2 GB of weight torch never touches.
#
# WITH_CUDA (opt-in, still off) adds the FULLER runtime (cuBLAS, cuFFT, ...) via
# CUDA_RUNTIME_PACKAGES, for packages that dlopen the system versions beyond
# cudart (Python TensorFlow, nvcc-compiled code). See issue #14.
ARG WITH_CUDA=0
ARG CUDA_CUDART_PACKAGES="cuda-cudart-12-9 cuda-cudart-13-0"
ARG CUDA_RUNTIME_PACKAGES=""
# hadolint ignore=DL3008,DL4006
RUN . /etc/os-release && \
    distro="${ID}$(echo "${VERSION_ID}" | tr -d '.')" && \
    curl -fsSL "https://developer.download.nvidia.com/compute/cuda/repos/${distro}/x86_64/cuda-keyring_1.1-1_all.deb" \
      -o /tmp/cuda-keyring.deb && \
    dpkg -i /tmp/cuda-keyring.deb && rm -f /tmp/cuda-keyring.deb && \
    apt-get update -qq && \
    apt-get install -y --no-install-recommends ${CUDA_CUDART_PACKAGES} && \
    if [ "${WITH_CUDA}" = "1" ] && [ -n "${CUDA_RUNTIME_PACKAGES}" ]; then \
      apt-get install -y --no-install-recommends ${CUDA_RUNTIME_PACKAGES} && \
      echo "WITH_CUDA=1: also installed ${CUDA_RUNTIME_PACKAGES}" ; \
    fi && \
    rm -rf /var/lib/apt/lists/* && \
    ldconfig && \
    ldconfig -p | grep -E 'libcudart\.so\.(12|13)'

# Upgrade RStudio Server beyond the version pinned in the rocker base image.
# Rocker freezes the RStudio version at whatever was current when an R version
# was last built (e.g. the R 4.3 base ships RStudio from Dec 2023).
# RSTUDIO_VERSION accepts a release channel (stable, preview, daily) or an
# exact version like 2026.06.0+242 (CI passes the resolved current version so
# new RStudio releases invalidate the build cache).
ARG RSTUDIO_VERSION=stable
# hadolint ignore=DL3008,SC3060
RUN . /etc/os-release && \
    case "${RSTUDIO_VERSION}" in \
      stable|preview|daily) \
        DEB_URL="https://rstudio.org/download/latest/${RSTUDIO_VERSION}/server/${UBUNTU_CODENAME}/rstudio-server-latest-amd64.deb" ;; \
      *) \
        # Posit only publishes jammy debs (the noble channel URL redirects to jammy)
        if [ "${UBUNTU_CODENAME}" = "noble" ]; then UBUNTU_CODENAME="jammy"; fi && \
        DEB_URL="https://download2.rstudio.org/server/${UBUNTU_CODENAME}/amd64/rstudio-server-${RSTUDIO_VERSION//+/-}-amd64.deb" ;; \
    esac && \
    curl -fsSL "${DEB_URL}" -o /tmp/rstudio-server.deb && \
    apt-get update -qq && \
    apt-get install -y --no-install-recommends /tmp/rstudio-server.deb && \
    rm -f /tmp/rstudio-server.deb && \
    rm -rf /var/lib/apt/lists/* && \
    rstudio-server version

# Replay the post-install fixups from rocker's install_rstudio.sh. Reinstalling
# the deb above re-runs its postinst, which undoes them.
#
# 1. The postinst generates a secure-cookie-key. Baked into a published image it
#    becomes a shared secret: every puller gets the same key and can forge
#    RStudio auth cookies. Rocker deletes it so it is regenerated on first run.
#    See https://github.com/rocker-org/rocker-versioned2/issues/137
# 2. The postinst writes database.conf 0600 root:root, since it may hold a
#    Postgres password. RStudio Server 2026.06+ treats an unreadable
#    database.conf as fatal (2025.09 ignored it), which breaks every rootless
#    runtime -- Singularity/Apptainer on HPC, `podman run --user`, OpenShift.
#    Write it explicitly with no secrets in it, so widening it leaks nothing.
# 3. Log to stderr, not syslog. There is no syslog socket in a container, so
#    rserver startup failures are discarded and the only symptom is the port
#    never opening. (Rocker's script says "# Log to stderr" and then sets
#    syslog -- the comment records the intent.)
RUN rm -f /var/lib/rstudio-server/secure-cookie-key && \
    printf 'provider=sqlite\ndirectory=/var/lib/rstudio-server\n' > /etc/rstudio/database.conf && \
    chmod 0644 /etc/rstudio/database.conf && \
    printf '[*]\nlog-level=warn\nlogger-type=stderr\n' > /etc/rstudio/logging.conf

# Update quarto to the latest release
COPY install_quarto_latest.sh /scripts/install_quarto_latest.sh

RUN chmod +x /scripts/install_quarto_latest.sh && \
    /scripts/install_quarto_latest.sh

# Install TinyTeX, then move it somewhere every user can actually read.
#
# `quarto install tool tinytex` installs into $HOME/.TinyTeX, and the build runs
# as root -- so it lands in /root/.TinyTeX, and /root is mode 0700. Under Docker
# as root that happens to work. Under Singularity/Apptainer, `podman run --user`,
# or even rocker's own `rstudio` user, those 436 MB of TeX are unreachable: no
# xelatex on PATH, and `format: pdf` fails.
#
# `tlmgr path add` symlinks the binaries somewhere on PATH -- but TinyTeX ships
# with no `sys_bin` recorded in its tlpdb, so `path add` alone exits 0 having
# linked nothing. Set sys_bin first, or this silently does not work.
#
# TinyTeX also points TEXMFVAR/TEXMFCONFIG inside its own tree. Once that tree is
# read-only -- and under Singularity the whole SIF is read-only regardless of
# permissions -- luaotfload cannot build its font cache and compilation dies with
# "luaotfload | load : FATAL ERROR". Redirect the variable trees into $HOME.
#
# The retry loop must fail the build when every attempt fails. The previous form
#     cmd && break || echo ... && sleep 5
# left the RUN's exit status as sleep's, so three failed installs produced a
# green build and an image with no TeX at all.
#
# SC2088: the tildes below are deliberately literal. kpathsea expands them at
# runtime, per user; letting the shell expand them at build time would hardcode
# root's home into every user's TeX configuration.
# hadolint ignore=SC2088
RUN for attempt in 1 2 3; do \
      echo "Attempt ${attempt}: installing TinyTeX..."; \
      if quarto install tool tinytex; then break; fi; \
      if [ "${attempt}" -eq 3 ]; then \
        echo "TinyTeX installation failed after 3 attempts" >&2; \
        exit 1; \
      fi; \
      echo "Attempt ${attempt} failed, retrying in 5 seconds..."; \
      sleep 5; \
    done && \
    mv /root/.TinyTeX /opt/TinyTeX && \
    TLMGR=$(echo /opt/TinyTeX/bin/*/tlmgr) && \
    "${TLMGR}" option sys_bin /usr/local/bin && \
    "${TLMGR}" path add && \
    "${TLMGR}" conf texmf TEXMFHOME '~/texmf' && \
    "${TLMGR}" conf texmf TEXMFVAR '~/.texlive/texmf-var' && \
    "${TLMGR}" conf texmf TEXMFCONFIG '~/.texlive/texmf-config' && \
    chmod -R a+rX /opt/TinyTeX && \
    command -v xelatex && \
    xelatex --version | head -1

# Setup git-lfs
# hadolint ignore=DL3008
RUN curl -s https://packagecloud.io/install/repositories/github/git-lfs/script.deb.sh | bash && \
    apt-get install -y --no-install-recommends git-lfs && \
    rm -rf /var/lib/apt/lists/*

# Headless Chrome, for R packages that render HTML to image/PDF through chromote:
# webshot2, gt::gtsave("*.png"), pagedown::chrome_print(), and friends. Issue #1:
# gt could not save a PNG because the image shipped no Chromium-based browser.
#
# Two things here are container-specific and easy to get wrong:
#  * Ubuntu's apt `chromium`/`chromium-browser` is a transitional *snap* that does
#    not run inside a container, so we install Google Chrome's own .deb (it pulls
#    its runtime deps -- libnss3, fonts, ... -- via apt).
#  * ROOTLESS is the primary runtime, and Chrome's sandbox needs a setuid helper
#    or nested user namespaces -- neither exists under Singularity -- so it must
#    launch with --no-sandbox. chromote only adds that flag when uid == 0, which
#    is never the case here. So CHROMOTE_CHROME points at a wrapper that always
#    passes --no-sandbox plus container-friendly flags, and every chromote-based
#    package inherits it. --disable-dev-shm-usage matters too: Chrome writes large
#    files under /dev/shm, which is tiny in a container, and crashes without it.
#
# If the download or install fails, `google-chrome --version` fails the RUN --
# an absent browser must not slip through green like past silent bugs.
# hadolint ignore=DL3008
RUN curl -fsSL -o /tmp/chrome.deb \
      https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb && \
    apt-get update -qq && \
    apt-get install -y --no-install-recommends /tmp/chrome.deb && \
    rm -f /tmp/chrome.deb && \
    rm -rf /var/lib/apt/lists/* && \
    printf '%s\n' \
      '#!/bin/bash' \
      '# Rootless-container Chrome for chromote; see Dockerfile / issue #1.' \
      'exec /opt/google/chrome/google-chrome --no-sandbox --disable-gpu --disable-dev-shm-usage "$@"' \
      > /usr/local/bin/chrome-headless-shim && \
    chmod a+rx /usr/local/bin/chrome-headless-shim && \
    command -v google-chrome && \
    google-chrome --version
ENV CHROMOTE_CHROME=/usr/local/bin/chrome-headless-shim

# Update R packages, and enable the in-IDE AI assistants.
#
# The two Posit Assistant options have opposite defaults, so the one that reads
# like the switch is not the one that gates the feature:
#
#   posit-assistant-enabled  default 1   integration *may* be enabled
#   allow-posit-assistant    default 0   use of the feature is *allowed*  <-- gate
#
# Neither sends anything anywhere on its own: the assistant fetches its agent
# from cdn.posit.co on first use and requires the user to sign in to Posit AI.
#
# rsession treats an unrecognised option in rsession.conf as fatal, and Posit
# Assistant only exists in RStudio Server >= 2026.04. Probe the binary for the
# option rather than assume, so a build pinned to an older RSTUDIO_VERSION still
# produces a working image instead of one whose sessions refuse to start.
RUN R -e 'update.packages(ask=F)' && \
    echo 'copilot-enabled=1' >> /etc/rstudio/rsession.conf && \
    if grep -aq 'allow-posit-assistant' /usr/lib/rstudio-server/bin/rsession; then \
      printf 'posit-assistant-enabled=1\nallow-posit-assistant=1\n' >> /etc/rstudio/rsession.conf && \
      echo "Posit Assistant: enabled"; \
    else \
      echo "Posit Assistant: unsupported by this RStudio Server build, skipping"; \
    fi && \
    cat /etc/rstudio/rsession.conf

# VS Code R support (the vscode-R extension, run via OnDemand `code serve-web`):
# languageserver gives completion/diagnostics, httpgd the plot viewer. httpgd
# was archived from CRAN, so it comes from its author's r-universe.
#
# httpgd needs AsioHeaders >= 1.28.2, newer than the frozen CRAN snapshot the
# R 4.3 image installs from (2024-04). AsioHeaders is header-only, so taking it
# from current CRAN is safe; everything else keeps the image's own repos.
#
# Likewise unigd (httpgd's renderer, also from r-universe) needs systemfonts
# >= 1.3.0, newer than the frozen snapshots of the R 4.3 and 4.4 images: with
# only the snapshot's systemfonts, unigd reports "dependency 'systemfonts' is
# not available" and httpgd fails with it (broke the 2026-11-30 rebuild). So
# systemfonts comes from current CRAN too; it is a compiled package, but its
# dependencies are a handful of stable ones (cpp11, lifecycle, jsonlite, ...).
#
# install.packages() only *warns* when a package fails to build and R still
# exits 0, so load each one afterwards and fail the RUN if it does not.
RUN R -q -e 'install.packages(c("AsioHeaders", "systemfonts"), repos = "https://cloud.r-project.org")' && \
    R -q -e 'install.packages(c("languageserver", "httpgd"), repos = c("https://nx10.r-universe.dev", getOption("repos")))' && \
    R -q -e 'for (p in c("systemfonts", "languageserver", "httpgd")) { if (!requireNamespace(p, quietly = TRUE)) stop(p, " did not install"); cat(p, format(packageVersion(p)), "\n") }'

# Add image metadata labels.
#
# rstudio-server-version records the RSTUDIO_VERSION build arg. CI always
# passes the resolved version (e.g. 2026.06.0+446), so published images carry
# the real one; the weekly release gate in build_push.yaml reads it back from
# the registry to decide whether a new RStudio release warrants a rebuild. A
# local build that keeps the default is labelled with the channel name
# ("stable") instead -- those are never published, and the gate treats any
# mismatch as "rebuild", so a channel label can only ever cause an extra
# build, not a missed one.
LABEL org.opencontainers.image.title="RStudio Server with Scientific Computing Packages" \
      org.opencontainers.image.description="RStudio Server (AMD64) with comprehensive scientific computing libraries" \
      org.opencontainers.image.source="https://github.com/mjz1/rstudio-img" \
      org.opencontainers.image.vendor="zatzmanm" \
      org.opencontainers.image.documentation="Built for AMD64. Runs via emulation on ARM64 hosts." \
      io.github.mjz1.rstudio-img.rstudio-server-version="${RSTUDIO_VERSION}"
