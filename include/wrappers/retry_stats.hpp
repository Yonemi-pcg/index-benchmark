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
// conflict. Each thread counts events in its own thread-local counters without
// any synchronization, and adds them to global ones when the thread exits.
// The totals are printed to the standard error at process exit as follows:
//
//   [retry_stats] read_ops=... read_restarts=... ... update_restarts=...
//
// The counters are compiled only if `INDEX_BENCH_RETRY_STATS` is defined (i.e.,
// `-DINDEX_BENCH_RETRY_STATS=ON` in CMake); otherwise, the macro is a no-op.

#ifdef INDEX_BENCH_RETRY_STATS

// C++ standard libraries
#include <atomic>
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
  /// The number of counter kinds.
  kCounterNum,
};

/// @brief Labels of counters in outputs.
inline constexpr const char *kLabels[kCounterNum] = {
    "read_ops",       "read_restarts", "read_restarts_locked", "read_restarts_version",
    "update_ops",     "update_restarts",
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
      if (cnt[i] > 0) {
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

}  // namespace dbgroup::index_bench::retry_stats

#define INDEX_BENCH_RETRY_STATS_INC(kind) \
  (++::dbgroup::index_bench::retry_stats::Local().cnt[::dbgroup::index_bench::retry_stats::kind])

#else  // INDEX_BENCH_RETRY_STATS

#define INDEX_BENCH_RETRY_STATS_INC(kind) ((void)0)

#endif  // INDEX_BENCH_RETRY_STATS

#endif  // INDEX_BENCHMARK_WRAPPERS_RETRY_STATS_HPP_
