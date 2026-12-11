# GitHub Action: CBOMkit CBOM generation

Author: **Digdir Platform Team**

## Description

Generates a Cryptography Bill of Materials (CBOM) in CycloneDX format with
[CBOMkit](https://github.com/cbomkit/cbomkit-action), and uploads it as a
GitHub artifact next to the SBOM.

CBOMkit finds cryptographic API calls (JCA and BouncyCastle) in the source
code, and uses the compiled classes and the jars in `~/.m2/repository` to
resolve which algorithms, key sizes and modes are used. The project must be
built with Maven before this action runs.

The CBOM covers crypto used by our own code. It does not list algorithms used
internally by third-party libraries. Use the SBOM to see which crypto
libraries (and versions) an application depends on.

The scan runs the pinned CBOMkit image with the workspace and Maven repository
mounted read-only. It has no access to the job's registry or OIDC credentials.

## Inputs

| Input              | Description                                              | Default |
|--------------------|----------------------------------------------------------|---------|
| `artifact-id`      | Unique ID for the artifact (e.g., the app name)           |         |
| `version`          | The version or tag of the artifact                        | run no. |
| `application-path` | Path to scan, relative to the repository root             | `.`     |
| `languages`        | Comma-separated languages to scan (java, python, csharp)  | `java`  |
| `upload-artifact`  | Upload the CBOM as a GitHub artifact                      | `true`  |

## Outputs

| Output     | Description                       |
|------------|-----------------------------------|
| `filename` | File name of the generated CBOM   |

## Usage

```yaml
steps:
  - name: Build with Maven
    run: mvn -B package -DskipTests

  - name: Run CBOMkit CBOM generation
    uses: felleslosninger/github-workflows/.github/actions/cbomkit-cbom@main
    with:
      artifact-id: my-app
      version: 1.2.3
```

The artifact is named `cbom-<artifact-id>-<version>.json`. Open it in a
CBOMkit viewer, or convert it to CSV with `jq` for a crypto inventory.
