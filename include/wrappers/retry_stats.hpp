/*
 * Copyright 2026 Database Group, Nagoya University
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#ifndef INDEX_BENCHMARK_WRAPPERS_RETRY_STATS_HPP_
#define INDEX_BENCHMARK_WRAPPERS_RETRY_STATS_HPP_

/*############################################################################*
 * Counters of concurrency-control retries in competitors
 *############################################################################*/
// Patched competitors (ALEX-OLC and SALI) call `INDEX_BENCH_RETRY_STATS_INC` at
// the start of each operation and at each restart caused by a concurrency
// conflict. SALI additionally records its structural modifications (i.e.,
// subtree rebuilds triggered by inserts) with `INDEX_BENCH_RETRY_STATS_ADD`,
// `INDEX_BENCH_RETRY_STATS_MAX`, and `INDEX_BENCH_RETRY_STATS_NOW`.
// Each thread counts events in its own thread-local counters without any
// synchronization, and adds them to global ones when the thread exits (counters
// of the `*_max` kinds keep their maximum values instead of sums).
// The totals are printed to the standard error at process exit as follows:
//
//   [retry_stats] read_ops=... read_restarts=... ... rebuild_max_ns=...
//
// Note that a value of a `*_ns` counter is the sum of elapsed times in each
// thread (i.e., not wall-clock time).
//
// The counters are compiled only if `INDEX_BENCH_RETRY_STATS` is defined (i.e.,
// `-DINDEX_BENCH_RETRY_STATS=ON` in CMake); otherwise, the macro is a no-op.

#ifdef INDEX_BENCH_RETRY_STATS

// C++ standard libraries
#include <atomic>
#include <chrono>
#include <cstddef>
#include <cstdint>
#include <cstdio>

namespace dbgroup::index_bench::retry_stats
{
/// @brief The kinds of counted events.
enum Counter : size_t {
  /// The number of read (lookup) operations.
  kReadOps = 0,
  /// The number of restarts of read operations for any reason.
  kReadRestarts,
  /// Restarts because a target node was locked by a writer (ALEX-OLC only).
  kReadRestartsLocked,
  /// Restarts because a target node was modified during reading (ALEX-OLC only).
  kReadRestartsVersion,
  /// The number of update operations.
  kUpdateOps,
  /// The number of restarts of update operations (e.g., failed lock attempts).
  kUpdateRestarts,
  /// The number of insert operations (SALI only).
  kInsertOps,
  /// The number of restarts of insert operations (SALI only).
  kInsertRestarts,
  /// Inserts that hit an occupied slot and created a child node (SALI only).
  kInsertConflicts,
  /// Subtree rebuilds decided after conflicts (SALI only).
  kRebuildTriggers,
  /// Rebuilds given up because another thread locked a part of the subtree.
  kRebuildAborts,
  /// Rebuilds completed (i.e., new subtrees were installed).
  kRebuilds,
  /// Completed rebuilds of the root (i.e., the entire tree).
  kRebuildsRoot,
  /// Completed rebuilds of children of the root.
  kRebuildsDepth1,
  /// The total number of keys in rebuilt subtrees.
  kRebuildKeys,
  /// The maximum number of keys in a rebuilt subtree.
  kRebuildMaxKeys,
  /// Time to lock and collect subtrees in completed rebuilds [ns].
  kRebuildScanNs,
  /// Time to build new subtrees [ns].
  kRebuildBuildNs,
  /// Time to install new subtrees into their parents [ns].
  kRebuildInstallNs,
  /// Total time of completed rebuilds [ns].
  kRebuildNs,
  /// The maximum time of a single rebuild [ns].
  kRebuildMaxNs,
  /// Time spent in aborted rebuilds [ns].
  kRebuildAbortNs,
  /// The number of advanced epochs in the epoch-based reclamation (SALI only).
  kEpochAdvances,
  /// Rebuilds skipped because subtrees exceeded INDEX_BENCH_SALI_MAX_REBUILD_KEYS.
  kRebuildSkips,
  /// Time spent in skipped rebuilds (i.e., partial scans) [ns].
  kRebuildSkipNs,
  /// The number of counter kinds.
  kCounterNum,
};

/// @brief Whether each counter keeps a maximum value instead of a sum.
inline constexpr bool kIsMax[kCounterNum] = {
    false, false, false, false, false, false,  // reads and updates
    false, false, false,                       // inserts
    false, false, false, false, false,         // rebuild counts
    false, true,                               // rebuilt keys
    false, false, false, false, true, false,   // rebuild times
    false,                                     // epochs
    false, false,                              // skipped rebuilds
};
static_assert(kIsMax[kRebuildMaxKeys] && kIsMax[kRebuildMaxNs] && !kIsMax[kRebuildNs]);
static_assert(!kIsMax[kRebuildAbortNs] && !kIsMax[kEpochAdvances] && !kIsMax[kRebuildSkipNs]);
static_assert(sizeof(kIsMax) / sizeof(kIsMax[0]) == kCounterNum);

/// @brief Labels of counters in outputs.
inline constexpr const char *kLabels[kCounterNum] = {
    "read_ops",           "read_restarts",       "read_restarts_locked", "read_restarts_version",
    "update_ops",         "update_restarts",     "insert_ops",           "insert_restarts",
    "insert_conflicts",   "rebuild_triggers",    "rebuild_aborts",       "rebuilds",
    "rebuilds_root",      "rebuilds_depth1",     "rebuild_keys",         "rebuild_max_keys",
    "rebuild_scan_ns",    "rebuild_build_ns",    "rebuild_install_ns",   "rebuild_ns",
    "rebuild_max_ns",     "rebuild_abort_ns",    "epoch_advances",       "rebuild_skips",
    "rebuild_skip_ns",
};

/// @brief Global counters to accumulate thread-local ones.
inline std::atomic_uint64_t global_counters[kCounterNum]{};

/**
 * @brief Thread-local counters that are flushed into global ones at thread exit.
 *
 */
struct alignas(64) LocalCounters {
  uint64_t cnt[kCounterNum]{};

