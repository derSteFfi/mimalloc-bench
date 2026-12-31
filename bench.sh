#!/bin/bash
# Copyright 2018-2024, Microsoft Research, Daan Leijen, Julien Voisin, Matthew Parkinson


# --------------------------------------------------------------------
# Allocators and tests
# --------------------------------------------------------------------

readonly alloc_all="sys dh ff fg gd hd hm hml iso je kp lf lp lt mi mi-dbg mi-sec mi2 mi2-dbg mi2-sec mi3 mi3-dbg mi3-sec mng mesh nomesh pa rmalloc rp s sc scudo sg sm sn sn-sec tbb tc tcg yal"
readonly alloc_secure="dh ff gd hm hml iso mi-sec mi2-sec mi3-sec mng scudo sg sn-sec sg"
alloc_run=""           # allocators to run (expanded by command line options)
alloc_libs="sys="      # mapping from allocator to its .so as "<allocator>=<sofile> ..."

readonly tests_all1="cfrac espresso barnes redis larson larson-sized mstress rptest gs lua"
readonly tests_all2="alloc-test sh6bench sh8bench xmalloc-test cscratch glibc-simple glibc-thread rocksdb"
readonly tests_all3="lean linux malloc-large mleak rbstress cthrash"
readonly tests_all4="lean-mathlib z3 security"

readonly tests_all="$tests_all1 $tests_all2 $tests_all3 $tests_all4"
readonly tests_allt="$tests_all1 $tests_all2 $tests_all3"  # run with 'allt' command option

readonly tests_category_conf="conf"
readonly tests_category_corr="xmalloc-test mleak alloc-test"
readonly tests_category_synth="larson larson-sized mstress rptest malloc-large sh6bench sh8bench cscratch cthrash rbstress glibc-simple glibc-thread"
readonly tests_category_workloads="cfrac espresso barnes lean lua linux redis rocksdb z3"
readonly tests_category_security="security"

tests_run=""
alloc_requested=""
tests_exclude=""
readonly tests_exclude_macos="sh6bench sh8bench redis"

# Excluded (allocator, test) pairs, one functional line per pair:
#   <allocator> <test>
# Comment lines above an entry say why. Exclusions apply wherever
# bench.sh runs (CI, ci-local rows, local runs); set
# BENCH_RUN_EXCLUDED=1 to run excluded pairs anyway.
readonly tests_exclude_pairs="\
# larson and larson-sized (same source) respawn workers from dying
# threads, and guarder hands out the just-freed slot (with its custom
# stack) while the dying thread's glibc epilogue still runs there; the
# newborn then crashes. Rare at larson's respawn interval and
# load-dependent (one CI occurrence so far).
gd larsonN-sized
gd larsonN

# yal: rbstressN trips a yalloc threading race: free of an unmapped
# mmap region (yal/region.h:140 reports: not mapped) under 4-thread
# churn; ~1 in 7 runs (fork CI 49840399466, reproduced locally).
# The pin d0776466 is the dormant upstream tip - no fix to bump to.
yal rbstressN

# ff: xmalloc-testN and sh8benchN abort intermittently under ff
# (workflow reduction since 924052d).
ff sh8benchN
ff xmalloc-testN

"

# --------------------------------------------------------------------
# Environment
# --------------------------------------------------------------------

verbose="no"
ldpreload="LD_PRELOAD"
timecmd="$(type -P time)"  # the shell builtin doesn't have all the options we need
timeout_cmd="$(type -P timeout gtimeout 2>/dev/null | head -1)"  # on macos: brew install coreutils
sedcmd=sed
darwin=""
extso=".so"
procs=8
repeats=1          # repeats of all tests
test_repeats=1     # repeats per test
sleep=0            # mini sleeps between tests seem to improve stability
run_limit=0        # time limit per run in seconds (0 = unlimited)
error=0            # binary marker for errors during the run
failed_runs=""     # accumulated failed runs
tsvfile=""         # outcome record file (set by --tsv=<file>; empty = no record)
case "$OSTYPE" in
  darwin*) 
    darwin="1"
    timecmd=gtime  # use brew install gnu-time
    extso=".dylib"
    ldpreload="DYLD_INSERT_LIBRARIES"
    libc=`clang --version | head -n 1`
    procs=`sysctl -n hw.physicalcpu`
    sedcmd=gsed;;
  *)
    libc=`ldd --version 2>&1 | head -n 1` || true
    libc="${libc#ldd }"
    if command -v nproc > /dev/null; then 
      procs=`nproc`
    fi;;
esac


# --------------------------------------------------------------------
# Locate the checkout: bench.sh lives at the repo root; every path is
# anchored there
# --------------------------------------------------------------------

readonly repodir=`cd "$(dirname "$0")" && pwd`
readonly outdir="$repodir/out"
readonly curdir="$outdir/bench"
readonly localdevdir="$repodir/extern"
readonly benchdir="$repodir/bench"
readonly allocsdir="$outdir/allocs"
if ! test -d "$curdir"; then
  echo "error: no run payload at $curdir - run make first"
  exit 1
fi
cd "$curdir"


# --------------------------------------------------------------------
# The allocator library paths
# --------------------------------------------------------------------
function alloc_lib_add {  # <allocator> <variable> <librarypath>
  alloc_libs="$1=$2 $alloc_libs"
}

readonly lib_tbb_dir="$allocsdir"   # the tbb proxy needs libtbbmalloc from the same dir


