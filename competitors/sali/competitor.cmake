set(ORGANIZATION "cds_ruc")
set(COMPETITOR "sali")
string(TOUPPER ${COMPETITOR} COMPETITOR_FLAG)

index_bench_competitor_option(${COMPETITOR} OFF)

#------------------------------------------------------------------------------#
# Configuration
#------------------------------------------------------------------------------#

FetchContent_Declare(
  ${COMPETITOR}
  GIT_REPOSITORY "https://github.com/cds-ruc/IndexRepo.git"
  GIT_TAG "094c2d97a9e0b1a7e90647ce5858285b91acd69f" # the `sali` branch used by RoBin
)
FetchContent_Populate(${COMPETITOR})
set(SOURCE_DIR "${${COMPETITOR}_SOURCE_DIR}/src/core")

# patch the fetched sources only once
set(PATCHED_FLAG "${SOURCE_DIR}/.index_bench_patched")
if(NOT EXISTS "${PATCHED_FLAG}")
  # fix the semantics and concurrency of write operations (see `sali.patch`)
  execute_process(
    COMMAND git apply "${CMAKE_CURRENT_LIST_DIR}/sali.patch"
    WORKING_DIRECTORY "${${COMPETITOR}_SOURCE_DIR}"
    RESULT_VARIABLE PATCH_RESULT
  )
  if(NOT PATCH_RESULT EQUAL 0)
    message(FATAL_ERROR "[${COMPETITOR}] Failed to apply `sali.patch`.")
  endif()

  index_bench_suppress_output(
    "${SOURCE_DIR}/sali.h"
    "${SOURCE_DIR}/sali_base.h"
  )
  file(TOUCH "${PATCHED_FLAG}")
  message(STATUS "[${COMPETITOR}] The fetched sources have been patched.")
endif()

# insert counters of concurrency-control retries (see `retry_stats.patch`,
# `retry_stats_insert.patch`, and `include/wrappers/retry_stats.hpp`); they are
# compiled only with `INDEX_BENCH_RETRY_STATS=ON`
index_bench_apply_retry_stats_patch(
  "${COMPETITOR}" "${${COMPETITOR}_SOURCE_DIR}" "${SOURCE_DIR}/sali.h"
  "retry_stats.patch" "wrappers/retry_stats.hpp"
)
index_bench_apply_retry_stats_patch(
  "${COMPETITOR}" "${${COMPETITOR}_SOURCE_DIR}" "${SOURCE_DIR}/sali.h"
  "retry_stats_insert.patch" "INDEX_BENCH_RETRY_STATS_INC(kInsertOps)"
)

# an optional limit on the size of rebuilt subtrees (see `rebuild_cap.patch`);
# subtrees with more keys than this limit are never rebuilt (0: no limit)
set(
  INDEX_BENCH_SALI_MAX_REBUILD_KEYS "0" CACHE STRING
  "Do not rebuild SALI subtrees with more keys than this value (0: no limit)"
)
index_bench_apply_retry_stats_patch(
  "${COMPETITOR}" "${${COMPETITOR}_SOURCE_DIR}" "${SOURCE_DIR}/sali.h"
  "rebuild_cap.patch" "INDEX_BENCH_SALI_MAX_REBUILD_KEYS"
)

#------------------------------------------------------------------------------#
# Build targets
#------------------------------------------------------------------------------#

if(NOT TARGET ${ORGANIZATION}::${COMPETITOR})
  find_package(TBB REQUIRED)

  add_library(${COMPETITOR} INTERFACE)
  add_library(${ORGANIZATION}::${COMPETITOR} ALIAS ${COMPETITOR})
  # treat the fetched headers as system ones to suppress their warnings
  target_include_directories(${COMPETITOR} SYSTEM INTERFACE
    "${SOURCE_DIR}"
  )
  target_link_libraries(${COMPETITOR} INTERFACE
    TBB::tbb
  )
  if(${INDEX_BENCH_RETRY_STATS})
    target_compile_definitions(${COMPETITOR} INTERFACE INDEX_BENCH_RETRY_STATS)
  endif()
  if(NOT INDEX_BENCH_SALI_MAX_REBUILD_KEYS MATCHES "^[0-9]+$")
    message(FATAL_ERROR "INDEX_BENCH_SALI_MAX_REBUILD_KEYS must be a non-negative integer.")
  endif()
  if(INDEX_BENCH_SALI_MAX_REBUILD_KEYS GREATER 0)
    target_compile_definitions(${COMPETITOR} INTERFACE
      INDEX_BENCH_SALI_MAX_REBUILD_KEYS=${INDEX_BENCH_SALI_MAX_REBUILD_KEYS}
    )
    message(STATUS "[${COMPETITOR}] Subtrees with more than ${INDEX_BENCH_SALI_MAX_REBUILD_KEYS} keys are never rebuilt.")
  endif()
endif()

#------------------------------------------------------------------------------#
# Register this competitor
#------------------------------------------------------------------------------#

index_bench_add_competitor(
  NAME    ${COMPETITOR}
  LABEL   "cds_ruc::sali"
  HEADER  "${COMPETITOR}/wrapper.hpp"
  CLASS   "::dbgroup::index_bench::SALIWrapper"
  LIBRARY ${ORGANIZATION}::${COMPETITOR}
  TEST_KEYS UInt8  # variable-length keys are not supported
)
