#!/bin/bash
# ArcHeap (USENIX Sec 20) driver: fuzzes API action
# sequences against an allocator library and turns crashes into PoC C
# code validated under plain LD_PRELOAD.
#
# usage: run-archeap.sh <alloc|path/to/lib.so> [<budget-seconds>] [-o <outdir>]
#   <alloc>  an allocator name with out/allocs/lib<alloc>.so, or a .so path
#   budget   afl-fuzz budget per run (default 300s)
# Runs the toolchain built by `make security-archeap`
# DRIVER_CONFIRM sets the replay count for exploit confirmation
# (default 16); DRIVER_CONFIRM= disables it.

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
ARC="$HERE/../out/security/archeap"
BUDGET=300
OUTDIR=""
ALLOC=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) OUTDIR="$2"; shift 2;;
    *) if [ -z "$ALLOC" ]; then ALLOC="$1"; else BUDGET="$1"; fi; shift;;
  esac
done
if [ -z "$ALLOC" ]; then
  echo "usage: run-archeap.sh <alloc|path/to/lib.so> [<budget-seconds>] [-o <outdir>]" >&2
  exit 0
fi

LIB="$ALLOC"
if [ ! -f "$LIB" ]; then
  CAND="$HERE/../out/allocs/lib$ALLOC.so"
  if [ -f "$CAND" ]; then LIB="$CAND"; fi
fi
if [ "$ALLOC" = "sys" ]; then
  LIB=""; ALLOC_BASE="sys"
fi
if [ -n "$LIB" ] && [ ! -f "$LIB" ]; then
  echo "SEC-ANALYSIS $ALLOC archeap: not analyzable (no library at $ALLOC or out/allocs/lib$ALLOC.so)"
  exit 0
fi
if [ -n "$LIB" ]; then
  LIB=$(readlink -f "$LIB")
  ALLOC_BASE=$(basename "$LIB" .so | sed 's/^lib//')
fi

if [ ! -x "$ARC/tool/AFLplusplus/afl-fuzz" ] || [ ! -x "$ARC/driver/driver-fuzz" ]; then
  echo "SEC-ANALYSIS ${ALLOC_BASE:-$ALLOC} archeap: not analyzable (tools not built - make security-archeap)"
  exit 0
fi

if [ -z "$OUTDIR" ]; then
  OUTDIR="$HERE/../out/results"
fi
RUNDIR="$OUTDIR/archeap-$ALLOC_BASE"
mkdir -p "$RUNDIR"

echo "SEC-ANALYSIS $ALLOC_BASE archeap: fuzzing (budget ${BUDGET}s)"
WORK="$RUNDIR/.work"
rm -rf "$WORK"
mkdir -p "$WORK/in" && echo AAAA > "$WORK/in/seed"
export AFL_SKIP_CPUFREQ=1 AFL_I_DONT_CARE_ABOUT_MISSING_CRASHES=1 AFL_NO_UI=1
if [ -n "$LIB" ]; then
  export AFL_PRELOAD="$LIB"
fi
cd "$ARC"
DRIVER_CONFIRM="${DRIVER_CONFIRM-16}" timeout $((BUDGET + 30)) taskset -c 0-3 ./tool/AFLplusplus/afl-fuzz -m none -t 2000 -i "$WORK/in" -o "$WORK/out" ./driver/driver-fuzz @@ > /dev/null 2>&1
CRASHES=$(ls "$WORK"/out/default/crashes/id:* 2>/dev/null | wc -l)
cp "$WORK/out/default/fuzzer_stats" "$RUNDIR/fuzzer_stats" 2>/dev/null
echo "crashes=$CRASHES" > "$RUNDIR/summary.txt"
VALID=0
COMPILED=0
for c in $(ls "$WORK"/out/default/crashes/id:* 2>/dev/null | head -5); do
  n=$(basename "$c" | tr ":," "__")
  mkdir -p "$RUNDIR/poc-$n"
  timeout 30 ./driver/driver-fuzz "$c" > "$RUNDIR/poc-$n/poc.c" 2>&1
  if [ ! -s "$RUNDIR/poc-$n/poc.c" ]; then
    echo "poc generation timed out or empty" > "$RUNDIR/poc-$n/validate.txt"
    continue
  fi
  if gcc -o "$RUNDIR/poc-$n/poc" "$RUNDIR/poc-$n/poc.c" 2> "$RUNDIR/poc-$n/gcc.log"; then
    COMPILED=$((COMPILED + 1))
    if [ -n "$LIB" ]; then
      LD_PRELOAD="$LIB" timeout 10 "$RUNDIR/poc-$n/poc" > /dev/null 2>&1
      pre="$?"
    else
      timeout 10 "$RUNDIR/poc-$n/poc" > /dev/null 2>&1
      pre="$?"
    fi
    timeout 10 "$RUNDIR/poc-$n/poc" > /dev/null 2>&1
    sysrc="$?"
    echo "preload_rc=$pre sys_rc=$sysrc" > "$RUNDIR/poc-$n/validate.txt"
    if [ "$pre" -gt 128 ] || [ "$pre" -ge 124 ]; then
      VALID=$((VALID + 1))
    fi
  else
    echo "compile failed" > "$RUNDIR/poc-$n/validate.txt"
  fi
done
rm -rf "$WORK"
echo "pocs_compiled=$COMPILED" >> "$RUNDIR/summary.txt"
echo "pocs_valid=$VALID" >> "$RUNDIR/summary.txt"
echo "SEC-ANALYSIS $ALLOC_BASE archeap: crashes=${CRASHES:-0} pocs_compiled=${COMPILED} pocs_valid=${VALID} (budget ${BUDGET}s, results in $RUNDIR)"
exit 0
