# GitHub Action: Free disk space

Author: **Digdir Platform Team**

## Description

Removes large preinstalled tools from GitHub-hosted Linux runners to free disk
space before building and scanning images. Trivy needs several GB for its Java
DB, and `ubuntu-latest` runners can run out of space without this step.

Removed directories:

- `/usr/share/dotnet` (.NET)
- `/usr/local/lib/android` (Android SDK)
- `/opt/ghc` and `/usr/local/.ghcup` (Haskell)
- `/opt/hostedtoolcache/CodeQL` (CodeQL bundle)

None of these are used by the shared workflows in this repository. The removal
only affects the rest of the job it runs in. The step does nothing on
self-hosted or non-Linux runners. It frees about 20 GB and takes about 2
minutes.

## Usage

Call it as the first step of the job, before checkout:

```yaml
steps:
  - name: Free disk space
    uses: felleslosninger/github-workflows/.github/actions/free-disk-space@main
```
