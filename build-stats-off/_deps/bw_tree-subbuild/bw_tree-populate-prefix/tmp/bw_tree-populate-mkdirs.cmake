# Distributed under the OSI-approved BSD 3-Clause License.  See accompanying
# file LICENSE.rst or https://cmake.org/licensing for details.

cmake_minimum_required(VERSION ${CMAKE_VERSION}) # this file comes with cmake

# If CMAKE_DISABLE_SOURCE_CHANGES is set to true and the source directory is an
# existing directory in our source tree, calling file(MAKE_DIRECTORY) on it
# would cause a fatal error, even though it would be a no-op.
if(NOT EXISTS "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/bw_tree-src")
  file(MAKE_DIRECTORY "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/bw_tree-src")
endif()
file(MAKE_DIRECTORY
  "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/bw_tree-build"
  "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/bw_tree-subbuild/bw_tree-populate-prefix"
  "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/bw_tree-subbuild/bw_tree-populate-prefix/tmp"
  "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/bw_tree-subbuild/bw_tree-populate-prefix/src/bw_tree-populate-stamp"
  "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/bw_tree-subbuild/bw_tree-populate-prefix/src"
  "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/bw_tree-subbuild/bw_tree-populate-prefix/src/bw_tree-populate-stamp"
)

set(configSubDirs )
foreach(subDir IN LISTS configSubDirs)
    file(MAKE_DIRECTORY "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/bw_tree-subbuild/bw_tree-populate-prefix/src/bw_tree-populate-stamp/${subDir}")
endforeach()
if(cfgdir)
  file(MAKE_DIRECTORY "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/bw_tree-subbuild/bw_tree-populate-prefix/src/bw_tree-populate-stamp${cfgdir}") # cfgdir has leading slash
endif()
