Docker image to be used in micro vms

The image is built and pushed automatically by the workflow in `.github/workflows/docker-image.yml` on every push to `main`.

## Local dev via Makefile

A `Makefile` wraps build/push and every pinned-version upgrade. Run `make help` to see all targets and the current pinned versions at a glance.

```bash
make build              # build natively for your local arch
make buildx             # multi-arch build (no push)
make push               # multi-arch build + push (needs buildx + make login)
make login              # docker login ghcr.io (uses GH_TOKEN or CR_PAT)

make upgrade            # dry-run: show what WOULD update across all six components
make upgrade APPLY=1    # write all updates
make upgrade BUILD=1    # write all updates, then build locally

make upgrade-node    VERSION=26.14.0   # pin a specific version (default: latest)
make upgrade-hadolint                  # same pattern for go/tmux/hadolint
make upgrade-npm / upgrade-python      # bump package.json / requirements.txt pins
```

`make upgrade` covers the Dockerfile toolchains (Node, Go, tmux, hadolint), the global npm pins (`package.json`), and the Python tools (`requirements.txt`). Dry-run is the default; `APPLY=1` writes, `BUILD=1` writes and builds. Version upgrades default to the latest stable release but any component can be pinned explicitly with `VERSION=`.

Quick img copy

```bash
ghcr.io/photodialectic/dev-wksp:latest
```

To pull it:

```bash
docker pull ghcr.io/photodialectic/dev-wksp:latest
```