  ~LocalCounters()
  {
    for (size_t i = 0; i < kCounterNum; ++i) {
      if (cnt[i] == 0) continue;
      if (kIsMax[i]) {
        auto cur = global_counters[i].load(std::memory_order_relaxed);
        while (cur < cnt[i] && !global_counters[i].compare_exchange_weak(  //
                                   cur, cnt[i], std::memory_order_relaxed)) {
          // retry with the updated value
        }
      } else {
        global_counters[i].fetch_add(cnt[i], std::memory_order_relaxed);
      }
    }
  }
};

/**
 * @return The counters of the calling thread.
 */
inline auto
Local()  //
    -> LocalCounters &
{
  thread_local LocalCounters counters{};
  return counters;
}

/**
 * @brief A reporter that prints the global counters at process exit.
 *
 * @note The destructors of thread-local counters in worker threads run when
 * they are joined, and those in the main thread run before this destructor.
 */
struct Reporter {
  ~Reporter()
  {
    uint64_t sum = 0;
    for (size_t i = 0; i < kCounterNum; ++i) {
      sum += global_counters[i].load(std::memory_order_relaxed);
    }
    if (sum == 0) return;  // no instrumented operation was performed

    std::fprintf(stderr, "[retry_stats]");
    for (size_t i = 0; i < kCounterNum; ++i) {
      std::fprintf(stderr, " %s=%llu", kLabels[i],
                   static_cast<unsigned long long>(  // NOLINT
                       global_counters[i].load(std::memory_order_relaxed)));
    }
    std::fprintf(stderr, "\n");
  }
};

/// @brief The reporter instance shared by all the translation units.
inline Reporter reporter{};

/**
 * @return The current time of a monotonic clock in nanoseconds.
 */
inline auto
Now()  //
    -> uint64_t
{
  return static_cast<uint64_t>(std::chrono::duration_cast<std::chrono::nanoseconds>(
                                   std::chrono::steady_clock::now().time_since_epoch())
                                   .count());
}

/**
 * @brief Keep the maximum value in a thread-local counter.
 *
 */
inline void
KeepMax(  //
    const Counter kind,
    const uint64_t val)
{
  auto &cnt = Local().cnt[kind];
  if (cnt < val) cnt = val;
}

}  // namespace dbgroup::index_bench::retry_stats

#define INDEX_BENCH_RETRY_STATS_INC(kind) \
  (++::dbgroup::index_bench::retry_stats::Local().cnt[::dbgroup::index_bench::retry_stats::kind])
#define INDEX_BENCH_RETRY_STATS_ADD(kind, val)                                                \
  (::dbgroup::index_bench::retry_stats::Local().cnt[::dbgroup::index_bench::retry_stats::kind] += \
   static_cast<uint64_t>(val))
#define INDEX_BENCH_RETRY_STATS_MAX(kind, val) \
  ::dbgroup::index_bench::retry_stats::KeepMax(  \
      ::dbgroup::index_bench::retry_stats::kind, static_cast<uint64_t>(val))
#define INDEX_BENCH_RETRY_STATS_NOW() (::dbgroup::index_bench::retry_stats::Now())

#else  // INDEX_BENCH_RETRY_STATS

#define INDEX_BENCH_RETRY_STATS_INC(kind) ((void)0)
#define INDEX_BENCH_RETRY_STATS_ADD(kind, val) ((void)0)
#define INDEX_BENCH_RETRY_STATS_MAX(kind, val) ((void)0)
#define INDEX_BENCH_RETRY_STATS_NOW() (uint64_t{0})

#endif  // INDEX_BENCH_RETRY_STATS

#endif  // INDEX_BENCHMARK_WRAPPERS_RETRY_STATS_HPP_
