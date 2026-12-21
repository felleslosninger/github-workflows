# GitHub Action: CBOM postprocess

Author: **Digdir Digital lommebok Team**

## Description

This composite action post-processes the output of
[CBOMkit](https://github.com/cbomkit/cbomkit-action). CBOMkit only detects
cryptography that is selected through the JCA API and the BouncyCastle
lightweight API. Libraries such as Nimbus JOSE and COSE (walt.id) are not
detected, so for each module CBOM the action:

1. Finds algorithm and curve constants in Java and Kotlin source code (for
   example `JWSAlgorithm.ES256` and `Cose.Algorithm.ES256`) and adds them as
   `cryptographic-asset` components, with file and line as evidence
2. Adds cryptographic libraries with version (Nimbus, BouncyCastle, COSE/CBOR,
   walt.id, Spring Security crypto) from the resolved dependencies as `library`
   components
3. Links the algorithms to the library that provides them, both with a
   `library` property on the algorithm and with `dependencies` entries
   (`library` depends on `algorithm`)

The module CBOMs are then merged into one CBOM. Components with the same
`bom-ref` are deduplicated, and each component gets a `module` property.

## Inputs

| Input | Description | Required | Default |
| :---- | :---------- | :------- | :------ |
| `modules-file` | File with one module path per line, relative to the repository root (e.g. `apps/my-app`, or `.` for a project with the `pom.xml` in the repository root). | `true` | |
| `merged-file` | File name of the merged CBOM, written to `cbom-dir`. | `true` | |
| `cbom-dir` | Directory with the CBOMkit output (`cbom_<module>.json`, where `/` in the module path is replaced with `.`, and `cbom.json` for a project in the repository root). | false | `"cbom"` |
| `deps-dir` | Directory with `mvn dependency:list` output per module (`<module path>.txt` where `/` in the module path is replaced with `.`, e.g. `apps.my-app.txt`, and `root.txt` for a project in the repository root). | false | `"deps"` |

## Outputs

None.

## Example usage

```yaml
steps:
  - name: Generate CBOM
    uses: cbomkit/cbomkit-action@17adf71b991c3a3c7634f1050749430c2c665608 # pin@v2.4.0
    env:
      CBOMKIT_LANGUAGES: java
      CBOMKIT_OUTPUT_DIR: cbom

  - name: Supplement and merge CBOM
    uses: felleslosninger/github-workflows/.github/actions/cbom-postprocess@main
    with:
      modules-file: cbom-modules.txt
      merged-file: cbom-repo.json
```

## How it works

CBOMkit runs as a Docker container as root, so the action first changes the
owner of `cbom-dir` to the runner user. It then runs
[cbom-supplement.sh](./cbom-supplement.sh) for each module in `modules-file`,
and finally [cbom-merge.sh](./cbom-merge.sh) to merge all `cbom_*.json` files.

CBOMkit does not write a module CBOM for a project in the repository root, only
the consolidated `cbom.json`. For a module path of `.` the action therefore
supplements `cbom.json`, and the merge uses `cbom.json` when there are no
`cbom_*.json` files.

The source code detection is pattern based, so it only finds algorithms that
are written as constants in the code. Algorithms that come from configuration
are not detected. Algorithms are linked to libraries by symbol name, for example
`JWSAlgorithm.*` to `com.nimbusds` and `Cose.*` to `id.walt*`. When several
libraries match, the algorithm is linked to all of them.
