#!/bin/bash
# HeapHopper (USENIX Sec 18) driver: bounded model
# checking of allocators via symbolic execution, generating PoC C code
# from discovered paths.
#
# usage: run-heaphopper.sh --selftest
#        run-heaphopper.sh <alloc> [-o <outdir>]
# Runs the toolchain built by `make security-heaphopper`
# Per-allocator analysis
# needs a config in heaphopper-configs/<alloc>.yaml (allocator .so +
# its internal offsets); without one the allocator is reported as not
# analyzable. The analysis harness is upstream's how2heap fastbin_dup
# program; the config decides the allocator.

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SEC="$HERE/../out/security"
HH="$HERE/../extern/heaphopper"
VENV="$SEC/heaphopper-venv"
OUTDIR=""

USAGE="usage: run-heaphopper.sh --selftest | <alloc> [-o <outdir>]"
while [ $# -gt 0 ]; do
  case "$1" in
    -o) OUTDIR="$2"; shift 2;;
    *) ALLOC="${1:-}"; shift;;
  esac
done

if [ ! -x "$VENV/bin/python" ] || [ ! -f "$HH/heaphopper_client.py" ]; then
  echo "SEC-ANALYSIS ${ALLOC:-heaphopper} heaphopper: not analyzable (tools not built - make security-heaphopper)"
  exit 0
fi

PY="$VENV/bin/python"

if [ "${ALLOC:-}" = "--selftest" ]; then
  echo "SEC-ANALYSIS heaphopper: selftest (upstream how2heap fastbin_dup through gen/trace/poc)"
  (
    cd "$HH"
    timeout 300 "$PY" heaphopper_client.py gen -c tests/how2heap_fastbin_dup/analysis.yaml > /dev/null 2>&1
    make -C tests > /dev/null 2>&1
    timeout 1500 taskset -c 0-3 "$PY" heaphopper_client.py trace -c tests/how2heap_fastbin_dup/analysis.yaml -b tests/how2heap_fastbin_dup/fastbin_dup.bin > /dev/null 2>&1
    if [ ! -f tests/how2heap_fastbin_dup/fastbin_dup.bin-result.yaml ]; then
      echo "SEC-ANALYSIS heaphopper: selftest FAILED (no trace result)"
    else
      timeout 300 "$PY" heaphopper_client.py poc -c tests/how2heap_fastbin_dup/analysis.yaml -r tests/how2heap_fastbin_dup/fastbin_dup.bin-result.yaml -d tests/how2heap_fastbin_dup/fastbin_dup.bin-desc.yaml -s tests/how2heap_fastbin_dup/fastbin_dup.c -b tests/how2heap_fastbin_dup/fastbin_dup.bin > /dev/null 2>&1
      N=$(find tests/how2heap_fastbin_dup/pocs -name "*.c" 2>/dev/null | wc -l)
      echo "SEC-ANALYSIS heaphopper: selftest OK (pocs generated: $N)"
    fi
  )
  exit 0
fi

if [ -z "${ALLOC:-}" ]; then
  echo "$USAGE" >&2
  exit 0
fi

CFG="$HERE/heaphopper-configs/$ALLOC.yaml"
if [ ! -f "$CFG" ]; then
  echo "SEC-ANALYSIS $ALLOC heaphopper: not analyzable (no config heaphopper-configs/$ALLOC.yaml)"
  exit 0
fi

LIB="$HERE/../out/allocs/lib$ALLOC.so"
if ! grep -q "allocator: /alloc.so" "$CFG"; then
  LIB=""
elif [ ! -f "$LIB" ]; then
  echo "SEC-ANALYSIS $ALLOC heaphopper: not analyzable (no library at $LIB)"
  exit 0
fi
LIBC=$(ldd /bin/true 2>/dev/null | awk '$3 ~ /libc\.so/{print $3; exit}')
LOADER=$(ldd /bin/true 2>/dev/null | awk '$1 ~ /ld-linux|ld-musl/{print $1; exit}')
if [ -z "$LIBC" ] || [ -z "$LOADER" ] || [ ! -f "$LIBC" ] || [ ! -f "$LOADER" ]; then
  echo "SEC-ANALYSIS $ALLOC heaphopper: not analyzable (host libc/loader not resolved by ldd)"
  exit 0
