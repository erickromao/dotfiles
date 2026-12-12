#!/bin/sh
# Instala (ou, com --remove, remove) o nd-reclaim. Precisa de root:  sudo ./install.sh
# Só Linux com systemd e cgroup v2 (kernel >= 5.19, por causa do memory.reclaim).
set -e
[ "$(id -u)" = 0 ] || { echo "rode com sudo" >&2; exit 1; }
dir=$(cd "$(dirname "$0")" && pwd)

if [ "$1" = "--remove" ]; then
  systemctl disable --now nd-reclaim.timer 2>/dev/null || true
  rm -f /etc/systemd/system/nd-reclaim.service /etc/systemd/system/nd-reclaim.timer /usr/local/bin/nd-reclaim
  systemctl daemon-reload
  echo "nd-reclaim removido."
  exit 0
fi

[ -e /sys/fs/cgroup/user.slice/memory.reclaim ] || { echo "este kernel não tem memory.reclaim (cgroup v2, kernel >= 5.19)" >&2; exit 1; }
install -Dm755 "$dir/nd-reclaim"         /usr/local/bin/nd-reclaim
install -Dm644 "$dir/nd-reclaim.service" /etc/systemd/system/nd-reclaim.service
install -Dm644 "$dir/nd-reclaim.timer"   /etc/systemd/system/nd-reclaim.timer
systemctl daemon-reload
systemctl enable --now nd-reclaim.timer
echo "nd-reclaim instalado. Estado:  systemctl list-timers nd-reclaim.timer"
echo "Ver a decisão sem agir:        ND_DRY=1 /usr/local/bin/nd-reclaim"
echo "Desinstalar:                   sudo $dir/install.sh --remove"
