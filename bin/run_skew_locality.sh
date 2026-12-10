#!/usr/bin/env bash
# Measure throughput/latency over skew parameters and key locality.
#
# Usage:
#   ./bin/run_skew_locality.sh <bench_bin> <config> [impl_suffix] > results.csv
#
#   <bench_bin>  : a path to run_bench
#   <config>     : a configuration file (bench.env format) that also defines
#                  SKEW_CANDIDATES, LOCALITY_CANDIDATES, WRITE_RATIO_CANDIDATES,
#                  INDEX_SIZE, DURATION, READ_OP, and WRITE_OP
#   [impl_suffix]: appended to implementation names (e.g., "-nostats")
#
# Output columns (CSV without headers):
#   locality,skew,write_ratio,impl,thread,metric,op,stat,value
set -euo pipefail

if [ ${#} -lt 2 ]; then
  sed -n '2,14p' "${0}" 1>&2
  exit 1
fi

BENCH_BIN="${1}"
CONFIG_ENV="${2}"
IMPL_SUFFIX="${3:-}"
WORKSPACE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=bench.env
source "${CONFIG_ENV}"

TMP_WLD="$(mktemp --tmpdir index_bench-XXXXXXXX.yaml)"
trap 'rm -f "${TMP_WLD}"' EXIT

for LOCALITY in ${LOCALITY_CANDIDATES}; do
  for SKEW in ${SKEW_CANDIDATES}; do
    for W_RATIO in ${WRITE_RATIO_CANDIDATES}; do
      R_RATIO=$(echo "1 - ${W_RATIO}" | bc | sed "s/^\./0./g")
      if [ "$(echo "${W_RATIO} == 0" | bc)" -eq 1 ]; then
        RATIOS="{ ${READ_OP}: 1.0 }"
      else
        RATIOS="{ ${READ_OP}: ${R_RATIO}, ${WRITE_OP}: ${W_RATIO} }"
      fi
      cat << EOS > "${TMP_WLD}"
workload: zipf

operations:
  - ratios: ${RATIOS}
    scan_size: null
    per_thread: false
    skew_parameter: ${SKEW}
    duration: ${DURATION}

vary_hot_spot: false

initialization:
  use_all_cores: true
  use_bulkload: true

dataset:
  type: integer
  src:
    type: simulation
    path: null
  num: ${INDEX_SIZE}
  has_locality: ${LOCALITY}
EOS
      echo "[$(date '+%F %T')] locality=${LOCALITY} skew=${SKEW} write_ratio=${W_RATIO}" 1>&2
      "${WORKSPACE_DIR}/bin/measure.sh" "${BENCH_BIN}" "${CONFIG_ENV}" "${TMP_WLD}" \
        | sed -E "s/^([^,]+),/\1${IMPL_SUFFIX},/" \
        | sed "s/^/${LOCALITY},${SKEW},${W_RATIO},/"
    done
  done
done