alloc_lib_add "dh"     "$allocsdir/libdh$extso"
alloc_lib_add "ff"     "$allocsdir/libff$extso"
alloc_lib_add "fg"     "$allocsdir/libfg$extso"
alloc_lib_add "gd"     "$allocsdir/libgd$extso"
alloc_lib_add "hd"     "$allocsdir/libhd$extso"
alloc_lib_add "hm"     "$allocsdir/libhm$extso"
alloc_lib_add "hml"    "$allocsdir/libhml$extso"
alloc_lib_add "iso"    "$allocsdir/libiso$extso"
alloc_lib_add "je"     "$allocsdir/libje$extso"
alloc_lib_add "lf"     "$allocsdir/liblf$extso"
alloc_lib_add "lp"     "$allocsdir/liblp$extso"
alloc_lib_add "lt"     "$allocsdir/liblt$extso"
alloc_lib_add "mesh"   "$allocsdir/libmesh$extso"
alloc_lib_add "mng"    "$allocsdir/libmng$extso"
alloc_lib_add "nomesh" "$allocsdir/libnomesh$extso"
alloc_lib_add "pa"     "$allocsdir/libpa$extso"
alloc_lib_add "kp"     "$allocsdir/libkp$extso"
alloc_lib_add "rp"     "$allocsdir/librp$extso"
alloc_lib_add "sc"     "$allocsdir/libsc$extso"
alloc_lib_add "scudo"  "$allocsdir/libscudo$extso"
alloc_lib_add "sg"     "$allocsdir/libsg$extso"
alloc_lib_add "sm"     "$allocsdir/libsm$extso"
alloc_lib_add "sn"     "$allocsdir/libsn$extso"
alloc_lib_add "s"      "$allocsdir/libs$extso"
alloc_lib_add "sn-sec" "$allocsdir/libsn-sec$extso"
alloc_lib_add "tbb"    "$allocsdir/libtbb$extso"
alloc_lib_add "tc"     "$allocsdir/libtc$extso"
alloc_lib_add "tcg"    "$allocsdir/libtcg$extso"
alloc_lib_add "yal"    "$allocsdir/libyal$extso"
alloc_lib_add "rmalloc" "$allocsdir/librmalloc$extso"

alloc_lib_add "mi"     "$allocsdir/libmi$extso"
alloc_lib_add "mi-sec" "$allocsdir/libmi-sec$extso"
alloc_lib_add "mi-dbg" "$allocsdir/libmi-dbg$extso"
alloc_lib_add "mi2"     "$allocsdir/libmi2$extso"
alloc_lib_add "mi2-sec" "$allocsdir/libmi2-sec$extso"
alloc_lib_add "mi2-dbg" "$allocsdir/libmi2-dbg$extso"
alloc_lib_add "mi3"     "$allocsdir/libmi3$extso"
alloc_lib_add "mi3-sec" "$allocsdir/libmi3-sec$extso"
alloc_lib_add "mi3-dbg" "$allocsdir/libmi3-dbg$extso"

if test "$use_packages" = "1"; then
  if test -f "/usr/lib/libtcmalloc$extso"; then
    alloc_lib_add "tc"  "/usr/lib/libtcmalloc$extso"
  fi
  if test -f "/usr/lib/libtbbmalloc_proxy$extso"; then
    alloc_lib_add "tbb" "/usr/lib/libtbbmalloc_proxy$extso"
  fi
  if test -f "/usr/lib/x86_64-linux-gnu/libtcmalloc$extso"; then
    alloc_lib_add "tc" "/usr/lib/x86_64-linux-gnu/libtcmalloc$extso"
  fi
  if test -f "/usr/lib/x86_64-linux-gnu/libtbbmalloc_proxy$extso"; then
    alloc_lib_add "tbb" "/usr/lib/x86_64-linux-gnu/libtbbmalloc_proxy$extso"
  fi
fi

readonly luadir="$curdir/lua-src"
readonly leandir="$curdir"
readonly leansrcdir="$curdir/lean-src"
readonly leanmldir="$localdevdir/mathlib"
readonly redis_dir="$curdir"
readonly pdfdoc="$curdir/large.pdf"
readonly rocksdb_dir="$curdir"
readonly linux_dir="$curdir/linux-src"

# --------------------------------------------------------------------
# Helper functions
# --------------------------------------------------------------------

function warning { # <message> 
  echo ""
  echo "warning: $1"
  echo ""
}

function contains {  # <string> <substring>   does string contain substring?
  for s in $1; do
    if test "$s" = "$2"; then
      return 0
    fi
  done
  return 1
}

function get_so_path () { # <alloc> : name of alloc to look up in alloc_libs
  for entry in $alloc_libs; do
    entry_name="${entry%=*}"
    entry_lib="${entry#*=}"
    if test "$entry_name" = "$1"; then
      echo "$entry_lib" | cut -d: -f1
    fi
  done
}

