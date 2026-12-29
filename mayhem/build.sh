#!/usr/bin/env bash
# Builds 3dstool (upstream's CMake build, reproduced directly: all src/*.cpp + the bundled
# capstone ARM sources) twice: sanitized objects for the fuzz harnesses and the project's NORMAL
# flags for the CLI that mayhem/test.sh drives. libssl/libcurl come from apt (see the Dockerfile).
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
# SanCov instrumentation of the fuzzed code (libFuzzer only counts edges in objects compiled with it)
: "${SANCOV_FLAGS=-fsanitize=fuzzer-no-link}"
export SANCOV_FLAGS SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS
: "${SRC:=/mayhem}"
cd "$SRC"

CAP=dep/src/capstone-3.0.5
DEFS=(-D_3DSTOOL_VERSION=\"1.2.6\" -D_FILE_OFFSET_BITS=64 -DCURL_STATICLIB -DCAPSTONE_USE_SYS_DYN_MEM -DCAPSTONE_HAS_ARM)
CXXSTD="-std=c++11 -Wno-multichar -Wno-shift-overflow -Wno-unused-result"
LIBS="-lcurl -lssl -lcrypto -lpthread -ldl"
CSRC="$CAP/cs.c $CAP/MCInst.c $CAP/MCInstrDesc.c $CAP/MCRegisterInfo.c $CAP/SStream.c $CAP/utils.c $(ls $CAP/arch/ARM/*.c)"

# compile_all <outdir> <cflags> <main-define> : objects for every source into <outdir>
compile_all() {
  local out="$1" flags="$2" maindef="$3" f
  mkdir -p "$out"
  for f in src/*.cpp; do
    while [ "$(jobs -rp | wc -l)" -ge "$MAYHEM_JOBS" ]; do wait -n; done
    $CXX $flags $CXXSTD "${DEFS[@]}" $maindef -I$CAP/include -c "$f" -o "$out/$(basename "$f").o" &
  done
  for f in $CSRC; do
    while [ "$(jobs -rp | wc -l)" -ge "$MAYHEM_JOBS" ]; do wait -n; done
    $CC $flags "${DEFS[@]}" -I$CAP/include -I$CAP -c "$f" -o "$out/cap_$(basename "$f").o" &
  done
  wait
}

# 1) Test/oracle build: project's normal flags, the real CLI (-DSDW_MAIN).
compile_all build/test "-O2 $COVERAGE_FLAGS" "-DSDW_MAIN"
$CXX -O2 $COVERAGE_FLAGS build/test/*.o -o build/3dstool $LIBS

touch build/ignore_3dstool.txt

# 2) Sanitized project objects, no main() (harnesses provide the entry point).
# Without SDW_MAIN, utility.h maps UMain to main; rename it so the harness can call it.
compile_all build/san "-O1 $SANITIZER_FLAGS $DEBUG_FLAGS $SANCOV_FLAGS" "-Dmain=tool_main"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o build/standalone_main.o
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c mayhem/lsan_off.cc -o build/lsan_off.o

for h in fuzz_3dstool fuzz_decompress fuzz_patch; do
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $CXXSTD $SANCOV_FLAGS "${DEFS[@]}" -Isrc -c mayhem/$h.cc -o build/$h.o
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE build/$h.o build/san/*.o build/lsan_off.o $LIBS -o /mayhem/$h
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS build/$h.o build/san/*.o build/lsan_off.o build/standalone_main.o $LIBS -o /mayhem/$h-standalone
done
