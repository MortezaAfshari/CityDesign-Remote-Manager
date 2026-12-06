#!/usr/bin/env bash
set -Eeuo pipefail

MANAGER_URL="https://manager.citydesign.ir:334"
TOKEN=""
SERVER_NAME=""
AGENT_USER="citydesign-agent"
INSTALL_DIR="/usr/local/lib/citydesign-agent"
STATE_DIR="/var/lib/citydesign-agent"
SERVICE="citydesign-agent.service"
TMP_FILE=""
PAYLOAD_FILE=""

usage() {
  cat <<'EOF'
CityDesign Remote Manager Agent installer

Usage:
  curl -fsSL https://raw.githubusercontent.com/MortezaAfshari/CityDesign-Remote-Manager/main/install-agent.sh | sudo bash -s -- --token TOKEN --name "SERVER NAME" [--manager https://manager.example:334]

Options:
  --token TOKEN       One-time enrollment token from the Manager panel (required)
  --name NAME         Friendly server name (required)
  --manager URL       Manager base URL (default: https://manager.citydesign.ir:334)
  --help              Show this help
EOF
}

while (($#)); do
  case "$1" in
    --token) [[ $# -ge 2 ]] || { echo "Missing value for --token" >&2; exit 2; }; TOKEN="$2"; shift 2 ;;
    --name) [[ $# -ge 2 ]] || { echo "Missing value for --name" >&2; exit 2; }; SERVER_NAME="$2"; shift 2 ;;
    --manager) [[ $# -ge 2 ]] || { echo "Missing value for --manager" >&2; exit 2; }; MANAGER_URL="$2"; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

[[ $EUID -eq 0 ]] || { echo "ERROR: Run this installer with sudo/root." >&2; exit 1; }
[[ -n "$TOKEN" && -n "$SERVER_NAME" ]] || { echo "ERROR: --token and --name are required." >&2; usage >&2; exit 2; }
[[ "$MANAGER_URL" == https://* ]] || { echo "ERROR: Manager URL must use HTTPS." >&2; exit 2; }
MANAGER_URL="${MANAGER_URL%/}"
install_missing_packages() {
  local need=0 cmd
  for cmd in curl python3; do
    command -v "$cmd" >/dev/null 2>&1 || need=1
  done
  if [[ ! -s /etc/ssl/certs/ca-certificates.crt && ! -s /etc/pki/tls/certs/ca-bundle.crt ]]; then need=1; fi
  [[ "$need" -eq 1 ]] || return 0

  echo "[PRECHECK] Installing missing prerequisites..."
  if command -v apt-get >/dev/null 2>&1; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update
    apt-get install -y curl ca-certificates python3
  elif command -v dnf >/dev/null 2>&1; then
    dnf install -y curl ca-certificates python3
  elif command -v yum >/dev/null 2>&1; then
    yum install -y curl ca-certificates python3
  elif command -v zypper >/dev/null 2>&1; then
    zypper --non-interactive refresh
    zypper --non-interactive install curl ca-certificates python3
  elif command -v apk >/dev/null 2>&1; then
    apk add --no-cache curl ca-certificates python3
  else
    echo "ERROR: No supported package manager found (apt, dnf, yum, zypper, apk)." >&2
    exit 1
  fi
  command -v curl >/dev/null 2>&1 || { echo "ERROR: curl installation failed." >&2; exit 1; }
  command -v python3 >/dev/null 2>&1 || { echo "ERROR: Python 3 installation failed." >&2; exit 1; }
}

install_missing_packages
command -v systemctl >/dev/null 2>&1 || { echo "ERROR: systemd is required; this installer supports systemd-based Linux only." >&2; exit 1; }

TMP_FILE="$(mktemp)"
PAYLOAD_FILE="$(mktemp)"
chmod 0600 "$PAYLOAD_FILE"
trap 'rm -f "$TMP_FILE" "$PAYLOAD_FILE"' EXIT

echo "[1/6] Downloading the Agent package from the Manager over HTTPS..."
python3 - "$TOKEN" "$PAYLOAD_FILE" <<'PY'
import json, sys
with open(sys.argv[2], "w", encoding="utf-8") as f:
    json.dump({"token": sys.argv[1]}, f)
PY
curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 \
  --request POST --header 'Content-Type: application/json' \
  --data-binary "@$PAYLOAD_FILE" "$MANAGER_URL/__agent/package" -o "$TMP_FILE"
grep -q 'def enroll(' "$TMP_FILE" || { echo "ERROR: Manager returned an invalid Agent package." >&2; exit 1; }
python3 -m py_compile "$TMP_FILE"

echo "[2/6] Creating the restricted service account..."
if ! id "$AGENT_USER" >/dev/null 2>&1; then
  useradd --system --home-dir "$STATE_DIR" --create-home --shell /usr/sbin/nologin "$AGENT_USER"
fi
install -d -o "$AGENT_USER" -g "$AGENT_USER" -m 0750 "$STATE_DIR"
install -d -o root -g root -m 0755 "$INSTALL_DIR"

echo "[3/6] Installing the Agent package..."
install -o root -g root -m 0755 "$TMP_FILE" "$INSTALL_DIR/agent.py"

echo "[4/6] Writing the one-time enrollment configuration..."
python3 - "$MANAGER_URL" "$TOKEN" "$SERVER_NAME" "$STATE_DIR/agent.json" "$AGENT_USER" <<'PY'
import grp, json, os, pwd, sys
manager, token, name, path, user = sys.argv[1:]
data = {"base_url": manager, "enrollment_token": token, "server_name": name}
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(data, f)
    f.write("\n")
entry = pwd.getpwnam(user)
os.chown(tmp, entry.pw_uid, grp.getgrnam(user).gr_gid)
os.chmod(tmp, 0o600)
os.replace(tmp, path)
PY

echo "[5/6] Installing and starting the systemd service..."
cat > "/etc/systemd/system/$SERVICE" <<'UNIT'
[Unit]
Description=CityDesign Remote Manager Agent
Wants=network-online.target
After=network-online.target

[Service]
Type=simple
User=citydesign-agent
Group=citydesign-agent
Environment=CDRM_AGENT_CONFIG=/var/lib/citydesign-agent/agent.json
ExecStart=/usr/bin/python3 /usr/local/lib/citydesign-agent/agent.py
Restart=always
RestartSec=15
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectControlGroups=true
RestrictSUIDSGID=true
LockPersonality=true
MemoryDenyWriteExecute=true
ReadWritePaths=/var/lib/citydesign-agent
UMask=0077

[Install]
WantedBy=multi-user.target
UNIT
chmod 0644 "/etc/systemd/system/$SERVICE"
systemctl daemon-reload
systemctl enable --now "$SERVICE"

echo "[6/6] Verifying the service..."
if systemctl is-active --quiet "$SERVICE"; then
  echo "PASS: CityDesign Agent service is active."
  echo "Service: $SERVICE"
  echo "Logs: journalctl -u $SERVICE -f"
else
  echo "FAIL: Agent service did not become active." >&2
  systemctl --no-pager --full status "$SERVICE" || true
  exit 1
fi
