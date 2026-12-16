#!/usr/bin/env bash
# Load a finished auto_claim workflow (live-demo fallback), plus the prompt and forms it needs.
#
#   scripts/load_backup.sh [mirror|modernized] [--profile <name>] [--name auto_claim] [--version N]
#
#   mirror      auto_claim v2: 1:1 port of the Camunda logic ("logic next")
#   modernized  auto_claim v3: HTTP + retries, LLM triage, AI review form (default)
#
# Always (re)loads the claim_triage prompt and every form in orkes/forms/.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
source "$here/_orkes_auth.sh"

which=modernized name="" version=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    mirror|modernized) which="$1"; shift ;;
    --profile) export ORKES_PROFILE="$2"; shift 2 ;;
    --name) name="$2"; shift 2 ;;
    --version) version="$2"; shift 2 ;;
    -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/, ""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 1 ;;
  esac
done

orkes_auth
H=(-H "X-Authorization: $ORKES_TOKEN")
check() { # check <label> <http_code> <body>
  if [[ "$2" =~ ^2 ]]; then echo "✓ $1"; else echo "✗ $1 (HTTP $2): $3" >&2; exit 1; fi
}
send() { # send <method> <url> <content-type> <body-file>
  local r; r="$(curl -s -w '\n%{http_code}' -X "$1" "$2" "${H[@]}" -H "Content-Type: $3" --data-binary @"$4")"
  code="${r##*$'\n'}"; body="${r%$'\n'*}"
}
tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT

# 1. Prompt template
p="$root/orkes/prompts/claim_triage.json"
pname="$(jq -r .name "$p")"
jq -r .template "$p" > "$tmp"
desc="$(jq -rn --arg d "$(jq -r .description "$p")" '$d|@uri')"
models="$(jq -r '.integrations | join(",") | @uri' "$p")"
send PUT "$ORKES_API/prompts/$pname?description=$desc&models=$models" text/plain "$tmp"
check "prompt template '$pname'" "$code" "$body"

# 2. Human task forms
for f in "$root"/orkes/forms/*.json; do
  send POST "$ORKES_API/human/template?newVersion=false" application/json "$f"
  check "user form '$(jq -r .name "$f")' v$(jq -r .version "$f")" "$code" "$body"
done

# 3. Workflow (PUT = create or update)
w="$root/orkes/auto_claim_$which.json"
jq --arg n "$name" --arg v "$version" \
  '[ . + (if $n != "" then {name:$n} else {} end) + (if $v != "" then {version:($v|tonumber)} else {} end) ]' "$w" > "$tmp"
send PUT "$ORKES_API/metadata/workflow" application/json "$tmp"
check "workflow '$(jq -r '.[0].name' "$tmp")' v$(jq -r '.[0].version' "$tmp") ($which)" "$code" "$body"
