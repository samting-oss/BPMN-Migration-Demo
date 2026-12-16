#!/usr/bin/env bash
# Import a BPMN process into Orkes Conductor as a workflow definition.
#
# Usage:
#   scripts/import_bpmn.sh camunda/auto_claim.bpmn [--name auto_claim] [--no-overwrite] [--profile <name>]
#   scripts/import_bpmn.sh --from-camunda auto_claim [--camunda-url http://localhost:8081/engine-rest] [--name ...]
#
# --from-camunda pulls the deployed BPMN XML straight out of Camunda's REST API, so one
# command moves a live process definition from Camunda to Orkes.
# The workflow name is the file name without .bpmn (override with --name).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/_orkes_auth.sh"

file="" name="" overwrite=true from_camunda="" camunda_url="${CAMUNDA_URL:-http://localhost:8081/engine-rest}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --name) name="$2"; shift 2 ;;
    --no-overwrite) overwrite=false; shift ;;
    --profile) export ORKES_PROFILE="$2"; shift 2 ;;
    --from-camunda) from_camunda="$2"; shift 2 ;;
    --camunda-url) camunda_url="$2"; shift 2 ;;
    -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/, ""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
    *) file="$1"; shift ;;
  esac
done

if [[ -n "$from_camunda" ]]; then
  echo "→ Exporting '$from_camunda' (latest version) from Camunda at $camunda_url"
  xml="$(curl -sf "$camunda_url/process-definition/key/$from_camunda/xml" | jq -r .bpmn20Xml)"
  [[ -n "$xml" && "$xml" != null ]] || { echo "error: process '$from_camunda' not found in Camunda" >&2; exit 1; }
  name="${name:-$from_camunda}"
else
  [[ -f "$file" ]] || { echo "usage: $0 <file.bpmn> | --from-camunda <processKey>" >&2; exit 1; }
  xml="$(cat "$file")"
  name="${name:-$(basename "$file" .bpmn)}"
fi

orkes_auth
echo "→ Importing as workflow '$name' into $ORKES_API (overwrite=$overwrite)"

resp="$(jq -n --arg x "$xml" --arg f "$name.bpmn" '{fileContent:$x, fileName:$f}' \
  | curl -s -w '\n%{http_code}' -X POST "$ORKES_API/metadata/workflow-importer/import-bpm?overwrite=$overwrite" \
      -H "X-Authorization: $ORKES_TOKEN" -H 'Content-Type: application/json' -d @-)"
code="${resp##*$'\n'}"; body="${resp%$'\n'*}"

if [[ "$code" != 200 ]]; then
  echo "✗ Import failed (HTTP $code):" >&2
  echo "$body" | jq . 2>/dev/null >&2 || echo "$body" >&2
  exit 1
fi

if [[ "$(echo "$body" | jq 'if type=="array" then length else 0 end')" == 0 ]]; then
  echo "✗ Nothing imported: workflow '$name' already exists and --no-overwrite was set" >&2
  exit 2
fi

echo "✓ Imported:"
echo "$body" | jq -r '.[] | "  \(.name) v\(.version): \(.tasks | length) top-level tasks"'
echo "$body" | jq -r '.[0].tasks[] | "    - \(.taskReferenceName) [\(.type)]"'
[[ -n "${SAVE_JSON:-}" ]] && echo "$body" > "$SAVE_JSON" && echo "  (raw response saved to $SAVE_JSON)"
exit 0
