#!/usr/bin/env bash
set -euo pipefail

# Idempotent setup for lexe-dev-hetzner: reboot when the agents are quiet (see
# reboot-when-quiet.py), not at a fixed time. Unattended-upgrades keeps
# installing updates daily. Run it after secure-ubuntu-server.sh, whose weekly
# reboot it turns off.
#
# Usage: sudo ./setup-quiet-reboots.sh

if [[ $EUID -ne 0 ]]; then
  echo "Error: must be run as root (use sudo)" >&2
  exit 1
fi

dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
install -m 755 "$dir/reboot-when-quiet.py" /usr/local/sbin/reboot-when-quiet

# LogLevelMax drops systemd's own start and stop lines for every run.
cat > /etc/systemd/system/reboot-when-quiet.service << 'EOF'
[Unit]
Description=Reboot once the Paseo agents are quiet

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/reboot-when-quiet
RuntimeDirectory=reboot-when-quiet
RuntimeDirectoryPreserve=yes
TimeoutStartSec=10min
LogLevelMax=notice
EOF

cat > /etc/systemd/system/reboot-when-quiet.timer << 'EOF'
[Unit]
Description=Check every minute whether to reboot

[Timer]
OnCalendar=minutely
AccuracySec=1s

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now reboot-when-quiet.timer

# Turn off the fixed reboots last, so that something always reboots.
if systemctl cat weekly-reboot.timer &> /dev/null; then
  systemctl disable --now weekly-reboot.timer
fi
cat > /etc/apt/apt.conf.d/52unattended-upgrades-local << 'EOF'
// reboot-when-quiet.timer reboots instead, once the agents are quiet. Written
// by scripts/setup-quiet-reboots.sh in the dotfiles.
Unattended-Upgrade::Automatic-Reboot "false";
EOF

echo "reboot-when-quiet.timer: OK"
