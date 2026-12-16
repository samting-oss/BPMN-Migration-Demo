#!/usr/bin/env bash
# Run the same claims through Camunda and Orkes and compare the results:
# the path taken (which tasks ran) and the business outputs.
# This is the "can we switch over?" check.
#
#   scripts/parity_check.sh [--workflow auto_claim] [--version 2] [--profile <name>] [--claims camunda/seed/claims.json]
#
# Adjuster decisions come from each claim's "adjusterApproves" field.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
source "$here/_orkes_auth.sh"

wf=auto_claim version="" claims="$root/camunda/seed/claims.json"
CAMUNDA="${CAMUNDA_URL:-http://localhost:8081/engine-rest}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --workflow) wf="$2"; shift 2 ;;
    --version) version="$2"; shift 2 ;;
    --profile) export ORKES_PROFILE="$2"; shift 2 ;;
    --claims) claims="$2"; shift 2 ;;
    -h|--help) awk 'NR>1 && /^#/ {sub(/^# ?/, ""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 1 ;;
  esac
done
orkes_auth
OH=(-H "X-Authorization: $ORKES_TOKEN" -H 'Content-Type: application/json')
CH=(-H 'Content-Type: application/json')
FIELDS='["fraudScore","damageEstimate","claimStatus","payoutAmount","payoutReference"]'

run_camunda() { # <claim-json> -> {"path":[...],"out":{...}}
  local c="$1" vars pid task
  vars="$(jq '{variables: {
      claimId:{value:.claimId}, policyNumber:{value:.policyNumber},
      claimAmount:{value:.claimAmount, type:"Long"},
      incidentDescription:{value:.incidentDescription}, incidentDate:{value:.incidentDate}},
    businessKey: .claimId}' <<<"$c")"
  pid="$(curl -sf "${CH[@]}" -X POST "$CAMUNDA/process-definition/key/auto_claim/start" -d "$vars" | jq -r .id)"
  task="$(curl -sf "$CAMUNDA/task?processInstanceId=$pid" | jq -r '.[0].id // empty')"
  if [[ -n "$task" ]]; then
    curl -sf "${CH[@]}" -X POST "$CAMUNDA/task/$task/complete" \
      -d "$(jq '{variables:{approved:{value:.adjusterApproves,type:"Boolean"},adjusterComment:{value:"parity check"}}}' <<<"$c")" >/dev/null
  fi
  jq -n --argjson acts "$(curl -sf "$CAMUNDA/history/activity-instance?processInstanceId=$pid")" \
        --argjson vars "$(curl -sf "$CAMUNDA/history/variable-instance?processInstanceId=$pid")" --argjson f "$FIELDS" '{
    path: [$acts[] | select(.activityType | test("scriptTask|userTask|serviceTask|EndEvent")) | .activityId] | sort,
    out: ([$vars[] | select(.name as $n | $f | index($n)) | {(.name): .value}] | add // {})
  }'
}

orkes_poll() { # <wid>: wait until done or a HUMAN task is waiting
  local s
  for _ in $(seq 1 40); do
    s="$(curl -s "${OH[@]}" "$ORKES_API/workflow/$1?includeTasks=true")"
    if [[ "$(jq -r .status <<<"$s")" != RUNNING ]] || \
       jq -e '[.tasks[] | select(.taskType=="HUMAN" and .status=="IN_PROGRESS")] | length > 0' <<<"$s" >/dev/null; then
      echo "$s"; return
    fi
    sleep 1
  done
  echo "$s"
}

run_orkes() { # <claim-json> -> {"path":[...],"out":{...},"status":...}
  local c="$1" wid s url="$ORKES_API/workflow/$wf"
  [[ -n "$version" ]] && url="$url?version=$version"
  wid="$(curl -s "${OH[@]}" -X POST "$url" -d "$(jq '{claimId,policyNumber,claimAmount,incidentDescription,incidentDate}' <<<"$c")")"
  s="$(orkes_poll "$wid")"
  local human; human="$(jq -r '[.tasks[] | select(.taskType=="HUMAN" and .status=="IN_PROGRESS")][0].referenceTaskName // empty | @uri' <<<"$s")"
  if [[ -n "$human" ]]; then
    curl -s "${OH[@]}" -X POST "$ORKES_API/tasks/$wid/$human/COMPLETED" \
      -d "$(jq '{approved: .adjusterApproves, adjusterComment: "parity check"}' <<<"$c")" >/dev/null
    s="$(orkes_poll "$wid")"
  fi
  jq --arg wid "$wid" --argjson f "$FIELDS" '{
    wid: $wid, status: .status,
    path: [.tasks[] | select(.taskType | test("SWITCH|FORK|JOIN|DECISION") | not) | .referenceTaskName | sub("_ref$"; "")] | sort,
    out: (.output | with_entries(select(.key as $k | $f | index($k))))
  }' <<<"$s"
}

echo "Parity check: Camunda auto_claim  vs  Orkes $wf${version:+ v$version}"
echo
fail=0
while read -r c; do
  id="$(jq -r .claimId <<<"$c")"
  cam="$(run_camunda "$c")"; ork="$(run_orkes "$c")"
  printf '%s  (adjuster approves: %s)  orkes=%s\n' "$id" "$(jq -r .adjusterApproves <<<"$c")" "$(jq -r .wid <<<"$ork")"
  if [[ "$(jq -c .path <<<"$cam")" == "$(jq -c .path <<<"$ork")" ]]; then
    echo "  ✓ path    $(jq -r '.path | join(", ")' <<<"$cam")"
  else
    echo "  ✗ path    camunda: $(jq -r '.path | join(", ")' <<<"$cam")"
    echo "            orkes:   $(jq -r '.path | join(", ")' <<<"$ork")"; fail=1
  fi
  for k in $(jq -r '.[]' <<<"$FIELDS"); do
    a="$(jq -c --arg k "$k" '.out[$k]' <<<"$cam")"; b="$(jq -c --arg k "$k" '.out[$k]' <<<"$ork")"
    [[ "$a" == null && "$b" == null ]] && continue
    if [[ "$a" == "$b" ]]; then printf '  ✓ %-15s %s\n' "$k" "$a"
    else printf '  ✗ %-15s camunda=%s orkes=%s\n' "$k" "$a" "$b"; fail=1; fi
  done
  echo
done < <(jq -c '.[]' "$claims")

if [[ $fail == 0 ]]; then echo "✅ PARITY: Orkes matches Camunda on every claim"; else echo "❌ Differences found"; exit 1; fi