function alloc_is_installed { # <path> <name> :verify the allocator library runs
  if [ ! -f "$1" ]; then
    alloc_fail_reason "$2" "the library file is missing: $1"
    return 1
  fi
  # macos ignores a broken DYLD_INSERT_LIBRARIES silently and has no /proc
  if test -n "$darwin"; then
    return 0
  fi
  local wrap="" status=0 sig=0 signame="" reason=""
  test -n "$timeout_cmd" && wrap="$timeout_cmd -k 10s 10s"
  err=$($wrap env LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$lib_tbb_dir" LD_PRELOAD="$1" sh -c "grep -qF \"${1##*/}\" /proc/self/maps" 2>&1 >/dev/null)
  status=$?
  if [ "$status" -ne 0 ]; then
    echo "failed to LD_PRELOAD a selected allocator: $1"
    test -n "$err" && echo "$err"
    if test "$status" -gt 128; then
      sig=$((status - 128))
      signame=$(kill -l "$sig" 2>/dev/null)
      case "$signame" in
        ''|*[!A-Za-z]*) signame="";;
        SIG*) ;;
        ?*) signame="SIG$signame";;
      esac
    fi
    if test -n "$signame"; then
      echo "  the probe process was killed by $signame, status $status, while the library was loaded:"
      case "$signame" in
        SIGABRT) echo "    the library's init aborted itself";;
        SIGKILL) echo "    usually the kernel's oom killer, a memory limit or a sandbox - check dmesg";;
        SIGSEGV) echo "    the library's init crashed";;
      esac
      reason="killed by $signame while loading"
      test -n "$err" && echo "$err" | sed 's/^/    /'
    elif [ "$status" -eq 124 ]; then
      echo "  the probe hung while the library was loaded and was terminated, status $status"
      reason="hung while loading"
      test -n "$err" && echo "$err" | sed 's/^/    /'
    elif test -n "$err"; then
      echo "  the probe run reported:"
      echo "$err" | sed 's/^/    /'
      reason="the loader rejected the library"
    else
      echo "  the probe found no loader error and the library did not show up in /proc/self/maps:"
      if ! test -r /proc/self/maps; then
        echo "    /proc/self/maps is not readable - the probe cannot verify the load"
        reason="/proc/self/maps is not readable"
      else
        err=$($wrap env LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$lib_tbb_dir" LD_PRELOAD="$1" /bin/true 2>&1)
        status=$?
        if [ "$status" -eq 0 ]; then
          echo "    a plain LD_PRELOAD of the library succeeds - the maps check is what failed"
          reason="the load check failed although the library preloads"
        else
          echo "    a plain LD_PRELOAD of the library fails as well (status $status):"
          test -n "$err" && echo "$err" | sed 's/^/      /'
          reason="the loader rejected the library"
        fi
      fi
    fi
    alloc_fail_reason "$2" "$reason"
    return 1
  fi
  # the load probe passes; now verify the library actually interposes
  # malloc and free: it can map cleanly while exporting neither, and
  # every allocation then silently goes to libc
  if test ! -x "$outdir/probe/interpose-probe"; then
    mkdir -p "$outdir/probe"
    if ! cc -O2 -fno-plt -Wl,-z,now -o "$outdir/probe/interpose-probe" "$benchdir/interpose-probe.c" -ldl; then
      echo "  the interposition probe could not be built - cannot verify that $1 interposes malloc/free"
      alloc_fail_reason "$2" "the interposition probe could not be built"
      return 1
    fi
  fi
  err=$($wrap env LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$lib_tbb_dir" LD_PRELOAD="$1" "$outdir/probe/interpose-probe" "$1" 2>&1 >/dev/null)
  if [ "$?" -ne 0 ]; then
    echo "the allocator library does not interpose malloc/free: $1"
    test -n "$err" && echo "  $err"
    alloc_fail_reason "$2" "does not interpose malloc/free"
    return 1
  fi
  return 0
}

function alloc_fail_reason {  # <allocator> <reason>  :report an allocator requested but not available
  echo "error: allocator '$1' requested but not available:"
  echo "  $2"
  tsv_record "(job)" "$1" lib "" "lib$1.so: $2"
}

function tsv_record {  # <test> <alloc> <outcome> <seconds> <reason>  :append one outcome row when --tsv is active
  if test -n "$tsvfile"; then
    printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$tsvfile"
  fi
}

function list_installed {  # print all allocators whose library exists
                           # (only a file check here; the LD_PRELOAD probe in
                           # alloc_is_installed would be too slow for --help)
  printf "  %-9s %s\n" "sys:" "$libc"
  for alloc in $alloc_all; do
    if test "$alloc" != "sys"; then
      lib=$(get_so_path "$alloc")
      if test -n "$lib" -a -f "$lib"; then
        printf "  %-9s %s\n" "$alloc:" "${lib#$curdir/../}"
      fi
    fi
  done
}

function alloc_run_add {  # <allocator>   :add to runnable
  if test "$1" = "sys"; then
    alloc_run="$alloc_run $1"
    return
  fi
  if alloc_is_installed $(get_so_path "$1") "$1"; then
    alloc_run="$alloc_run $1"
  fi
}

function alloc_requested_add_remove { # <allocator> <add?>   :maintain the selection list
  if test "$2" = "1"; then
    if ! contains "$alloc_requested" "$1"; then
      alloc_requested="$alloc_requested $1"
    fi
  else
    alloc_requested_old="$alloc_requested"
    alloc_requested=""
    for s in $alloc_requested_old; do
      if [ "$s" != "$1" ]; then
        alloc_requested="$alloc_requested $s"
      fi
    done
  fi
}

alloc_lib=""
function alloc_lib_set {  # <allocator>
  for entry in $alloc_libs; do
    entry_name="${entry%=*}"
    entry_lib="${entry#*=}"
    if [ "$entry_name" = "$1" ]; then
      alloc_lib="$entry_lib"
      return 0
    fi
  done
  warning "cannot set library path for allocator $1"
  alloc_lib="lib$1.so"
}

function tests_run_add {  # <tests>   :add to runnable tests
  tests_run="$tests_run $1"
}

function tests_run_remove {   # <test>  :remove from runnable tests
  tests_run_old="$tests_run"
  tests_run=""
  for tst in $tests_run_old; do
    if [ "$tst" != "$1" ]; then
      tests_run_add "$tst"
    fi
  done
}

function pair_excluded {  # <allocator> <test>  :true when the pair is in tests_exclude_pairs (test = the recorded row name: larsonN, rbstressN, ...)
  local alloc tst rest
  while read -r alloc tst rest; do
    case "$alloc" in ''|\#*) continue;; esac   # blanks and comment lines
    if [ "$alloc" = "$1" ] && [ "$tst" = "$2" ]; then
      return 0
    fi
  done <<< "$tests_exclude_pairs"
  return 1
}

function tests_run_add_remove { # <test> <add?> 
  if test "$2" = "1"; then
    tests_run_add "$1"
  else
    tests_run_remove "$1"
  fi
}

function read_external_allocators_from_file { # file
  REGEXP="^([^ ]+) +(.+)$"

  while read -r LINE; do
    if [[ $LINE =~ $REGEXP ]]; then
      echo Adding external allocator: $LINE
      alloc_lib_add ${BASH_REMATCH[1]} ${BASH_REMATCH[2]}
      alloc_requested_add_remove ${BASH_REMATCH[1]} 1
    else
      echo "Invalid line in external allocators file: $LINE"
    fi
  done < $1
}

if test "$darwin" = "1"; then
  # remove tests that don't run on darwin
  tests_exclude="$tests_exclude $tests_exclude_macos"
fi


# --------------------------------------------------------------------
# Parse command line
# --------------------------------------------------------------------

while : ; do
  # set flag and flag_arg
  flag="$1"
  case "$flag" in
    *=*)  flag_arg="${flag#*=}"
          flag="${flag%=*}=";;
    no-*) flag_arg="0"
          flag="${flag#no-}";;
    none) flag_arg="0" ;;
    *)    flag_arg="1" ;;
  esac
  case "$flag_arg" in
    yes|on|true)  flag_arg="1";;
    no|off|false) flag_arg="0";;
  esac

  if contains "$alloc_all" "$flag"; then
    alloc_requested_add_remove "$flag" "$flag_arg"
  else
    if contains "$tests_all" "$flag"; then
      tests_run_add_remove "$flag" "$flag_arg"
    else
      case "$flag" in
        "") break;;
        alla)
            # use all installed allocators
            for alloc in $alloc_all; do
              alloc_requested_add_remove "$alloc" "$flag_arg"
            done;;
        allsa)
            # use all "secure" installed allocators
            for alloc in $alloc_secure; do 
              alloc_requested_add_remove "$alloc" "$flag_arg"
            done;;
        allt)
            for tst in $tests_allt; do
              tests_run_add_remove "$tst" "$flag_arg"
            done;;
        conf|corr|synth|workloads)
            cat_name="tests_category_$flag"
            for tst in ${!cat_name}; do
              tests_run_add_remove "$tst" "$flag_arg"
            done;;
        glibc)
            tests_run_add_remove "glibc-simple" "$flag_arg"
            tests_run_add_remove "glibc-thread" "$flag_arg";;
        --external=*)
            read_external_allocators_from_file "$flag_arg";;
        -j=*|--procs=*)
            procs="$flag_arg";;
        -r=*)
            repeats="$flag_arg";;
        -n=*)
            test_repeats="$flag_arg";;
        -s=*|--sleep=*)
            sleep="$flag_arg";;
        -T=*|--timeout=*)
            run_limit="$flag_arg";;
        --tsv=*)
            tsvfile="$flag_arg";;
        -v|--verbose)
            verbose="yes";;
        -h|--help|-\?|help|\?)
            echo "./bench [options]"
            echo ""
            echo "options:"
            echo "  -h, --help                   show this help"  
            echo "  -v, --verbose                be verbose (=$verbose)"
            echo "  -j=<n>, --procs=<n>          concurrency level (=$procs)"
            echo "  -r=<n>                       number of repeats of the full suite (=$repeats)"
            echo "  -n=<n>                       number of repeats of each individual test (=$test_repeats)"
            echo "  -s=<n>, --sleep=<n>          seconds of sleep between each test (=$sleep)"
            echo "  -T=<n>, --timeout=<n>        time limit per run in seconds; on expiry the run's whole process group is killed and the run counts as failed (=$run_limit)"
            echo "  --tsv=<file>                 write one machine-readable outcome row per test to <file>: test, alloc, outcome (ok|fail|timeout|skip), seconds, reason"
            echo "  --external=<file>            read external allocators from <file>, one per line, in the format <name> <path>"
            echo ""
            echo "  allt                         run all tests"
            echo "  alla                         run all allocators"
            echo "  allsa                        run all \"secure\" allocators"
            echo "  no-<test|allocator>          do not run specific <test> or <allocator>"
            echo ""
            echo "test categories:"
            echo "  conf                         run the conformance suite"
            echo "  corr                         run the correctness tests"
            echo "  synth                        run the synthetic benchmark tests"
            echo "  workloads                    run the real-world workload tests"
            echo ""
            echo "allocators:"
            echo "  dh                           use dieharder"
            echo "  mi-dbg                       use debug version of mimalloc"
            echo "  mi2-dbg                      use debug version of mimalloc2"
            echo "  mi3-dbg                      use debug version of mimalloc3"
            echo "  ff                           use ffmalloc"
            echo "  fg                           use freeguard"
            echo "  gd                           use guarder"
            echo "  hd                           use hoard"
            echo "  hm                           use hardened_malloc"
            echo "  hml                          use hardened_malloc light"
            echo "  iso                          use isoalloc"
            echo "  je                           use jemalloc"
            echo "  lp                           use libpas"
            echo "  lf                           use lockfree-malloc"
            echo "  mesh                         use mesh"
            echo "  mi                           use mimalloc"
            echo "  mi-sec                       use secure version of mimalloc"
            echo "  mi2                          use mimalloc2"
            echo "  mi2-sec                      use secure version of mimalloc2"
            echo "  mi3                          use mimalloc3"
            echo "  mi3-sec                      use secure version of mimalloc3"
            echo "  mng                          use mallocng"
            echo "  nomesh                       use mesh with meshing disabled"
            echo "  pa                           use PartitionAlloc"
            echo "  rp                           use rpmalloc"
            echo "  sc                           use scalloc"
            echo "  scudo                        use scudo"
            echo "  sg                           use slimguard"
            echo "  sm                           use supermalloc"
            echo "  sn                           use snmalloc"
            echo "  sn-sec                       use secure version of snmalloc"
            echo "  s                            use smalloc"
            echo "  sys                          use system malloc ($libc)"
            echo "  tbb                          use Intel TBB malloc"
            echo "  tc                           use tcmalloc (from gperftools)"
            echo "  tcg                          use tcmalloc (from Google)"
            echo "  yalloc                       use yalloc"
            echo ""
            echo "tests included in 'allt':"
            echo "  $tests_all1"
            echo "  $tests_all2"
            echo ""
            echo "further tests:"
            echo "  $tests_all3 $tests_all4"
            echo ""
            echo "secure allocators included in 'allsa':"
            echo "  $alloc_secure"
            echo ""
            echo "installed allocators:"
            list_installed
            echo ""
            exit 0;;
        *) warning "unknown option \"$1\"." 1>&2
      esac
    fi
  fi
  shift