fi
if ! ldd --version 2>/dev/null | grep -q 'GNU\|GLIBC'; then
  echo "SEC-ANALYSIS $ALLOC heaphopper: not analyzable (sys.yaml models glibc chunk layout; host libc is not glibc)"
  exit 0
fi
if [ -n "$LIB" ]; then
  LIB=$(readlink -f "$LIB")
  sed -e "s|^allocator: /alloc\.so\$|allocator: $LIB|" \
      -e "s|@LIBC@|$LIBC|g" -e "s|@LOADER@|$LOADER|g" \
      "$CFG" > "$HH/tests/target-alloc.yaml"
else
  sed -e "s|@LIBC@|$LIBC|g" -e "s|@LOADER@|$LOADER|g" \
      "$CFG" > "$HH/tests/target-alloc.yaml"
fi

if [ -z "$OUTDIR" ]; then
  OUTDIR="$HERE/../out/results"
fi
RUNDIR="$OUTDIR/heaphopper-$ALLOC"
mkdir -p "$RUNDIR"

echo "SEC-ANALYSIS $ALLOC heaphopper: analysis (harness: upstream fastbin_dup)"
(
  cd "$HH"
  make -C tests > /dev/null 2>&1
  rm -f tests/how2heap_fastbin_dup/fastbin_dup.bin-result.yaml \
        tests/how2heap_fastbin_dup/fastbin_dup.bin-desc.yaml
  timeout 1500 taskset -c 0-3 "$PY" heaphopper_client.py trace -c tests/target-alloc.yaml -b tests/how2heap_fastbin_dup/fastbin_dup.bin > "$RUNDIR/trace.log" 2>&1
  TRC=$?
  if [ "$TRC" != "0" ]; then
    echo "outcome=analysis-failed" > "$RUNDIR/summary.txt"
    echo "trace_rc=$TRC" >> "$RUNDIR/summary.txt"
  elif [ ! -f tests/how2heap_fastbin_dup/fastbin_dup.bin-result.yaml ]; then
    echo "outcome=no-vuln-found" > "$RUNDIR/summary.txt"
  else
    echo "outcome=vuln-found" > "$RUNDIR/summary.txt"
    timeout 300 "$PY" heaphopper_client.py poc -c tests/target-alloc.yaml -r tests/how2heap_fastbin_dup/fastbin_dup.bin-result.yaml -d tests/how2heap_fastbin_dup/fastbin_dup.bin-desc.yaml -s tests/how2heap_fastbin_dup/fastbin_dup.c -b tests/how2heap_fastbin_dup/fastbin_dup.bin > "$RUNDIR/poc.log" 2>&1
    COMPILED=0
    RUNS=""
    for p in $(find tests/how2heap_fastbin_dup -path "*pocs*" -name "*.c" 2>/dev/null | head -5); do
      n=$(basename "$p" .c)
      mkdir -p "$RUNDIR/poc-$n"
      cp "$p" "$RUNDIR/poc-$n/poc.c"
      if gcc -o "$RUNDIR/poc-$n/poc" "$RUNDIR/poc-$n/poc.c" 2> "$RUNDIR/poc-$n/gcc.log"; then
        COMPILED=$((COMPILED + 1))
        timeout 10 "$RUNDIR/poc-$n/poc" > /dev/null 2>&1
        RUNS="$RUNS $n:$?"
      fi
    done
    echo "pocs_compiled=$COMPILED" >> "$RUNDIR/summary.txt"
    echo "poc_run_rcs=$RUNS" >> "$RUNDIR/summary.txt"
  fi
)
if [ ! -f "$RUNDIR/summary.txt" ]; then
  echo "SEC-ANALYSIS $ALLOC heaphopper: no summary produced (tool error)"
  exit 0
fi
OUTCOME=$(sed -n "s/^outcome=//p" "$RUNDIR/summary.txt" | tail -n1)
EXTRA=""
if [ "$OUTCOME" = "vuln-found" ]; then
  EXTRA=" pocs_compiled=$(sed -n "s/^pocs_compiled=//p" "$RUNDIR/summary.txt")"
fi
echo "SEC-ANALYSIS $ALLOC heaphopper: $OUTCOME$EXTRA (results in $RUNDIR)"
exit 0
