#!/usr/bin/env bash
# stop-tp2.sh without WORKER uses the worker the last two-Spark start recorded, and STOP_NFS=1 removes the NFS
# sidecar only when rank 1 is known to be gone from the worker. docker and ssh are stand-ins; no Spark is needed.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.."
tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/bin"
# docker: no rank 0 here, the sidecar exists; every call is written down.
cat > "$tmp/bin/docker" <<'SH'
#!/usr/bin/env bash
echo "docker $*" >> "$CALLS"
case "$1 ${2:-} ${3:-}" in
  'info  ') exit 0 ;;
  'container inspect glm53-tp2-nfs') exit 0 ;;
  'container inspect '*) exit 1 ;;
  'rm -f glm53-tp2-nfs') exit 0 ;;
esac
exit 0
SH
# ssh: the worker. WORKER_PS is what its `docker ps -aq` prints; WORKER_DOWN=1 makes it unreachable.
cat > "$tmp/bin/ssh" <<'SH'
#!/usr/bin/env bash
echo "ssh $*" >> "$CALLS"
[[ "${WORKER_DOWN:-0}" != 1 ]] || exit 255
case "$*" in
  *'docker ps -aq'*) printf '%s' "${WORKER_PS:-}"; [[ -z "${WORKER_PS:-}" ]] || echo ;;
  *'container inspect'*) exit 1 ;;
esac
exit 0
SH
chmod +x "$tmp/bin/docker" "$tmp/bin/ssh"
fails=0

check() { # check <name> <want exit> <want sidecar removed: yes|no> <want ssh target or -> [VAR=value]...
  local name=$1 want_rc=$2 want_rm=$3 want_ssh=$4 rc=0 rm=no
  shift 4
  : > "$tmp/calls"
  env -i PATH="$tmp/bin:$PATH" HOME="$HOME" GLM_NO_LOCAL=1 CALLS="$tmp/calls" STATE_DIR="$tmp/state" \
    LOG_DIR="$tmp/logs" STOP_NFS=1 "$@" ./stop-tp2.sh > "$tmp/out" 2>&1 || rc=$?
  ! grep -qx 'docker rm -f glm53-tp2-nfs' "$tmp/calls" || rm=yes
  if [[ "$rc" != "$want_rc" || "$rm" != "$want_rm" ]]; then
    echo "stop-tp2-worker: $name: FAIL (exit $rc, sidecar removed $rm; want exit $want_rc, removed $want_rm)" >&2
    sed 's/^/    /' "$tmp/out" >&2; fails=1; return
  fi
  if [[ "$want_ssh" != - ]] && ! grep -q "^ssh .* $want_ssh " "$tmp/calls"; then
    echo "stop-tp2-worker: $name: FAIL (no ssh to $want_ssh)" >&2; fails=1; return
  fi
  if [[ "$want_ssh" == - ]] && grep -q '^ssh ' "$tmp/calls"; then
    echo "stop-tp2-worker: $name: FAIL (ssh was called with no worker known)" >&2; fails=1; return
  fi
  echo "stop-tp2-worker: $name: pass"
}

rm -rf "$tmp/state"
check 'no WORKER, none recorded: sidecar is kept' 1 no -
check 'WORKER given, rank 1 gone: sidecar is removed' 0 yes user@given WORKER=user@given
check 'WORKER given, rank 1 still listed: sidecar is kept' 1 no user@given WORKER=user@given WORKER_PS=0123456789ab
check 'WORKER given, worker unreachable: sidecar is kept' 1 no user@given WORKER=user@given WORKER_DOWN=1
mkdir -p "$tmp/state"; echo user@recorded > "$tmp/state/worker"
check 'no WORKER, one recorded: it is used' 0 yes user@recorded
check 'WORKER given wins over the recorded one' 0 yes user@given WORKER=user@given

exit "$fails"
