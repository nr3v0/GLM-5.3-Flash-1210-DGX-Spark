#!/usr/bin/env bash
# The worker's NFS checkpoint volume is named after the checkpoint directory, so a volume made for one checkpoint is
# never reused for another; an explicit NFS_MODEL_VOLUME is kept as given.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.."
fails=0

check_volume() { # check_volume <name> <want NFS_MODEL_VOLUME> [VAR=value]...
  local name=$1 want=$2 got
  shift 2
  got=$(env -i PATH="$PATH" HOME="$HOME" GLM_NO_LOCAL=1 "$@" bash -c '
    source scripts/config.sh
    echo "$NFS_MODEL_VOLUME"')
  if [[ "$got" == "$want" ]]; then echo "nfs-volume: $name: pass"
  else echo "nfs-volume: $name: FAIL (got $got, want $want)" >&2; fails=1; fi
}

check_volume 'TP=2 2.5bpw keeps the old name' glm53-tp2-model GLM_TP2=1 TP=2 WORKER=user@host
check_volume 'TP=2 4bpw gets its own volume' glm53-tp2-model-4bpw GLM_TP2=1 TP=2 WORKER=user@host QUANT=4bpw
check_volume 'TP=2 4bpw by MODEL_ID' glm53-tp2-model-4bpw GLM_TP2=1 TP=2 WORKER=user@host MODEL_ID=Mia-AiLab/GLM-5.3-Flash-EXL3-v2-4bpw
check_volume 'TP=2 Ablit gets its own volume' glm53-tp2-model-ablit GLM_TP2=1 TP=2 WORKER=user@host ABLIT=1
check_volume 'explicit name is kept' my-volume GLM_TP2=1 TP=2 WORKER=user@host QUANT=4bpw NFS_MODEL_VOLUME=my-volume
check_volume 'start.sh default keeps the old name' glm53-model TP=2 WORKER=user@host
check_volume 'start.sh 4bpw gets its own volume' glm53-model-4bpw TP=2 WORKER=user@host QUANT=4bpw

exit "$fails"
