#!/bin/bash
# record-status.sh <platform> <allocator> <phase> <bench-exit> <bench-tsv>
#
# Adds the CI metadata to the outcome rows bench.sh wrote with --tsv:
#   platform  allocator  test  outcome  seconds  reason  exit  head  run_id
# test=(job) carries the job-level phase (bench|build|infra, or lib when
# bench.sh's availability gate failed - the tsv row then also carries the
# probe-failure reason).
set -u

test $# -eq 5 || { echo "usage: $0 <platform> <allocator> <phase> <bench-exit> <bench-tsv>" >&2; exit 2; }
platform=$1 allocator=$2 phase=$3 bench_exit=$4 tsv=$5
head=${GITHUB_SHA:-local}
run=${GITHUB_RUN_ID:-0}

# bench.sh writes its own (job) row when the availability gate fails
# (phase=lib with the probe-failure reason); synthesize one only if absent
if ! test -f "$tsv" || ! awk -F'\t' '$1 == "(job)" { found = 1 } END { exit (found ? 0 : 1) }' "$tsv"; then
  printf '%s\t%s\t(job)\t%s\t\t\t%s\t%s\t%s\n' \
    "$platform" "$allocator" "$phase" "$bench_exit" "$head" "$run"
fi

test -f "$tsv" || exit 0
awk -F'\t' -v OFS='\t' -v platform="$platform" -v allocator="$allocator" \
    -v bench_exit="$bench_exit" -v head="$head" -v run="$run" \
  '{ print platform, allocator, $1, $3, $4, $5, bench_exit, head, run }' "$tsv"
