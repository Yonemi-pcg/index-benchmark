#!/usr/bin/env bash
# Run a workload repeatedly with interleaved implementations, and record one CSV
# row per run with its throughput, tail latency, and counters of concurrency
# control (e.g., SALI's subtree rebuilds).
#
# Usage:
#   ./bin/run_per_run_stats.sh <bench_bin> <config> <workload_yaml> > runs.csv
#
#   <bench_bin>    : a path to run_bench built with -DINDEX_BENCH_RETRY_STATS=ON
#   <config>       : a configuration file in the format of `bench.env`
#                    (IMPL_CANDIDATES, THREAD_CANDIDATES, BENCH_REPEAT_COUNT,
#                    BENCH_TIME_OUT, PAGE_SIZE, and SEED are used)
#   <workload_yaml>: a workload file (e.g., workload/construct_random.yaml)
#
# Runs are ordered as "for each repetition, for each thread count, for each
# implementation" so that implementations alternate and share the same periods
# of time (i.e., background load on a server affects them similarly).
#
# Output: a CSV file WITH a header line, whose columns are
#   run,impl,thread,rep,start_time,wall_s,load1,throughput,latency_p99_ns,
#   latency_p9999_ns, and the counters printed by `[retry_stats]`
#   (empty for implementations without counters, e.g., b-tree).
#   - wall_s : the elapsed wall-clock time of the whole process [s]
#   - load1  : the 1-minute load average of the server just before the run
set -euo pipefail

if [ ${#} -ne 3 ]; then
  sed -n '2,24p' "${0}" 1>&2
  exit 1
fi

BENCH_BIN="${1}"
CONFIG_ENV="${2}"
WORKLOAD="${3}"

# shellcheck source=bench.env
source "${CONFIG_ENV}"

BENCH_OPTS=("--csv" "--timeout" "${BENCH_TIME_OUT}" "--page-size" "${PAGE_SIZE:-4096}")
if [ -n "${SEED:-}" ]; then
  BENCH_OPTS+=("--seed" "${SEED}")
fi

# the counters in the order of `include/wrappers/retry_stats.hpp`
COUNTERS=(
  read_ops read_restarts read_restarts_locked read_restarts_version
  update_ops update_restarts insert_ops insert_restarts
  insert_conflicts rebuild_triggers rebuild_aborts rebuilds
  rebuilds_root rebuilds_depth1 rebuild_keys rebuild_max_keys
  rebuild_scan_ns rebuild_build_ns rebuild_install_ns rebuild_ns
  rebuild_max_ns rebuild_abort_ns epoch_advances rebuild_skips
  rebuild_skip_ns
)

TMP_DIR="$(mktemp -d --tmpdir index_bench-XXXXXXXX)"
trap 'rm -rf "${TMP_DIR}"' EXIT
TMP_OUT="${TMP_DIR}/stdout.csv"
TMP_ERR="${TMP_DIR}/stderr.txt"

HEADER="run,impl,thread,rep,start_time,wall_s,load1,throughput,latency_p99_ns,latency_p9999_ns"
for C in "${COUNTERS[@]}"; do
  HEADER="${HEADER},${C}"
done
echo "${HEADER}"

RUN=0
for REP in $(seq "${BENCH_REPEAT_COUNT}"); do
  for THREAD_NUM in ${THREAD_CANDIDATES}; do
    for IMPL in ${IMPL_CANDIDATES}; do
      RUN=$((RUN + 1))
      START="$(date '+%F %T')"
      LOAD1="$(cut -d' ' -f1 /proc/loadavg)"
      echo "[${START}] run=${RUN} impl=${IMPL} thread=${THREAD_NUM} rep=${REP} load1=${LOAD1}" 1>&2

      T0="$(date +%s.%N)"
      if ! "${BENCH_BIN}" "--${IMPL}" "--num-thread" "${THREAD_NUM}" \
        "${BENCH_OPTS[@]}" "${WORKLOAD}" > "${TMP_OUT}" 2> "${TMP_ERR}"; then
        echo "  [WARN] ${IMPL} with ${THREAD_NUM} threads failed:" 1>&2
        sed 's/^/    /' "${TMP_ERR}" 1>&2
        continue
      fi
      T1="$(date +%s.%N)"
      WALL="$(echo "${T1} - ${T0}" | bc | sed "s/^\./0./")"

      THROUGHPUT="$(awk -F, '$1=="Throughput" && $2=="Total" {print $4}' "${TMP_OUT}")"
      if [ -z "${THROUGHPUT}" ]; then
        echo "  [WARN] no throughput from ${IMPL} with ${THREAD_NUM} threads:" 1>&2
        sed 's/^/    /' "${TMP_ERR}" 1>&2
        continue
      fi
      P99="$(awk -F, '$1=="Latency" && $2=="Total" && $3=="0.99" {print $4}' "${TMP_OUT}")"
      P9999="$(awk -F, '$1=="Latency" && $2=="Total" && $3=="0.9999" {print $4}' "${TMP_OUT}")"

      ROW="${RUN},${IMPL},${THREAD_NUM},${REP},${START},${WALL},${LOAD1},${THROUGHPUT},${P99},${P9999}"
      STATS="$(grep '^\[retry_stats\]' "${TMP_ERR}" || true)"
      for C in "${COUNTERS[@]}"; do
        VAL="$(echo "${STATS}" | tr ' ' '\n' | awk -F= -v k="${C}" '$1==k {print $2}')"
        ROW="${ROW},${VAL}"
      done
      echo "${ROW}"
    done
  done
done