done

# the timeout wrapper: timeout runs the command in its own process group and
# signals that whole group on expiry, so no grandchild (make -j children,
# lean --make workers, ...) can outlive a capped run
run_wrap=""
if test "$run_limit" != "0"; then
  if test -z "$timeout_cmd"; then
    warning "-T ignored: no timeout command found (on macOS: brew install coreutils)"
  else
    run_wrap="$timeout_cmd -k 10s ${run_limit}s"
  fi
fi

echo "benchmarking on $procs cores."
echo "use '-h' or '--help' for help on configuration options."
echo ""
export verbose



# --------------------------------------------------------------------
# Info
# --------------------------------------------------------------------

if test "$verbose" = "yes"; then
  echo "available tests: $verbose"
  echo "  $tests_all1"
  echo "  $tests_all2"
  echo "  $tests_all3 $tests_all4"
  echo ""
  echo "available allocators:"
  echo "  $alloc_all"
  echo ""
  echo "installed allocators:"
  list_installed
  echo ""
fi

for tst in $tests_exclude; do
  tests_run_remove "$tst"
done

if test -n "$tsvfile"; then
  : > "$tsvfile" || { warning "cannot write the tsv record $tsvfile"; tsvfile=""; }
fi

for alloc in $alloc_requested; do
  alloc_run_add "$alloc"
