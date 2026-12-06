# CityDesign Remote Manager — Public Agent Installer

This public repository intentionally contains installer entry points and documentation only. The Agent implementation is served by the authenticated CityDesign Remote Manager after validation of a one-time enrollment token.

## Install on a new Linux server

Create a server enrollment in the Manager panel, copy the generated command, and run it on the target machine with root privileges. The command follows this form:

```bash
curl -fsSL https://raw.githubusercontent.com/MortezaAfshari/CityDesign-Remote-Manager/main/install-agent.sh | sudo bash -s -- --token 'ONE_TIME_TOKEN' --name 'my-server' --manager 'https://manager.citydesign.ir:334'
```

Requirements: Linux, systemd, Python 3, curl, outbound HTTPS, and root access for installation. No inbound port is opened.

The installer retrieves the Agent package from `POST /__agent/package` on the Manager using the one-time token. It does not download Agent source code from GitHub. The Agent then exchanges the enrollment token at `POST /v1/enroll` and stores its issued credential with file mode 0600.

## Security scope

The current Agent is read-only. Supported checks include host information, memory, uptime, disk usage, and service status for a fixed allowlist. Arbitrary shell execution and remote write operations are not supported.

## Service

```bash
systemctl status citydesign-agent
journalctl -u citydesign-agent -f
systemctl restart citydesign-agent
sudo systemctl disable --now citydesign-agent
```

Agent state: `/var/lib/citydesign-agent/agent.json` (owned by the service account, mode 0600).

## Uninstall

```bash
sudo systemctl disable --now citydesign-agent
sudo rm -f /etc/systemd/system/citydesign-agent.service
sudo systemctl daemon-reload
sudo rm -rf /usr/local/lib/citydesign-agent /var/lib/citydesign-agent
sudo userdel citydesign-agent 2>/dev/null || true
```

Revoke the server's Agent credential in the Manager separately when that feature is available.
