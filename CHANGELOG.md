# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed
- **R 4.6 builds again.** On 2026-10-29 rocker moved `rocker/rstudio:4.6` (now R 4.6.2) from Ubuntu 24.04 "noble" to 26.04 "resolute". The R 4.6 publish job then failed at the CUDA runtime step (`cuda-cudart-12-9 has no installation candidate`) and the rolling `4.6`/`latest` tags stopped updating; the RStudio deb step would have failed next (Posit's codename mapping only covers jammy/noble). The 4.6 image now builds `FROM rocker/rstudio:4.6.1`, which rocker froze on noble, so it ships R 4.6.1 until the Dockerfile is ported to resolute. Published tag names are unchanged. The Dockerfile now also fails immediately, with a clear message, on any base distro other than jammy/noble.

### Added
- **VS Code R support: `languageserver` and `httpgd` are now in every image.** The vscode-R extension (used via the OnDemand `code serve-web` app) needs `languageserver` for completion and diagnostics and `httpgd` for its plot viewer; neither was installed, and none of the per-user libraries had them either. `httpgd` was archived from CRAN, so it is installed from its author's r-universe (nx10.r-universe.dev).  On R 4.3, whose CRAN snapshot is frozen at 2024-04, its header-only dependency `AsioHeaders` comes from current CRAN. The build fails if either package does not load, since `install.packages()` only warns on failure, and the smoke suite checks both load as a non-root user.

### Fixed
- **R 4.3 and 4.4 images build again.** The 2026-11-30 monthly rebuild failed for both: the current `unigd` (httpgd's renderer, from r-universe) requires `systemfonts >= 1.3.0`, newer than those images' frozen CRAN snapshots, so `httpgd` could not install and the post-install load check failed the build. Nothing broken was pushed, but the `4.3`/`4.4` tags stopped advancing. `systemfonts` now comes from current CRAN alongside `AsioHeaders`.

### Changed
- **CI no longer builds the same code twice per change.** PR validation ran on pull requests *and* again on the merge to `main`, rebuilding all four images for a tree that had just passed. It now runs on pull requests only and skips docs-only (`**.md`) changes. Direct pushes to `main` remain covered by the publish workflow's pre-push smoke suite.
- **The GitHub Actions build cache is scoped per R version** (`scope=r4.3` … `r4.6`, shared by both workflows). The four builds previously shared one scope and, at ~11 GB against GitHub's 10 GB limit, evicted each other's layers.

### Fixed
- **PR validation broke on the hadolint 2.15.1 bump (PR #31).** hadolint now runs ShellCheck's SC3060 (*"In POSIX sh, string replacement is undefined"*) against the RStudio deb `RUN`, which uses `${RSTUDIO_VERSION//+/-}` to turn `2026.09.0+174` into the `-` form Posit's download URLs use. The warning does not apply here: line 6 sets `SHELL ["/bin/bash", "-o", "pipefail", "-c"]`, so every `RUN` is bash, not POSIX sh — hadolint simply does not take the `SHELL` instruction into account when choosing a ShellCheck dialect. Added `SC3060` to that `RUN`'s existing ignore rather than rewriting a working expansion into `sed` to appease a lint rule about a shell the image never uses.

## [1.4.0] - 2026-08-04

### Added
- **Publishing is now gated on runtime smoke tests.** The publish workflow previously pushed to the rolling tags with no runtime check at all — including the scheduled rebuilds, the runs most likely to contain a surprise new RStudio Server. Each matrix job now runs the full smoke suite (image invariants, rserver launch, headless Chrome, Quarto→PDF) between build and push; a broken image fails the workflow instead of reaching `4.3`–`4.6`/`latest`. The checks live in `ci/*.sh`, shared verbatim with PR validation, so an image cannot pass review under one set of checks and ship under another.
- **The smoke suite now starts rserver with the downstream OnDemand app's exact flag set** (`ci/smoke_launch.sh`: `--database-config-file`, `--auth-pam-helper-path`, `--rsession-path`, etc., mirroring `script.sh.erb` in mjz1/rstudio-ood) and asserts the sign-in page is served. rserver refuses to start on an unknown option, so an RStudio release that removes or renames a flag the app passes turns into a red CI run with the error in the log — instead of an OnDemand session whose only symptom is a port that never opens. Replaces the weaker `rserver --verify-installation` check.
- **Scheduled runs that detect a new RStudio release now surface Posit's release notes** (from docs.posit.co/ide/news) in the run summary and open a GitHub issue, one per version. A new release arriving via cron lands with no human watching; the issue is the notification that says *why* the tags moved and what to review (new/deprecated rserver options, auth changes — e.g. 2026.07.0 deprecated `--test-config` and added path validation for `database-config-file`, an option the OnDemand launch passes explicitly).
- **Weekly RStudio release gate.** A Monday cron resolves Posit's current stable RStudio Server version and rebuilds only when some published rolling tag does not already carry it, so a new RStudio release reaches the tags within a week instead of waiting for the monthly rebuild. The gate reads the version label of **every rolling tag on both registries** and skips only when all match — its unit equals the push unit (per-R-version, per-registry), so a partial publish (one matrix job failed its smoke test, one registry push exhausted retries) keeps triggering rebuilds until every tag is current, rather than being satisfied by whichever job happened to push `latest`. The monthly unconditional rebuild remains: R patch releases, Quarto, and apt-layer updates drift independently of RStudio, and the gate cannot see them. The gate fails open — a missing image, missing label, or registry error reads as not-current and triggers a build, so the worst failure mode is an unnecessary rebuild, never a missed release.
- Images now record the RStudio Server version they were built with in the `io.github.mjz1.rstudio-img.rstudio-server-version` label, readable from the registry without pulling the image (this is what the weekly gate compares against).

### Changed
- The RStudio version is now resolved once per workflow run instead of once per matrix job, so all four images in a run are guaranteed to be built with the same version even if Posit releases mid-run.
- **The README's CI/CD section now describes the gate that actually shipped.** It still said the weekly check compares only the published `latest` image's label — the behaviour from *before* review, and precisely the bug review caught: `latest` is pushed by the 4.6 job alone, so a partial publish would satisfy that gate indefinitely while the other tags stayed stale. It now documents the full sweep (every rolling tag, both registries), the fail-open behaviour, the smoke gating between build and push, and the release-notes issue. The rootless smoke suite that PR validation has run since 1.2.0 was never documented there at all.

## [1.3.1] - 2026-07-10

### Fixed
- **HTML→image/PDF rendering was broken: `gt::gtsave("*.png")`, `webshot2`, and `pagedown::chrome_print()` failed with _"`google-chrome` and `chromium-browser` were not found"_ (issue #1).** They all drive Chrome through `chromote`, and the image shipped no Chromium-based browser. Now installs Google Chrome's own `.deb` — Ubuntu's apt `chromium` is a *snap*, which does not run inside a container. Because the primary runtime is rootless (Singularity), where Chrome's sandbox cannot initialise (no setuid helper, no nested user namespaces), `CHROMOTE_CHROME` points at a wrapper that always launches Chrome with `--no-sandbox --disable-gpu --disable-dev-shm-usage`, and every `chromote`-based package inherits it. The build fails if `google-chrome --version` does not run, and the CI smoke test renders a PNG headless as uid 1000.

## [1.3.0] - 2026-07-10

### Added
- **System `libcudart` (both CUDA majors), so R torch GPU works out of the box.** `--nv` binds only the host driver (`libcuda.so`), not the CUDA runtime. R torch's `liblantern.so` links the plain soname `libcudart.so.12` and loads it from the system via `ldconfig`; PyTorch's bundled copy is hash-mangled (`libcudart-<hash>.so.12`) and invisible to it, so without a system `libcudart` `cuda_is_available()` is FALSE on a GPU node despite `nvidia-smi` working. Ships `cuda-cudart-12-9` + `cuda-cudart-13-0` (~5 MB total); a cu12x or future cu13x torch build is covered, and a newer cudart of a major is backward-compatible with all its builds. torch bundles its own cuBLAS/cuDNN, so those are not installed. This is how rocker's retired CUDA images worked (system runtime via `ldconfig`; see rocker-org/ml). CI smoke test asserts both sonames are present.
- `WITH_CUDA` build arg (default `0`) that, when `1`, installs the *fuller* system CUDA runtime (`CUDA_RUNTIME_PACKAGES`: cuBLAS/cuFFT/… from NVIDIA's apt repo) on top of the always-present `libcudart`. **Published images do not enable it** — the CI matrix is unchanged and images stay lean. It exists only for packages that dlopen system CUDA beyond cudart (Python TensorFlow, `nvcc` code); the common GPU path (`torch`) bundles its own toolkit and needs only the host driver via `--nv`. Full GPU stack (TensorFlow, GPU-BLAS, RAPIDS): #14.

## [1.2.1] - 2026-07-10

### Fixed
- **`latest` and the bare release tag pointed at the wrong R version.** Every tag rule in `build_push.yaml` runs once per matrix entry, so any rule not keyed on `matrix.r_version` is pushed by all four jobs and the last to finish wins — a race whose winner can differ per registry. Two rules did this: `type=ref,event=tag` (which emits the bare `vX.Y.Z`), and `metadata-action`'s **default** `flavor: latest=auto`, which appends `latest` whenever a semver tag is built, regardless of the explicit `type=raw,value=latest` rule being correctly disabled. In v1.2.0 this left `latest` pointing at R 4.4 on GHCR and R 4.3 on Docker Hub. `flavor: latest=false` is now set and the bare release tag is keyed on `LATEST_R_VERSION`, so exactly one job emits each. The per-version tags (`vX.Y.Z-r4.6`, and the rolling `4.3`–`4.6`) were always correct and identical across registries.

## [1.2.0] - 2026-07-10

### Added
- Posit Assistant is enabled in `/etc/rstudio/rsession.conf`. Note the two options have opposite defaults: `posit-assistant-enabled` defaults to `1` ("integration may be enabled") while `allow-posit-assistant` defaults to `0` ("use of the feature is allowed") — the latter is what actually gates it, so both are set. Requires RStudio Server >= 2026.04; the build probes `rsession` for the option and skips it on older builds, because an unrecognised option in `rsession.conf` is fatal and would leave sessions unable to start.
- Nothing leaves the machine without user action: on first use RStudio fetches the assistant agent (~3.7 MB) from `cdn.posit.co` into `~/.posit/assistant`, and the user must sign in to Posit AI. Compute nodes therefore need outbound HTTPS to `cdn.posit.co`.

### Changed
- CI runs a **rootless runtime smoke test** on every PR. Building an image proves it compiles, not that it runs — and all three runtime regressions listed under *Fixed* shipped behind a green build. The job exercises the image as uid 1000, the way Singularity, `podman run --user` and OpenShift use it, and asserts: no baked `secure-cookie-key`, a readable `database.conf`, `logger-type=stderr`, `xelatex` on `PATH`, both AI assistants enabled, `rserver --verify-installation` exiting 0, and Quarto rendering an actual PDF.
- The rolling `4.x` tag rule is now guarded against `refs/heads/dev`, as `latest` already was. A `workflow_dispatch` run from `dev` would otherwise have moved the rolling tags — the ones downstream consumers actually pull — onto a dev build.
- `docker/build-push-action` bumped v5 → v6.
- Both workflows declare a `concurrency` group. PR validation cancels superseded runs; publishing never cancels in progress, since a half-finished run has pushed some tags to some registries and not others.
- `hadolint` is invoked identically in both workflows (the workflow-level `ignore: DL3008` was redundant with the Dockerfile's inline suppressions, and meant PR validation could pass where publish would fail).
- `Makefile` uses `docker compose` (v2) instead of the retired `docker-compose`.
- `.env.example` listed R 4.3–4.5 and defaulted to 4.5; 4.6 has been the default since v1.1.0.
- `CLAUDE.md` added, recording the failure modes specific to this repo: the images are consumed rootless via Singularity on an HPC cluster, and errors in this build have nowhere to surface.

### Removed
- **`nvidia-cuda-dev`**, which pulled in 39 CUDA/nvidia packages totalling **4.51 GB** of the image's 9.57 GB apt footprint (`nvidia-cuda-dev` alone is 2.4 GB). It became unconditional in 1.0.0 when the ARM64 architecture conditionals were removed. Nothing used it: an `objdump -p` sweep of 665 installed R packages across two libraries found no `.so` linking `libcudart`, `libcublas`, `libcusolver`, `libcusparse`, `libcurand`, `libcufft` or `libnvrtc`, and no `torch`/`keras`/`tensorflow`. GPU support will return as a deliberate feature — see #14.

### Fixed
- **PDF rendering was broken in every published image.** `quarto install tool tinytex` installs into `$HOME/.TinyTeX`, and the build runs as root, so 436 MB of TeX landed in `/root/.TinyTeX` — mode `0700`. It worked under Docker-as-root and was unreachable for every other user: no `xelatex` on `PATH`, and `format: pdf` failed. TinyTeX now lives in `/opt/TinyTeX`, readable by all.
  - `tlmgr path add` alone was not enough: TinyTeX records no `sys_bin` in its tlpdb, so it exits 0 having linked nothing. `sys_bin` is now set first.
  - `TEXMFVAR`/`TEXMFCONFIG` pointed inside the (now read-only) TinyTeX tree, so `luaotfload` could not build its font cache and compilation died with `luaotfload | load : FATAL ERROR`. Under Singularity the SIF is read-only regardless of permissions, so these are redirected into `$HOME`.
- The TinyTeX retry loop could not fail the build. `cmd && break || echo … && sleep 5` leaves the `RUN`'s exit status as `sleep`'s, so three failed installs produced a green build and an image with no TeX at all.
- `install_quarto_latest.sh`: the "failed to determine download URL" error was unreachable. `set -e` aborts on the failed command substitution above it, so the script died before the check could run.
- `install_quarto_latest.sh`: the download URL was matched with a greedy `https.*${ARCH}\.deb`. It works only because `_download.json` is currently pretty-printed; on a minified copy it captures a run-on string ending in `changelog.md","checks…`. Now anchored with `[^"]*`.
- `install_quarto_latest.sh`: `dpkg -i` replaced with `apt-get install ./quarto.deb` so dependencies are resolved rather than left half-configured.

## [1.1.1] - 2026-07-09

> **Docker Hub tags for this release no longer exist**, having been removed
> alongside the withdrawn v1.1.0 tags. The images are intact on GHCR
> (`ghcr.io/mjz1/rstudio-img:v1.1.1`, `:v1.1.1-r4.x`). They are deliberately not
> re-pushed to Docker Hub: a rebuild would produce different digests from the
> GHCR copies, leaving the two registries disagreeing about what `v1.1.1` is.
> Use v1.2.0 or later, or pull v1.1.1 from GHCR.

### Security
- The RStudio Server deb's postinst generates `/var/lib/rstudio-server/secure-cookie-key`, and reinstalling the deb over the rocker base (added in 1.1.0) meant that key was baked into every published image. Since it signs RStudio auth cookies, every puller of a given tag shared the same key and could forge session cookies against any server running that image. Rocker deletes this file for exactly this reason ([rocker-versioned2#137](https://github.com/rocker-org/rocker-versioned2/issues/137)); we now do too, so it is regenerated on first run. **Affects all images published since v1.1.0.**

### Fixed
- `rserver` failed to start under any rootless runtime (Singularity/Apptainer, `podman run --user`, OpenShift). The deb ships `/etc/rstudio/database.conf` as `0600 root:root` because it may hold a Postgres password; RStudio Server 2026.06+ treats an unreadable `database.conf` as fatal, where 2025.09 ignored it. The file is now written explicitly with no secrets in it and mode `0644`.
- `logger-type` changed from `syslog` to `stderr`. There is no syslog socket in a container, so `rserver` startup failures were discarded entirely — the only symptom was the server never opening its port. (Rocker's `install_rstudio.sh` comments `# Log to stderr` immediately above setting `syslog`.)

## [1.1.0] - 2026-07-09 — WITHDRAWN

> **Withdrawn. Do not use.** Every image published under v1.1.0 carries a baked
> `secure-cookie-key` (see the v1.1.1 Security note above). The version number is
> burned and will not be reused; use v1.1.1 or later.
>
> **GHCR** (`ghcr.io/mjz1/rstudio-img`): the `v1.1.0` and `v1.1.0-r4.x` package
> versions are deleted. Deleting the version rather than only the tag removes the
> manifest itself — those digests now 404, and the images are gone.
>
> **Docker Hub** (`zatzmanm/rstudio`): the same five tags are removed, but
> deleting a tag there does not unpublish the manifest. Images built from this
> release remain addressable by digest.
>
> If you pinned by digest, re-pin. If you pulled an affected image, re-pull and
> discard the old one; running `rserver` from it without a writable bind over
> `/var/lib/rstudio-server` will use the shared key.

### Added
- R 4.6 build, now the default and the `latest` tag (matrix: 4.3, 4.4, 4.5, 4.6).
- RStudio Server is upgraded to the latest stable Posit release at build time. The rocker base images pin the RStudio version that was current when each R version was last built (e.g. the R 4.3 base shipped RStudio 2023.12.1 from Dec 2023). New `RSTUDIO_VERSION` build arg accepts a channel (`stable`, `preview`, `daily`) or an exact version (e.g. `2026.06.0+242`).
- CI resolves the current stable RStudio Server version and passes it as a build arg, so new Posit releases bust the Docker layer cache and builds are reproducible.
- Monthly scheduled build (1st of each month) so rolling tags pick up new RStudio Server, Quarto, and R patch releases without a manual release.
- Dependabot configuration for GitHub Actions version updates.
- Makefile: `build-4.6` target.

### Changed
- Default R version bumped from 4.5 to 4.6 (Dockerfile, Makefile, docker-compose).

### Fixed
- `org.opencontainers.image.source` label pointed at the wrong GitHub owner (`zatzmanm` → `mjz1`).

## [1.0.1] - 2026-01-09

### Fixed
- Resolve R 4.3 build failure by removing `librdf0-dev`, which pulled in `libraptor2-dev` and conflicted with `libcurl4-openssl-dev`.

### Changed
- CI: PR validation workflow now builds all R matrix versions (4.3, 4.4, 4.5) to catch version-specific build issues early.
- CI: Build workflow now publishes dev images on push to `dev` branch, tagged with `-dev` suffix (e.g., `4.5-dev`, `dev`).

### Added
- Makefile: `build-all` target to build images for R 4.3, 4.4, and 4.5 in one command.
- Makefile: `pr-validate` target to run linters and `build-all` locally, mirroring CI PR validation.
- Documentation updates in README and AGENTS to reflect local validation steps and removal of automated runtime tests.

## [1.0.0] - 2026-01-09

### Added
- Matrix builds for R versions 4.3, 4.4, and 4.5
- Semantic versioning with release tags (e.g., `v1.0.0-r4.5`)
- Docker Compose setup for local development
- Linting workflow with hadolint and shellcheck
- PR validation workflow with build verification
- GitHub Container Registry (GHCR) publishing alongside Docker Hub
- `.dockerignore` and `.gitignore` files
- `.env.example` for easy configuration
- Healthcheck for Docker Compose service
- Image metadata labels
- CHANGELOG.md
- Makefile with convenient commands for development
- AGENTS.md with guidelines for AI coding assistants
- Comprehensive README documentation

### Changed
- **BREAKING:** Removed multi-architecture builds - images are now AMD64 only for consistency
- Simplified Dockerfile by removing all architecture conditionals (TARGETARCH logic)
- All packages (CUDA, TinyTeX) now installed unconditionally on AMD64
- ARM64 users can still run images via Docker emulation (automatic on Apple Silicon)
- CI/CD builds ~2-3x faster with single architecture (~15-20 min → ~5-7 min)
- Docker Compose now explicitly specifies `platform: linux/amd64`
- Makefile build commands include `--platform linux/amd64` flag
- Parameterized Dockerfile with `ARG R_VERSION`
- Optimized Dockerfile layers (reduced from ~95 to ~10)
- Updated GitHub Actions to use version tags instead of SHA pins
- Improved shell scripts with proper error handling
- Consolidated RUN commands for better caching
- Removed runtime test suite to reduce CI complexity and disk usage
- Images now published to both Docker Hub and GitHub Container Registry

### Fixed
- Missing `ARCH` variable in `install_quarto_latest.sh` with proper error handling
- CI disk space issues by removing runtime container testing
- Duplicate `apt-get update` commands merged
- Applied Dockerfile best practices (--no-install-recommends, pipefail)
- Hadolint DL3008 warnings properly suppressed where appropriate

## Previous Releases

### Added
- R 4.5.1 support
- Copilot integration
- Quarto with tinytex

### Changed
- Updated to R 4.5.1 from 4.4.1
- Removed pandoc-citeproc (deprecated)

## Earlier Versions

See git history for earlier changes.