done

echo "allocators: $alloc_run"
echo "tests     : $tests_run"
if [ ! -z "$tests_exclude" ]; then
  echo "(excluded tests: $tests_exclude)"
fi

function test_prereq_missing {  # <test> :print the missing artifacts of a selected test
  case "$1" in
    lua)
      test -d "$luadir" || echo "  lua: $luadir (make lua)";;
    lean)
      test -d "$leansrcdir" || echo "  lean: $leansrcdir (make lean)"
      if ! test -f "$leandir/lean"; then echo "  lean: $leandir/lean (make lean)"; fi;;
    lean-mathlib)
      test -d "$leanmldir" || echo "  lean-mathlib: $leanmldir (dev-only: make mathlib)"
      test -d "$leansrcdir" || echo "  lean-mathlib: $leansrcdir (make lean)"
      if ! test -f "$leandir/lean"; then echo "  lean-mathlib: $leandir/lean (make lean)"; fi;;
    linux)
      test -d "$linux_dir" || echo "  linux: $linux_dir (make linux)";;
    redis)
      test -f "$curdir/redis-benchmark" || echo "  redis: $curdir/redis-benchmark (make redis)"
      test -f "$curdir/redis-server" || echo "  redis: $curdir/redis-server (make redis)";;
    rocksdb)
      test -f "$curdir/db_bench" || echo "  rocksdb: $curdir/db_bench (make rocksdb)";;
    gs)
      test -f "$pdfdoc" || echo "  gs: $pdfdoc (make benchmarks)"
      command -v gs > /dev/null || echo "  gs: the gs binary is not installed";;
    z3)
      test -f "$benchdir/z3/test1.smt2" || echo "  z3: $benchdir/z3/test1.smt2"
      command -v z3 > /dev/null || echo "  z3: the z3 binary is not installed";;
    rbstress)
      test -f "$benchdir/rbstress/stress_mem.rb" || echo "  rbstress: $benchdir/rbstress/stress_mem.rb"
      command -v ruby > /dev/null || echo "  rbstress: the ruby binary is not installed";;
    security)
      test -d "$curdir/security" || echo "  security: $curdir/security (make benchmarks)";;
    conf)
      test -d "$curdir/conformance" || echo "  conf: $curdir/conformance (make benchmarks)";;
    cthrash)
      test -f "$curdir/cache-thrash" || echo "  cthrash: $curdir/cache-thrash (make benchmarks)";;
    cscratch)
      test -f "$curdir/cache-scratch" || echo "  cscratch: $curdir/cache-scratch (make benchmarks)";;
    cfrac|espresso|barnes|larson|larson-sized|mstress|rptest|sh6bench|sh8bench|xmalloc-test|malloc-large|mleak|alloc-test|glibc-simple|glibc-thread)
      test -f "$curdir/$1" || echo "  $1: $curdir/$1 (make benchmarks)"
      if test "$1" = "barnes"; then
        test -f "$benchdir/barnes/input" || echo "  barnes: $benchdir/barnes/input (make benchmarks)"
      fi;;
  esac
}

prereq_report=`for tst in $tests_run; do test_prereq_missing "$tst"; done`
if test -n "$prereq_report"; then
  echo "missing prerequisites for the selected tests:"
  echo "$prereq_report"
  exit 1
fi

if [ -z "$tests_run" ]; then
  warning "no tests are specified."
  exit 1
fi
if [ -z "$alloc_run" ]; then
  warning "no allocators are specified."
  exit 1
fi

readonly resdir="$curdir/../results"
mkdir -p "$resdir"
readonly benchres="$resdir/benchres.csv"

procsx2=$((procs * 2))
procsx4=$((procs * 4))
procs_div2=$((procs / 2))
procs_max16=$((procs > 16 ? 16 : procs))

# --------------------------------------------------------------------
# Run a test
# --------------------------------------------------------------------
readonly allocfill="     "
readonly benchfill="           "

function kill_job_tree { # kill <pid> and its children (e.g. a redis server running under time)
  local p
  for p in $(pgrep -P "$1" 2>/dev/null); do
    pkill -9 -P "$p" 2>/dev/null
    kill -9 "$p" 2>/dev/null
  done
  kill -9 "$1" 2>/dev/null
}

function record_fail {  # <test> <alloc> <reason>  :register a failed run in the summary list and the tsv record
  failed_runs+="$1:$2 "
  tsv_record "$1" "$2" fail "" "$3"
}

