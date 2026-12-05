#!/bin/sh
# Copies the EasyAntiCheat_EOS_Setup helper Epic extracts under /tmp while a
# protected game launches, so the service can be installed without handling
# Epic's binary by hand. Runs as root from easyanticheat-eos-capture.path.
set -eu

target="@dataDir@/easyanticheat_eos"

# The game writes the file and removes its directory seconds later, so keep
# looking for a few seconds instead of racing it once.
i=0
while [ "$i" -lt 20 ]; do
  candidate=""
  for f in /tmp/EasyAntiCheat_EOS_Setup.*/EasyAntiCheat_EOS_Setup; do
    [ -f "$f" ] || continue
    if [ -z "$candidate" ] || [ "$f" -nt "$candidate" ]; then
      candidate="$f"
    fi
  done

  # Only take a finished file: Epic's helper is an ELF, a partial copy is not.
  if [ -n "$candidate" ] && [ "$(od -An -tx1 -N4 "$candidate" | tr -d ' \n')" = "7f454c46" ]; then
    install -Dm755 "$candidate" "$target"
    echo "captured $candidate -> $target"
    # Let the socket use the new helper on the next launch.
    systemctl try-restart easyanticheat_eos.socket >/dev/null 2>&1 || true
    exit 0
  fi

  i=$((i + 1))
  sleep 0.5
done

echo "no EasyAntiCheat_EOS_Setup appeared under /tmp this time; launch a protected game once" >&2
exit 0
