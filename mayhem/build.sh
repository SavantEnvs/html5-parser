#!/usr/bin/env bash
# mayhem/build.sh — build html5-parser's fuzz harnesses and the functional oracle.
#
# Upstream ships as a Python extension (setup.py); the C core (gumbo/*.c + src/as-libxml.c) has no
# configure step and no generated sources, so it is compiled directly here. The Python glue
# (src/python-wrapper.c, src/as-python-tree.c) needs Python.h and is not part of any target.
#   1) the project sources with $SANITIZER_FLAGS $DEBUG_FLAGS  -> mayhem/out/fuzz/*.o
#   2) each harness linked twice: libFuzzer (/mayhem/<t>) and standalone (/mayhem/<t>-standalone)
#   3) the oracle with normal flags                            -> mayhem/out/oracle/html5_oracle
#   4) upstream's Python extension via its own setup.py, normal flags -> mayhem/out/py/lib
#      (what mayhem/test.sh runs upstream's run_tests.py against)
# Idempotent (objects are rebuilt every run) and offline (libxml2, python3-dev, lxml, bs4 from apt).
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${STANDALONE_FUZZ_MAIN:=/opt/mayhem/StandaloneFuzzTargetMain.c}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "${SRC:-/mayhem}"
SRCDIR=$PWD
OUT=$SRCDIR/mayhem/out          # gitignored (mayhem/.gitignore)
XML_CFLAGS=$(pkg-config --cflags libxml-2.0)
XML_LIBS=$(pkg-config --libs libxml-2.0)
LIB_SRCS="gumbo/*.c src/as-libxml.c"
STD="-std=c99 -D_GNU_SOURCE"

compile_all() {   # <objdir> <flags...>
    local dir=$1; shift
    rm -rf "$dir"; mkdir -p "$dir"
    local s
    for s in $LIB_SRCS; do
        echo "$CC $* -c $s"
        $CC $STD "$@" $XML_CFLAGS -c "$s" -o "$dir/$(basename "${s%.c}").o" &
        while [ "$(jobs -rp | wc -l)" -ge "$MAYHEM_JOBS" ]; do wait -n; done
    done
    wait
}

# 1) sanitized + DWARF-3 project objects
# SanCov on the project code itself (the base SANITIZER_FLAGS carry no coverage flags), always on.
COV_FLAGS=-fsanitize=fuzzer-no-link
compile_all "$OUT/fuzz" -O1 $SANITIZER_FLAGS $COV_FLAGS $DEBUG_FLAGS
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c mayhem/lsan_off.cc -o "$OUT/lsan_off.o"
FUZZ_OBJS=$(ls "$OUT"/fuzz/*.o)

# 2) harnesses
for t in fuzz_parse fuzz_fragment fuzz_gumbo; do
    $CC $STD -O1 $SANITIZER_FLAGS $COV_FLAGS $DEBUG_FLAGS $XML_CFLAGS -c "mayhem/harnesses/$t.c" -o "$OUT/$t.o"
    $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$OUT/$t.o" $FUZZ_OBJS "$OUT/lsan_off.o" \
        $XML_LIBS -lm -o "$SRCDIR/$t"
    $CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$OUT/standalone_main.o"
    $CXX $SANITIZER_FLAGS $DEBUG_FLAGS "$OUT/standalone_main.o" "$OUT/$t.o" $FUZZ_OBJS "$OUT/lsan_off.o" \
        $XML_LIBS -lm -o "$SRCDIR/$t-standalone"
done

# 3) functional oracle, normal flags (as upstream's release build: -O3, NDEBUG)
compile_all "$OUT/oracle" -O2 -DNDEBUG $COVERAGE_FLAGS
$CC $STD -O2 -DNDEBUG $COVERAGE_FLAGS $XML_CFLAGS mayhem/oracle/html5_oracle.c "$OUT"/oracle/*.o \
    $XML_LIBS -lm $COVERAGE_FLAGS -o "$OUT/oracle/html5_oracle"

# 4) upstream's extension (src/html5_parser + html_parser.so), built out of tree so the source stays clean
rm -rf "$OUT/py"
env -u CFLAGS -u CXXFLAGS -u LDFLAGS CFLAGS="$COVERAGE_FLAGS" LDFLAGS="$COVERAGE_FLAGS" \
    python3 setup.py build --build-base "$OUT/py/build" --build-lib "$OUT/py/lib" \
        --build-temp "$OUT/py/tmp" --force
ls -l "$OUT"/py/lib/html5_parser/html_parser*.so

ls -l "$SRCDIR"/fuzz_parse "$SRCDIR"/fuzz_fragment "$SRCDIR"/fuzz_gumbo "$OUT/oracle/html5_oracle"
