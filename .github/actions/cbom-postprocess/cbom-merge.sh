#!/usr/bin/env bash
# Merges the module CBOMs (cbom_*.json) into one CBOM.
# Usage: cbom-merge.sh <cbom-dir> <output-file>
set -euo pipefail

DIR="${1:?cbom-dir is missing}"
OUT="${2:?output-file is missing}"

shopt -s nullglob
FILES=("$DIR"/cbom_*.json)
if [ ${#FILES[@]} -eq 0 ]; then
  # A project in the repository root has no module CBOM, only the consolidated cbom.json
  [ -f "$DIR/cbom.json" ] || { echo "No cbom_*.json or cbom.json files in $DIR" >&2; exit 1; }
  FILES=("$DIR/cbom.json")
fi

# Add the module (subfolder) as a property on each component, to see where a finding came from
for f in "${FILES[@]}"; do
  jq --arg mod "$(jq -r '[.metadata.properties[]? | select(.name=="subfolder") | .value][0] // "."' "$f")" '
    (.components // []) | map(.properties = ((.properties // []) + [{"name":"module","value":$mod}]))
  ' "$f"
done | jq -s 'add' > "$OUT.components.tmp"

# Use metadata from the consolidated CBOMkit cbom.json if present, otherwise from the first module file
BASE="$DIR/cbom.json"; [ -f "$BASE" ] || BASE="${FILES[0]}"

# Same bom-ref from several modules: merge the module properties instead of losing the information
jq -s --slurpfile comps "$OUT.components.tmp" '
  [ .[].dependencies[]? ] as $deps
  | .[0]
  | .components = (
    $comps[0] | group_by(."bom-ref" // (.type + ":" + .name))
    | map(
        . as $group
        | .[0] + {properties: ([.[].properties[]?] | unique)}
        | if any($group[]; .evidence.occurrences? != null)
          then .evidence.occurrences = ([$group[].evidence.occurrences[]?] | unique)
          else .
          end
      )
  )
  | .dependencies = (
      $deps | group_by(.ref)
      | map(
          . as $group
          | .[0]
          | if any($group[]; .dependsOn != null)
            then .dependsOn = ([$group[].dependsOn[]?] | unique)
            else .
            end
          | if any($group[]; .provides != null)
            then .provides = ([$group[].provides[]?] | unique)
            else .
            end
        )
    )
  | .metadata.properties = ([.metadata.properties[]? | select(.name != "subfolder")])
  | .serialNumber = ("urn:uuid:" + ($uuid))
' --arg uuid "$(uuidgen | tr 'A-Z' 'a-z')" "$BASE" "${FILES[@]}" > "$OUT.tmp"
mv "$OUT.tmp" "$OUT"
rm -f "$OUT.components.tmp"
echo "Merged CBOM: $(jq '.components | length' "$OUT") components from ${#FILES[@]} modules -> $OUT"
