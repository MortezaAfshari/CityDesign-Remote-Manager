#!/usr/bin/env bash
# Compatibility bridge for the Manager Agent Console.
set -Eeuo pipefail
BASE="https://manager.citydesign.ir:334"
TOKEN=""
NAME64=""
while (($#)); do
  case "$1" in
    --base) [[ $# -ge 2 ]] || exit 2; BASE="$2"; shift 2 ;;
    --token) [[ $# -ge 2 ]] || exit 2; TOKEN="$2"; shift 2 ;;
    --name64) [[ $# -ge 2 ]] || exit 2; NAME64="$2"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done
[[ $EUID -eq 0 ]] || { echo "Run with sudo/root." >&2; exit 1; }
[[ -n "$TOKEN" && -n "$NAME64" ]] || { echo "Missing enrollment token or server name." >&2; exit 2; }
[[ "$BASE" == https://* ]] || { echo "Manager URL must use HTTPS." >&2; exit 2; }
NAME="$(printf '%s' "$NAME64" | base64 -d)"
exec bash -c 'curl --fail --silent --show-error --location --proto "=https" --tlsv1.2 "$1" | bash -s -- --manager "$2" --token "$3" --name "$4"' _ \
  "https://raw.githubusercontent.com/MortezaAfshari/CityDesign-Remote-Manager/main/install-agent.sh" "${BASE%/}" "$TOKEN" "$NAME"
