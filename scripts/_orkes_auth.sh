# Shared auth helper. Source it; don't run it.
#
# Credentials, in order of precedence:
#   1. ORKES_SERVER_URL (e.g. https://my-cluster.orkesconductor.io/api), ORKES_KEY_ID, ORKES_KEY_SECRET
#   2. --profile <name> / ORKES_PROFILE: reads ~/.conductor-cli/config-<name>.yaml
#
# Exports: ORKES_API (base URL ending in /api) and ORKES_TOKEN.

_yaml_val() { sed -n "s/^$1:[[:space:]]*//p" "$2" | head -1 | tr -d '"'"'"; }

orkes_auth() {
  local profile="${ORKES_PROFILE:-}"
  if [[ -z "${ORKES_KEY_ID:-}" && -n "$profile" ]]; then
    local cfg="$HOME/.conductor-cli/config-$profile.yaml"
    [[ -f "$cfg" ]] || { echo "error: profile file $cfg not found" >&2; return 1; }
    ORKES_SERVER_URL="${ORKES_SERVER_URL:-$(_yaml_val server "$cfg")}"
    ORKES_KEY_ID="$(_yaml_val auth-key "$cfg")"
    ORKES_KEY_SECRET="$(_yaml_val auth-secret "$cfg")"
  fi
  : "${ORKES_SERVER_URL:?set ORKES_SERVER_URL or pass --profile}"
  : "${ORKES_KEY_ID:?set ORKES_KEY_ID or pass --profile}"
  : "${ORKES_KEY_SECRET:?set ORKES_KEY_SECRET or pass --profile}"

  ORKES_API="${ORKES_SERVER_URL%/}"
  [[ "$ORKES_API" == */api ]] || ORKES_API="$ORKES_API/api"

  ORKES_TOKEN="$(jq -n --arg k "$ORKES_KEY_ID" --arg s "$ORKES_KEY_SECRET" '{keyId:$k,keySecret:$s}' \
    | curl -sf -X POST "$ORKES_API/token" -H 'Content-Type: application/json' -d @- | jq -r .token)"
  [[ -n "$ORKES_TOKEN" && "$ORKES_TOKEN" != null ]] || { echo "error: could not get a token from $ORKES_API/token" >&2; return 1; }
  export ORKES_API ORKES_TOKEN
}
