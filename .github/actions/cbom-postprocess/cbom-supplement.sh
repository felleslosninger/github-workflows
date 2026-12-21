#!/usr/bin/env bash
# Supplements a CBOMkit CBOM with cryptography that CBOMkit does not detect (Nimbus JOSE, COSE) and with
# cryptographic libraries from the dependencies.
# Usage: cbom-supplement.sh <module-dir> <cbom-file> [dependency-list]
#   module-dir       e.g. apps/my-app
#   cbom-file        CBOM from CBOMkit to extend (created if it does not exist)
#   dependency-list  optional file from `mvn dependency:list -DoutputFile=...`
set -euo pipefail

MODULE_DIR="${1:?module-dir is missing}"
CBOM_FILE="${2:?cbom-file is missing}"
DEP_LIST="${3:-}"

SRC="$MODULE_DIR/src/main"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Algorithm constants in source code: <file>:<line>:<Type>.<NAME>
# Nimbus JOSE (Java) og walt.id/COSE (Kotlin: MDocSigner.kt)
PATTERN='\b(JWSAlgorithm|JWEAlgorithm|EncryptionMethod|Curve|AlgorithmID|Cose\.Algorithm|Cose\.EllipticCurves|DigestAlgorithm|SignatureAlgorithm|EcCurve)\.[A-Z][A-Za-z0-9_]+'
if [ -d "$SRC" ]; then
  grep -rnoE --include='*.java' --include='*.kt' "$PATTERN" "$SRC" > "$WORK/hits.txt" || true
else
  : > "$WORK/hits.txt"
fi

# Algorithms -> cryptographic-asset, one component per symbol with all occurrences as evidence
jq -R -s '
  split("\n") | map(select(length > 0) | split(":") | {file: .[0], line: (.[1] | tonumber), sym: .[2]})
  | group_by(.sym)
  | map({
      "type": "cryptographic-asset",
      "bom-ref": ("crypto/nimbus-cose/" + .[0].sym),
      "name": (.[0].sym | split(".") | last),
      "cryptoProperties": {"assetType": "algorithm"},
      "properties": [
        {"name": "detected-by", "value": "cbom-supplement.sh (source code pattern, not CBOMkit)"},
        {"name": "symbol", "value": .[0].sym}
      ],
      "evidence": {"occurrences": map({"location": .file, "line": .line})}
    })
' "$WORK/hits.txt" > "$WORK/algorithms.json"

# Cryptographic libraries from the dependency list -> library
if [ -n "$DEP_LIST" ] && [ -f "$DEP_LIST" ]; then
  # lines: "   group:artifact:type:version:scope" or, with a classifier,
  #        "   group:artifact:type:classifier:version:scope"
  { grep -E '^[[:space:]]+[^: ]+:[^: ]+:[^: ]+:([^: ]+:)?[^: ]+:[a-z]+' "$DEP_LIST" || [ "$?" -eq 1 ]; } \
    | sed -E 's/^[[:space:]]+//; s/ -- .*//' \
    | { grep -iE 'nimbus|bouncycastle|bcprov|bcpkix|bcutil|cose|upokecenter|waltid-(crypto|cose|mdoc|sdjwt)|cbor|jose|jwt|sd-jwt|security-crypto|spring-security-(oauth2|crypto)' || [ "$?" -eq 1 ]; } \
    | jq -R -s '
        split("\n") | map(select(length > 0) | split(":") | {g: .[0], a: .[1], v: .[-2]})
        | unique_by(.g + ":" + .a)
        | map({
            "type": "library",
            "bom-ref": ("pkg:maven/" + .g + "/" + .a + "@" + .v),
            "group": .g, "name": .a, "version": .v,
            "purl": ("pkg:maven/" + .g + "/" + .a + "@" + .v),
            "properties": [{"name": "detected-by", "value": "cbom-supplement.sh (dependency:list)"}]
          })
      ' > "$WORK/libs.json"
else
  echo '[]' > "$WORK/libs.json"
fi

# Link algorithms to the library that provides them:
#  - property "library" on each algorithm (visible in tools that show properties)
#  - dependencies: the library dependsOn the algorithms it provides
# Mapping: symbol prefix -> regex against "group:artifact" of the library
jq -n --slurpfile alg "$WORK/algorithms.json" --slurpfile libs "$WORK/libs.json" '
  def rules: [
    {sym: "^(JWSAlgorithm|JWEAlgorithm|EncryptionMethod|Curve)\\.", lib: "^com\\.nimbusds:"},
    {sym: "^(Cose\\.|DigestAlgorithm\\.|SignatureAlgorithm\\.|EcCurve\\.)", lib: "^id\\.walt"},
    {sym: "^AlgorithmID\\.", lib: "cose|upokecenter"}
  ];
  def provides($lib; $a):
    ($a.properties | map(select(.name == "symbol").value)[0]) as $sym
    | any(rules[]; . as $r | ($sym | test($r.sym)) and (($lib.group + ":" + $lib.name) | test($r.lib)));
  ($libs[0]) as $L
  | ($alg[0] | map(. as $a | .properties += ([$L[] | select(provides(.; $a)) | {"name": "library", "value": (.name + "@" + .version)}]))) as $A
  | {algorithms: $A,
     dependencies: [$L[] | . as $l | {ref: ."bom-ref", dependsOn: [$A[] | select(provides($l; .)) | ."bom-ref"]} | select(.dependsOn | length > 0)]}
' > "$WORK/linked.json"
jq '.algorithms' "$WORK/linked.json" > "$WORK/algorithms.json"
jq '.dependencies' "$WORK/linked.json" > "$WORK/deps.json"

# Skeleton if CBOMkit did not create the file
if [ ! -f "$CBOM_FILE" ]; then
  echo "Note: $CBOM_FILE does not exist, creating a new CBOM"
  mkdir -p "$(dirname "$CBOM_FILE")"
  jq -n --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg app "$MODULE_DIR" \
    '{bomFormat:"CycloneDX", specVersion:"1.6", version:1, metadata:{timestamp:$ts, properties:[{name:"subfolder", value:$app}]}, components:[], dependencies:[]}' > "$CBOM_FILE"
fi

# Merge; keep the CBOMkit component when the bom-ref is the same
jq --slurpfile alg "$WORK/algorithms.json" --slurpfile libs "$WORK/libs.json" --slurpfile deps "$WORK/deps.json" '
  .components = (((.components // []) + $alg[0] + $libs[0]) | unique_by(."bom-ref" // (.type + ":" + .name)))
  | .dependencies = (((.dependencies // []) + $deps[0]) | group_by(.ref)
      | map(.[0] + {dependsOn: ([.[].dependsOn[]?] | unique)}))
' "$CBOM_FILE" > "$WORK/merged.json"
mv "$WORK/merged.json" "$CBOM_FILE"

echo "Supplement: $(jq length "$WORK/algorithms.json") algorithms, $(jq length "$WORK/libs.json") libraries -> $CBOM_FILE"
