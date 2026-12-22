# Distributed under the OSI-approved BSD 3-Clause License.  See accompanying
# file LICENSE.rst or https://cmake.org/licensing for details.

cmake_minimum_required(VERSION ${CMAKE_VERSION}) # this file comes with cmake

# If CMAKE_DISABLE_SOURCE_CHANGES is set to true and the source directory is an
# existing directory in our source tree, calling file(MAKE_DIRECTORY) on it
# would cause a fatal error, even though it would be a no-op.
if(NOT EXISTS "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/cpp-utility-src")
  file(MAKE_DIRECTORY "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/cpp-utility-src")
endif()
file(MAKE_DIRECTORY
  "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/cpp-utility-build"
  "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/cpp-utility-subbuild/cpp-utility-populate-prefix"
  "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/cpp-utility-subbuild/cpp-utility-populate-prefix/tmp"
  "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/cpp-utility-subbuild/cpp-utility-populate-prefix/src/cpp-utility-populate-stamp"
  "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/cpp-utility-subbuild/cpp-utility-populate-prefix/src"
  "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/cpp-utility-subbuild/cpp-utility-populate-prefix/src/cpp-utility-populate-stamp"
)

set(configSubDirs )
foreach(subDir IN LISTS configSubDirs)
    file(MAKE_DIRECTORY "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/cpp-utility-subbuild/cpp-utility-populate-prefix/src/cpp-utility-populate-stamp/${subDir}")
endforeach()
if(cfgdir)
  file(MAKE_DIRECTORY "/home/yonemitsu/index/index-benchmark/build-stats-off/_deps/cpp-utility-subbuild/cpp-utility-populate-prefix/src/cpp-utility-populate-stamp${cfgdir}") # cfgdir has leading slash
endif()