function run_test_env_cmd { # <test name> <allocator name> <environment args> <command> <repeat>
  if ! [ -z "$sleep" ]; then
    sleep "$sleep"
  fi
  echo
  echo "run $5: $1 $2: $3 $run_wrap $4"
  # clear temporary output
  local run_failed=""
  if [ -f "$benchres.line" ]; then
    rm "$benchres.line"
  fi
  outfile="$resdir/$1-$2-out.txt"
  infile="/dev/null"
  errred=""
#  outfile="/dev/null"
  case "$1" in
    mathlib|lean*)
      make -C $leansrcdir/out/release clean-olean > /dev/null;;
    lua)
      make -C $luadir clean > /dev/null;;
    barnes)
      infile="$benchdir/barnes/input";;
    linux)
      builddir="/tmp/linux_build"
      mkdir -p $builddir
      make -C $linux_dir O=$builddir distclean tinyconfig -j $procs > /dev/null;;
    rocksdb)
      errred="1";;
  esac
  case "$1" in
    redis*)
       echo "start server"
       tmpfile=$(mktemp)
       (
         $timecmd -a -o "$benchres.line" -f "$1${benchfill:${#1}} $2${allocfill:${#2}} %e %M %U %S %F %R" /usr/bin/env $3 $redis_dir/redis-server --dir /tmp > "$outfile.server.txt"
         echo $? > "$tmpfile"
       ) &
       local serverjob=$!
       sleep 0.1
       if [ -s "$tmpfile" ]; then
         error="1"
         record_fail "$1" "$2" "redis server failed to start"
         return
       fi
       rm -f "$tmpfile"
       # wait (bounded) for the server to accept commands: a server that dies
       # under a preloaded allocator must not hang the whole benchmark
       local server_ok="" retry
       for retry in $(seq 1 60); do
         if $timeout_cmd 10s $redis_dir/redis-cli flushall > /dev/null 2>&1; then
           server_ok="1"; break
         fi
         [ -s "$tmpfile" ] && break   # server exited while waiting
         sleep 1
       done
       if [ -z "$server_ok" ]; then
         echo "$1 $2: redis server not accepting commands" >&2
         error="1"
         record_fail "$1" "$2" "redis server not accepting commands"
         kill_job_tree "$serverjob"
         wait "$serverjob" 2>/dev/null
         return
       fi
       $run_wrap $4 >> "$outfile"
       $timeout_cmd 10s $redis_dir/redis-cli flushall > /dev/null
       $timeout_cmd 10s $redis_dir/redis-cli shutdown 2> /dev/null
       # a surviving server would silently serve the next allocator's run;
       # its measured time is unreliable too
       for retry in $(seq 1 20); do
         pgrep -P "$serverjob" > /dev/null || break
         sleep 0.5
       done
       if pgrep -P "$serverjob" > /dev/null; then
         echo "$1 $2: redis server did not shut down" >&2
         error="1"
         record_fail "$1" "$2" "redis server did not shut down"
         run_failed="1"
         kill_job_tree "$serverjob"
       fi
       wait "$serverjob" 2>/dev/null
       ;;
    security)
       echo $2 >> $outfile
       for binary in security/*
       do
          # Don't run the test if the file is not a executable file.
          # E.g. some of the build files CMake generates.
          if [[ ! -x $binary || ! -f $binary ]]; then
            continue
          fi
          tmpfile="$1-$2-tmp.txt"
          ((timeout 1s bash -c "/usr/bin/env $3 ./$binary || echo CRASHED") || echo TIMEOUT)  2>/dev/null > "$tmpfile"
          if grep --text -q 'NOT_CAUGHT' "$tmpfile"; then
            if grep --text -q 'CRASHED' "$tmpfile"; then
              echo   "[late crash]   $binary" >> "$outfile"
            else
              if grep --text -q 'TIMEOUT' "$tmpfile"; then
                echo "[late timeout] $binary" >> "$outfile"
              else
                echo "[-]            $binary" >> "$outfile"
              fi
            fi
          else
            if grep --text -q 'TIMEOUT' "$tmpfile"; then
              echo   "[timeout]      $binary" >> "$outfile"
            else
              echo   "[+]            $binary" >> "$outfile"
            fi
          fi
          rm -f "./$tmpfile"
       done
       ;;
    conf)
       echo "== conformance results for $2 ==" >> $outfile
       local conf_ok=0 conf_skip=0 conf_fail=0
       local binary confname reason status sig name tmpfile summary
       for binary in conformance/*
       do
          confname=$(basename "$binary")
          tmpfile="$1-$2-tmp.txt"
          status=0
          ($timeout_cmd -k 5s 10s /usr/bin/env $3 ./$binary > "$tmpfile" 2> "$tmpfile.err") || status=$?
          reason=""
          case "$status" in
            0)
              conf_ok=$((conf_ok + 1))
              tsv_record "conf:$confname" "$2" ok "" ""
              echo "[ok]   $confname" >> "$outfile";;
            77)
              conf_skip=$((conf_skip + 1))
              reason=$(sed -n 's/^skip: //p' "$tmpfile" | tail -n1)
              tsv_record "conf:$confname" "$2" skip "" "${reason:-no reason given}"
              echo "[skip] $confname: ${reason:-no reason given}" >> "$outfile";;
            124)
              conf_fail=$((conf_fail + 1))
              tsv_record "conf:$confname" "$2" timeout "" "timed out (10s limit)"
              echo "[FAIL] $confname: timed out (10s limit)" >> "$outfile"
              echo "CONF-FAIL $2 $confname: timed out (10s limit)" >&2;;
            *)
              if test "$status" -gt 128; then
                sig=$((status - 128))
                name=$(kill -l "$sig" 2>/dev/null)
                case "$name" in
                  ''|*[!A-Za-z]*) reason="crashed, status $status";;
                  SIG*) reason="crashed ($name), status $status";;
                  ?*)   reason="crashed (SIG$name), status $status";;
                esac
              fi
              if test -z "$reason"; then
                reason=$(sed -n 's/^FAIL: //p' "$tmpfile" | tail -n1)
              fi
              if test -z "$reason"; then
                reason="exited with $status"
              fi
              conf_fail=$((conf_fail + 1))
              tsv_record "conf:$confname" "$2" fail "" "$reason"
              echo "[FAIL] $confname: $reason" >> "$outfile"
              echo "CONF-FAIL $2 $confname: $reason" >&2
              if test -s "$tmpfile.err"; then
                cat "$tmpfile.err" | sed "s/^/CONF-FAIL $2 $confname | /" >&2
              fi;;
          esac
          rm -f "./$tmpfile" "./$tmpfile.err"
       done
       summary="# conf summary for $2: $conf_ok ok, $conf_skip skipped, $conf_fail FAILED"
       echo "$summary" >> "$outfile"
       if test "$conf_fail" != "0"; then
         echo "$summary" >&2
       fi
       ;;
    *)
       if test -n "$errred"; then
         $timecmd -a -o "$benchres.line" -f "$1${benchfill:${#1}} $2${allocfill:${#2}} %e %M %U %S %F %R" /usr/bin/env $3 $run_wrap $4 < "$infile" > "$outfile" 2>&1
       else
         $timecmd -a -o "$benchres.line" -f "$1${benchfill:${#1}} $2${allocfill:${#2}} %e %M %U %S %F %R" /usr/bin/env $3 $run_wrap $4 < "$infile" > "$outfile"
       fi
       local status=$?
       if test "$status" != "0"; then
         # the run's own output goes to $outfile, and that file does not survive
         # a CI job; without this a failing test reports nothing but its name
         local reason="exited with $status"
         if test "$status" -gt 128; then
           # above 128 usually means a signal, but a program can exit() with such a
           # number too (guarder's fatal errors exit with 255), so only name a
           # signal the shell actually knows, and keep the status in both cases
           local sig=$((status - 128)) name
           name=$(kill -l "$sig" 2>/dev/null)
           case "$name" in
             ''|*[!A-Za-z]*) ;;
             SIG*) reason="killed by $name, status $status";;
             ?*)   reason="killed by SIG$name, status $status";;
           esac
         fi
         echo "$1 $2: $reason" >&2
         if test -s "$outfile"; then
           echo "$1 $2: last output" >&2
           cat "$outfile" | sed "s/^/$1 $2 | /" >&2
         else
           echo "$1 $2: wrote nothing to $(basename "$outfile")" >&2
         fi
         error="1"
         record_fail "$1" "$2" "$reason"
         run_failed="1"
       fi
       ;;
  esac

  if test -n "$run_failed"; then
    # a crashed, cap-killed, or otherwise failed run measured nothing;
    # it shows up in the "Failed tests:" summary instead of the results
    rm -f "$benchres.line"
    return
  fi

  # fixup larson with relative time
  case "$1" in
    redis*)
      ops=`tail -$redis_tail "$outfile" | sed -n 's/.*: \([0-9\.]*\) requests per second.*/\1/p'`
      rtime=`echo "scale=3; (2000000 / $ops)" | bc`
      echo "$1 $2: ops/sec: $ops, relative time: ${rtime}s"
      sed -E -i.bak "s/($1  *$2  *)[^ ]*/\10:$rtime/" "$benchres.line";;
    larson*)
      rtime=`cat "$outfile" | sed -n 's/.* time: \([0-9\.]*\).*/\1/p'`
      echo "$1,$2, relative time: ${rtime}s"
      sed -E -i.bak "s/($1  *$2  *)[^ ]*/\10:$rtime/" "$benchres.line";;
    rptest*)
      ops=`cat "$outfile" | sed -n 's/.*\.\.\.\([0-9]*\) memory ops.*/\1/p'`
      rtime=`echo "scale=3; (2000000 / $ops)" | bc`
      echo "$1,$2: ops/sec: $ops, relative time: ${rtime}s"
      sed -E -i.bak "s/($1  *$2  *)[^ ]*/\10:$rtime/" "$benchres.line";;
    xmalloc*)
      rtime=`cat "$outfile" | sed -n 's/rtime: \([0-9\.]*\).*/\1/p'`
      echo "$1,$2, relative time: ${rtime}s"
      sed -E -i.bak "s/($1  *$2  *)[^ ]*/\10:$rtime/" "$benchres.line";;
    glibc-thread)
      ops=`cat "$outfile" | sed -n 's/\([0-9\.]*\).*/\1/p'`
      rtime=`echo "scale=3; (1000000000 / $ops)" | bc`
      echo "$1,$2: iterations: ${ops}, relative time: ${rtime}s"
      sed -E -i.bak "s/($1  *$2  *)[^ ]*/\10:$rtime/" "$benchres.line";;
  esac
  if test -f "$benchres.line"; then
    read -r _ _ secs _ < "$benchres.line"
    tsv_record "$1" "$2" ok "$secs" ""
    cat "$benchres.line" | tee -a $benchres
  fi
}

