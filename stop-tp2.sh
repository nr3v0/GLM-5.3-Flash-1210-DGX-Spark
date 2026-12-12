#!/usr/bin/env bash
# Stop both ranks started by ./start-tp2.sh and archive their logs via ./stop.sh.
# Set STOP_NFS=1 to also remove the userspace NFS-Ganesha sidecar container on this Spark.
# WORKER may be left out: the last two-Spark start recorded it. The sidecar is removed only once rank 1 is known to
# be stopped, because the worker's NFS mounts are hard: removed under a rank that is still shutting down, the
# sidecar leaves that container hanging on its unmount until the NFS timeout (minutes).
#
# Usage:
#   ./stop-tp2.sh
#   STOP_NFS=1 ./stop-tp2.sh
set -euo pipefail

case "${1:-}" in
  help|-h|--help)
    awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
    exit 0
    ;;
esac

REPO_ROOT=$(cd -- "$(dirname -- "$(readlink -f -- "$0")")" && pwd -P)
export TP=2

# Config and node helpers, as start-tp2.sh loads them: WORKER, STATE_DIR, wssh, warn.
# shellcheck source=scripts/prepare.sh
source "$REPO_ROOT/scripts/prepare.sh"
use_recorded_worker
[[ -z "$WORKER" ]] || export WORKER

"$REPO_ROOT/stop.sh" "$@"

if [[ "${STOP_NFS:-0}" == 1 && "${DRY_RUN:-0}" != 1 ]]; then
  nfs_c="${NFS_DOCKER_CONTAINER:-glm53-tp2-nfs}"
  if docker container inspect "$nfs_c" >/dev/null 2>&1; then
    if [[ -z "$WORKER" ]]; then
      warn W_NFS "NFS sidecar $nfs_c left running: WORKER is not set and no start recorded one, so rank 1 was not stopped from here and may still hold its NFS mounts. Run: WORKER=<the worker's ssh target> STOP_NFS=1 ./stop-tp2.sh"
      exit 1
    fi
    # stop.sh has stopped and removed rank 1; a container that is still there has not let go of its mounts.
    if ! left=$(wssh docker ps -aq --filter "name=^/${CONTAINER_NAME}\$" 2>/dev/null) || [[ -n "$left" ]]; then
      warn W_NFS "NFS sidecar $nfs_c left running: $CONTAINER_NAME is still listed on $(worker_host), or the worker could not be asked. Remove it there (docker rm $CONTAINER_NAME), then run STOP_NFS=1 ./stop-tp2.sh again."
      exit 1
    fi
    docker rm -f "$nfs_c" >/dev/null 2>&1 || true
    printf 'Removed NFS sidecar container %s.\n' "$nfs_c"
  fi
fi
