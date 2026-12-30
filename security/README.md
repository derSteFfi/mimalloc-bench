# Security analysis

Run published allocator-security analyses against the same allocator
libraries the benchmark uses. Every outcome is recorded as a
`SEC-ANALYSIS <allocator> <tool>: <outcome>` line.

## Tools

The toolchains are built by optional top-level Makefile targets:
sources unpack under `extern/` (gitignored), build artefacts are
collected into `out/security/` (gitignored). `make security-archeap`
builds ArcHeap (a pinned snapshot with its AFL++ and driver), `make
security-heaphopper` builds the HeapHopper tree (pinned snapshot, venv
with angr, and two source
adaptations). The drivers in this directory only run what is built;
without it they report the allocator as not analyzable. Build
prerequisites: git, wget, build-essential, python3 with venv. The lane
assumes it runs on the host the allocator libraries were built on, so
`AFL_PRELOAD`/`LD_PRELOAD` load them directly.

### ArcHeap (USENIX Security 2020)

Fuzzes API action sequences against an allocator and turns discovered
exploitation events into PoC C code. Works on any preloaded `.so`, so
the libraries in `out/allocs/` plug in as-is.

```
security/run-archeap.sh <alloc|path/to/lib.so> [<budget-seconds>] [-o <outdir>] [-j <instances>]
```

One AFL++ instance runs per core by default: a `-M` master plus `-S`
secondaries with staggered power schedules, synchronized through the
shared output directory. `-j <n>` sets the instance count explicitly.
Stats and crashes are collected across instances
(`fuzzer_stats.<instance>` per instance, `fuzzer_stats` = master).

The published ArcHeap image is ubuntu 16.04 and cannot load current
allocator libraries, so the lane does not use it: `make
security-archeap` snapshots ArcHeap and builds it against pinned
AFL++ (instrumentation via afl-clang-fast, crash semantics owned by
the driver: exploit event = SIGUSR2, validated by DRIVER_CONFIRM
in-driver replays) natively under `extern/archeap/`, and collects the
fuzzer and driver into `out/security/archeap/`. Results land in
`out/results/archeap-<alloc>/` (`summary.txt`,
`fuzzer_stats`, one `poc-*` directory per attempted PoC with the C code
and its validation outcome: preload run vs system-allocator control).

### HeapHopper (USENIX Security 2018)

Bounded model checking of allocator source via symbolic execution.
Needs a per-allocator config with allocator-internal offsets
(`heaphopper-configs/<alloc>.yaml`); without one the allocator is
reported as not analyzable. The toolchain itself is validated:

```
security/run-heaphopper.sh --selftest
security/run-heaphopper.sh <alloc>
```

Upstream's tracer predates angr 9; `make security-heaphopper` snapshots
HeapHopper, creates a venv with angr (>= 10), and applies
`patches/heaphopper.patch`: the mechanical `state.solver.BVV/BVS` ->
`claripy.BVV/BVS` adaptation (with the claripy imports it needs) plus
a `force_load_libs` change so a standalone allocator `.so` is loaded.
The selftest runs
the upstream how2heap fastbin_dup example through gen/trace/poc and
reports the generated PoC count.

The per-allocator path is implemented against the validated config
mechanism: the config names the allocator `.so` plus its chunk-layout
constants, the tracer redirects the harness's malloc/free into it, and
the outcome is classified as `vuln-found` (with compiled PoC counts),
`no-vuln-found`, or `analysis-failed`. The analysis harness is
upstream's fastbin_dup program, so configs are meaningful for
allocators with glibc-style inline chunk metadata; `sys.yaml` (the
host's own glibc) is the worked example - its analysis completes and finds no
vuln state where upstream's libc-2.23 config finds the primitive,
which is the tool correctly reporting the tcache hardening. See
`heaphopper-configs/README.md` for the config requirements and the
known boundary (header-less allocators do not fit the corruption
model).