function run_test_cmd {  # <test name> <command>
  echo ""
  echo "---- $repeat: $1"  
  for alloc in $alloc_run; do     # use order as given on the command line
  # for alloc in $alloc_all; do   # use order as specified in $alloc_all
    if test -n "$BENCH_RUN_EXCLUDED" && pair_excluded "$alloc" "$1"; then
      echo "---- $1: running $1 for $alloc despite exclusion (BENCH_RUN_EXCLUDED=1)"
    elif pair_excluded "$alloc" "$1"; then
      echo "---- $1: skipping $1 for $alloc (excluded, see bench.sh)"
      tsv_record "$1" "$alloc" skip "" "pair excluded"
      continue
    fi
    if contains "$alloc_run" "$alloc"; then
      alloc_lib_set "$alloc"  # sets alloc_lib to point to the allocator .so file
      for ((i=$test_repeats; i>0; i--)); do
        case "$alloc" in
          sys) run_test_env_cmd $1 "sys" "SYSMALLOC=1" "$2" $i;;
          mi-dbg) run_test_env_cmd $1 "mi-dbg" "MIMALLOC_VERBOSE=1 MIMALLOC_STATS=1 ${ldpreload}=$alloc_lib" "$2" $i;;
          mi2-dbg) run_test_env_cmd $1 "mi2-dbg" "MIMALLOC_VERBOSE=1 MIMALLOC_STATS=1 ${ldpreload}=$alloc_lib" "$2" $i;;
          mi3-dbg) run_test_env_cmd $1 "mi3-dbg" "MIMALLOC_VERBOSE=1 MIMALLOC_STATS=1 ${ldpreload}=$alloc_lib" "$2" $i;;
          tbb) run_test_env_cmd $1 "tbb" "LD_LIBRARY_PATH=$LD_LIBRARY_PATH:$lib_tbb_dir ${ldpreload}=$alloc_lib" "$2" $i;;
          *)   run_test_env_cmd $1 "$alloc" "${ldpreload}=$alloc_lib" "$2" $i;;
        esac
      done
    fi
  done             
}


