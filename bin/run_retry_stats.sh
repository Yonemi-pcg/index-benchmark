#!/usr/bin/env bash
# Measure throughput and concurrency-control restarts over skew parameters, key
# locality, and write ratios.
#
# Usage:
#   ./bin/run_retry_stats.sh <bench_bin> <config> [impl_suffix] > results.csv
#
#   <bench_bin>  : a path to run_bench built with -DINDEX_BENCH_RETRY_STATS=ON
#   <config>     : a configuration file in the same format as the one of
#                  `run_skew_locality.sh` (bench.env + SKEW_CANDIDATES,
#                  LOCALITY_CANDIDATES, WRITE_RATIO_CANDIDATES, INDEX_SIZE,
#                  DURATION, READ_OP, and WRITE_OP)
#   [impl_suffix]: appended to implementation names (e.g., "-nostats")
#
# Output columns (CSV without headers; the same layout as `run_skew_locality.sh`):
#   locality,skew,write_ratio,impl,thread,metric,op,stat,value
#
# In addition to the outputs of run_bench, each run adds the following rows:
#   metric=Restarts, stat=PerOp, op=Read|Update|Insert|Total|ReadLocked|ReadVersion
#     value: the number of restarts divided by the number of operations
#     (ReadLocked/ReadVersion: restarts of reads by their causes, ALEX-OLC only)
#   metric=Count, stat=Total, op=<counter name>
#     value: the raw counter (e.g., op=read_ops, op=update_restarts)
set -euo pipefail

if [ ${#} -lt 2 ]; then
  sed -n '2,24p' "${0}" 1>&2
  exit 1
fi

BENCH_BIN="${1}"
CONFIG_ENV="${2}"
IMPL_SUFFIX="${3:-}"

# shellcheck source=bench.env
source "${CONFIG_ENV}"

BENCH_OPTS=("--csv" "--timeout" "${BENCH_TIME_OUT}" "--page-size" "${PAGE_SIZE:-4096}")
if [ -n "${SEED:-}" ]; then
  BENCH_OPTS+=("--seed" "${SEED}")
fi

TMP_DIR="$(mktemp -d --tmpdir index_bench-XXXXXXXX)"
trap 'rm -rf "${TMP_DIR}"' EXIT
TMP_WLD="${TMP_DIR}/workload.yaml"
TMP_OUT="${TMP_DIR}/stdout.csv"
TMP_ERR="${TMP_DIR}/stderr.txt"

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
      PREFIX="${LOCALITY},${SKEW},${W_RATIO}"

      for IMPL in ${IMPL_CANDIDATES}; do
        LABEL="${IMPL}${IMPL_SUFFIX}"
        for THREAD_NUM in ${THREAD_CANDIDATES}; do
          for _ in $(seq "${BENCH_REPEAT_COUNT}"); do
            if ! "${BENCH_BIN}" "--${IMPL}" "--num-thread" "${THREAD_NUM}" \
              "${BENCH_OPTS[@]}" "${TMP_WLD}" > "${TMP_OUT}" 2> "${TMP_ERR}"; then
              echo "  [WARN] ${LABEL} with ${THREAD_NUM} threads failed:" 1>&2
              sed 's/^/    /' "${TMP_ERR}" 1>&2
              continue
            fi
            sed "s/^/${PREFIX},${LABEL},${THREAD_NUM},/" "${TMP_OUT}"

            STATS="$(grep '^\[retry_stats\]' "${TMP_ERR}" || true)"
            if [ -z "${STATS}" ]; then
              echo "  [WARN] no retry stats from ${LABEL} (built without INDEX_BENCH_RETRY_STATS=ON?)" 1>&2
              continue
            fi
            echo "${STATS}" | awk -v prefix="${PREFIX},${LABEL},${THREAD_NUM}" '
              {
                for (i = 2; i <= NF; ++i) {
                  split($i, kv, "=")
                  c[kv[1]] = kv[2]
                  printf "%s,Count,%s,Total,%s\n", prefix, kv[1], kv[2]
                }
                ops = c["read_ops"] + c["update_ops"] + c["insert_ops"]
                if (c["read_ops"] > 0) {
                  printf "%s,Restarts,Read,PerOp,%.9g\n", prefix, c["read_restarts"] / c["read_ops"]
                  # only ALEX-OLC counts the causes of restarts (SALI leaves them zero)
                  if (c["read_restarts_locked"] + c["read_restarts_version"] == c["read_restarts"]) {
                    printf "%s,Restarts,ReadLocked,PerOp,%.9g\n", prefix, c["read_restarts_locked"] / c["read_ops"]
                    printf "%s,Restarts,ReadVersion,PerOp,%.9g\n", prefix, c["read_restarts_version"] / c["read_ops"]
                  }
                }
                if (c["update_ops"] > 0) {
                  printf "%s,Restarts,Update,PerOp,%.9g\n", prefix, c["update_restarts"] / c["update_ops"]
                }
                if (c["insert_ops"] > 0) {
                  printf "%s,Restarts,Insert,PerOp,%.9g\n", prefix, c["insert_restarts"] / c["insert_ops"]
                }
                if (ops > 0) {
                  printf "%s,Restarts,Total,PerOp,%.9g\n", prefix, (c["read_restarts"] + c["update_restarts"] + c["insert_restarts"]) / ops
                }
              }'
          done
        done
      done
    done
  done
done