# --------------------------------------------------------------------
# Run all tests
# --------------------------------------------------------------------

echo "# benchmark allocator elapsed rss user sys page-faults page-reclaims" > $benchres

function run_test {  # <test>
  cur_test="$1"  # canonical test name: run_test_cmd sees recorded names (larson-sized -> larsonN-sized)
  case $1 in
    cfrac)
      run_test_cmd "cfrac" "./cfrac 17545186520507317056371138836327483792789528";;
    espresso)
      run_test_cmd "espresso" "./espresso ../../bench/espresso/largest.espresso";;
    barnes)
      run_test_cmd "barnes" "./barnes";;
    gs)
      run_test_cmd "gs" "gs -dBATCH -dNODISPLAY $pdfdoc";;
    lua)
      pushd "$luadir"
      run_test_cmd "lua" "make -j $procs"
      popd;;
    lean)
      pushd "$leansrcdir/library"
      if test $procs -gt 8; then # more than 8 makes it slower
        run_test_cmd "leanN" "$leandir/lean --make -j 8"
      else
        run_test_cmd "leanN" "$leandir/lean --make -j $procs"
      fi
      popd;;
    lean-mathlib)
      pushd "$leanmldir"
      run_test_cmd "mathlib" "PATH=$leandir:$PATH LEAN_PATH=$leansrcdir/library:$leansrcdir/leanpkg $leandir/lean --run $leansrcdir/leanpkg/leanpkg/main.lean build"
      popd;;
    linux)
      builddir="/tmp/linux_build"
      run_test_cmd "linux" "make -C $linux_dir O=$builddir -j $procs";;
    redis)
      # https://redis.io/docs/reference/optimization/benchmarks/
      redis_tail="1"
      run_test_cmd "redis" "$redis_dir/redis-benchmark -r 1000000 -n 100000 -q -P 16 lpush a 1 2 3 4 5 lrange a 1 5";;
    rocksdb)
      run_test_cmd "rocksdb" "$rocksdb_dir/db_bench --benchmarks=fillrandom";;
    alloc-test)
      run_test_cmd "alloc-test1" "./alloc-test 1"
      if test "$procs" != "1"; then
        if test $procs -gt 16; then
          run_test_cmd "alloc-testN" "./alloc-test 16"  # 16 is the max for this test
        else
          run_test_cmd "alloc-testN" "./alloc-test $procs"
        fi
      fi;;
    larson)   
      run_test_cmd "larsonN" "./larson 5 8 1000 5000 100 4141 $procs";;
    larson-sized)
      run_test_cmd "larsonN-sized" "./larson-sized 5 8 1000 5000 100 4141 $procs";;
    sh6bench)
      run_test_cmd "sh6benchN" "./sh6bench $procsx2";;
    sh8bench)
      run_test_cmd "sh8benchN" "./sh8bench $procsx2";;
    xmalloc-test)
      run_test_cmd "xmalloc-testN" "./xmalloc-test -w $procs -t 5 -s 64";;
    cthrash)
      run_test_cmd "cache-thrash1" "./cache-thrash 1 1000 1 2000000 $procs"
      if test "$procs" != "1"; then
        run_test_cmd "cache-thrashN" "./cache-thrash $procs 1000 1 2000000 $procs"
      fi;;
    cscratch)
      run_test_cmd "cache-scratch1" "./cache-scratch 1 1000 1 2000000 $procs"
      if test "$procs" != "1"; then
        run_test_cmd "cache-scratchN" "./cache-scratch $procs 1000 1 2000000 $procs"
      fi;;
    malloc-large)
      run_test_cmd "malloc-large" "./malloc-large";;
    z3)
      run_test_cmd "z3" "z3 -smt2 $benchdir/z3/test1.smt2";;
    rbstress)
      run_test_cmd "rbstress1" "ruby $benchdir/rbstress/stress_mem.rb 1"
      if test "$procs" != "1"; then
        run_test_cmd "rbstressN" "ruby $benchdir/rbstress/stress_mem.rb $procs"
      fi;;
    mstress)
      run_test_cmd "mstressN" "./mstress $procs 50 25";;
    mleak)
      run_test_cmd "mleak10"  "./mleak 5"
      run_test_cmd "mleak100" "./mleak 50";;
    rptest)
      run_test_cmd "rptestN" "./rptest $procs 0 1 2 500 1000 100 8 16000";;
    glibc-simple)
      run_test_cmd "glibc-simple" "./glibc-simple";;
    glibc-thread)
      run_test_cmd "glibc-thread" "./glibc-thread $procs";;
    security)
      run_test_cmd "security";;
    conf)
      run_test_cmd "conf";;
    *)
      warning "skipping unknown test: $1";;
  esac
}

# Clear previous results
rm "$benchres"
rm -f "$resdir"/security-*-out.txt
rm -f "$resdir"/conf-*-out.txt

for ((repeat=$repeats; repeat>0; repeat--)); do
  for tst in $tests_run; do
    run_test "$tst"
  done
done


# --------------------------------------------------------------------
# Wrap up
# --------------------------------------------------------------------
if test -f "$benchres"; then
  sed -i.bak "s/ 0:/ /" $benchres
  echo ""
  echo "results written to: $benchres"
  echo ""
  echo "#------------------------------------------------------------------"
  echo "# test    alloc   time  rss    user  sys  page-faults page-reclaims"

  cat $benchres
  echo ""
fi

for file in "$resdir"/security-*-out.txt
do
  if [ -f "$file" ]; then
    cat "$file"
    echo ""
  fi
done

for file in "$resdir"/conf-*-out.txt
do
  if [ -f "$file" ]; then
    echo "# conformance summary"
    cat "$file"
    echo ""
  fi
done

if test "$error" != "0"; then
  echo "Failed tests: $failed_runs"
  exit 1
fi
