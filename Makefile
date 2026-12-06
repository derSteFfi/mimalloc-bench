SUDO=sudo
ifeq ($(shell whoami), root)
$(warning running as root, avoid doing this if possible.)
SUDO=
endif

DARWIN=no
PROCS=$(shell nproc)
EXTSO=so
SHA256SUM=sha256sum
SHA256SUM_FLAGS=-c --status
ORIG=

ifeq ($(shell uname), Darwin)
DARWIN=yes
PROCS=$(shell sysctl -n hw.physicalcpu)
EXTSO=dylib
SHA256SUM=shasum -a 256
SHA256SUM_FLAGS=-c -s
export HOMEBREW_NO_EMOJI=1
ORIG=_orig
endif

ifneq ($(shell grep -e 'ID=alpine' /etc/os-release),)
SHA256SUM_FLAGS=-c -s
endif

BENCHMARKS_EXTERN=lean linux lua mathlib redis rocksdb
ALLOCS = dh ff fg gd hd hm iso je kp lf lp lt mesh mi mi2 mi3 mng nomesh rmalloc rp s sc scudo sg sm sn tbb tc tcg yal
PDFDOC=out/bench/large.pdf

########################################################################
# Environment flags for the individual make processes, may just be the  #
# respective target name.                                              #
########################################################################

fg_ENV=SSE2RNG=1
iso_ENV=library
lf_ENV=liblite-malloc-shared.so
lt_ENV=-C gnu.make.lib
hd_ENV=-C src
redis_ENV=USE_JEMALLOC=no MALLOC=libc BUILD_TLS=no -C src
rocksdb_ENV=DISABLE_WARNING_AS_ERROR=1 DISABLE_JEMALLOC=1 ROCKSDB_DISABLE_TCMALLOC=1 PORTABLE=1 db_bench

# TODO: Mac seems to report 'arm64' here
ifeq ($(shell uname -m), aarch64)
ALLOCS := $(filter-out fg lt mesh nomesh sc sm tcg, $(ALLOCS))
endif

all: allocs benchmarks_all
allocs: $(ALLOCS)
benchmarks_all: benchmarks lean redis rocksdb

# TODO: Mac seems to report 'arm64' here
ifeq ($(shell uname -m), aarch64)
# gd uses SSE on x86, but ARC4 on ARM - and arc4 needs a fix
gd_ENV := ARC4RNG=1
endif

.PHONY: all allocs hml sn-sec mi-sec mi-dbg mi2-sec mi2-dbg mi3-sec mi3-dbg benchmarks benchmarks_all lean linux lua mathlib redis rocksdb clean-archives download-archives

benchmarks: bench/CMakeLists.txt bench/shbench/sh6bench-new.c bench/shbench/sh8bench-new.c $(PDFDOC)
	cmake -B out/bench -S bench
	cmake --build out/bench -j $(PROCS)

PDF_URL=https://raw.githubusercontent.com/geekaaron/Resources/master/resources/Writing_a_Simple_Operating_System--from_Scratch.pdf
$(PDFDOC):
	mkdir -p $(@D)
	wget --no-verbose -O $(PDFDOC).part $(PDF_URL) && mv -f $(PDFDOC).part $(PDFDOC) || { rm -f $(PDFDOC).part; false; }

bench/shbench/sh6bench-new.c: bench/shbench/sh6bench.patch bench/shbench/sh6bench.c
	dos2unix $<
	patch -p1 -o $@ $(filter-out $<, $^) $<

bench/shbench/sh8bench-new.c: bench/shbench/sh8bench.patch bench/shbench/SH8BENCH.C
	dos2unix $<
	patch -p1 -o $@ $(filter-out $<, $^) $<

bench/shbench/sh6bench.c: bench/shbench/bench.zip
	cd $(@D) && unzip -o $(<F)
	dos2unix $@

bench/shbench/SH8BENCH.C: bench/shbench/SH8BENCH.zip
	cd $(@D) && unzip -o $(<F)
	dos2unix $@

define err_msg
$@ does not have the expected checksum. Please delete the archive and retry. If this error persists, something is wrong.
endef

SH8BENCH_FILENAME=SH8BENCH.zip
SH8BENCH_SHA256SUM=12a8e75248c9dcbfee28245c12bc937a16ef56ec9cbfab88d0e348271667726f
bench_FILENAME=shbench/bench.zip
bench_SHA256SUM=506354d66b9eebef105d757e055bc55e8d4aea1e7b51faab3da35b0466c923a1
bench/shbench/%.zip:
	@cd $(@D) && wget --no-verbose -O $(@F).part http://www.microquill.com/smartheap/$($*_FILENAME) && mv -f $(@F).part $(@F) || { rm -f $(@F).part; false; }
	@(echo "$($*_SHA256SUM) $@" | $(SHA256SUM) $(SHA256SUM_FLAGS)) || { echo $(err_msg); exit 1; }

########################################################################
# ALLOCS: allocator libraries are collected into out/allocs; the       #
# canonical library artifact is the make target and the freshness      #
# unit.                                                                #
########################################################################

out/allocs:
	mkdir -p $@

$(ALLOCS): %: out/allocs/lib%.$(EXTSO)

lua linux mathlib: %: extern/%/.unpacked
lean: out/bench/lean
redis: out/bench/redis-server out/bench/redis-cli out/bench/redis-benchmark
rocksdb: out/bench/db_bench out/bench/librocksdb.so.11.1

# variant aliases (libraries installed by the rules below)
hml sn-sec mi-sec mi-dbg mi2-sec mi2-dbg mi3-sec mi3-dbg: %: out/allocs/lib%.$(EXTSO)

.SECONDEXPANSION:
# Default scheme: build the tree in extern with the unit's _ENV flags,
# then install the library at the unit's _LIB location.
out/allocs/lib%.$(EXTSO): extern/%/.$$(if $$($$*_PATCH),patched,unpacked) | out/allocs
	make -C extern/$* $($*_ENV) -j$(PROCS)
	cp extern/$*/$($*_LIB) $@

fg_LIB=libfreeguard.$(EXTSO)
iso_LIB=build/libisoalloc.$(EXTSO)
lf_LIB=liblite-malloc-shared.$(EXTSO)
lt_LIB=gnu.make.lib/libltalloc.$(EXTSO)
sg_LIB=libSlimGuard.so

ff_PATCH=ff.patch
gd_PATCH=gd.patch
hm_PATCH=hm.patch
mesh_PATCH=mesh.patch
mng_PATCH=mng.patch
sm_PATCH=sm.patch
tcg_PATCH=tcg.patch
yal_PATCH=yal.patch

dh_TAR_FLAG=--wildcards --exclude=*/docs --exclude=*/benchmarks --exclude=*/src/{exterminator,local,replicated}
sm_TAR_FLAG=--wildcards --exclude=*/{.junk,benchmarks,coverage,debug,doc,other-mallocs,paper,short-talk,talk,tests,tools}

define parse_version =
	$(eval $1_URL		:= $(shell grep "^$(1):" VERSIONS | cut -d, -f3))
	$(eval $1_VERSION	:= $(shell grep "^$(1):" VERSIONS | cut -d, -f2| tr -d ' '))
	$(eval $1_LABEL		:= $(shell grep "^$(1):" VERSIONS | cut -d, -f1 | cut -d: -f2 | tr -d ' '))
endef

$(foreach alloc,$(ALLOCS),$(eval $(call parse_version,$(alloc))))
$(foreach bench,$(BENCHMARKS_EXTERN),$(eval $(call parse_version,$(bench))))

label_of = $($(1)_LABEL)

projects := $(filter-out lp scudo nomesh,$(ALLOCS) $(BENCHMARKS_EXTERN))
archives := $(foreach project,$(projects),archives/$(project)-$($(project)_LABEL).tar.gz)
clones := $(foreach project,lp scudo,archives/$(project)-$($(project)_LABEL).clone)

$(archives): archives/%.tar.gz:
	mkdir -p $(@D)
	wget --no-verbose -O $@.part $($(firstword $(subst -, ,$*))_URL)/archive/$($(firstword $(subst -, ,$*))_VERSION).tar.gz \
		|| { sleep 30; wget --no-verbose -O $@.part $($(firstword $(subst -, ,$*))_URL)/archive/$($(firstword $(subst -, ,$*))_VERSION).tar.gz; }
	mv -f $@.part $@ || { rm -f $@.part; false; }

$(clones): archives/%.clone:
	mkdir -p $(@D)
	echo $* > $@

download-archives: $(archives)

extern/%/.unpacked: archives/%-$$(call label_of,$$*).tar.gz
	mkdir -p $(@D)
	tar -x --strip-components=1 --overwrite -f $< -C $(@D) $($*_TAR_FLAG)
	echo "$($*_LABEL) $($*_VERSION)" > $@

extern/%/.patched: extern/%/.unpacked patches/$$($$*_PATCH)
	patch -d extern/$* -p1 -N -r- < patches/$($*_PATCH) || \
	  patch -d extern/$* -p1 -r- -R --dry-run < patches/$($*_PATCH) >/dev/null 2>&1
	echo "$($*_PATCH)" > $@

clean-archives:
	rm -f $(filter-out $(archives) $(clones),$(wildcard archives/*))

########################################################################
# ALLOCS: nontrivial cases
########################################################################
#dh: uses cmake
out/allocs/libdh.$(EXTSO): extern/dh/.unpacked | out/allocs
	cmake -S extern/dh -B extern/dh/build -D BUILD_DIEHARDER=1
	cmake --build extern/dh/build -j $(PROCS)
	cp extern/dh/build/libdieharder.$(EXTSO) $@

#ff: make
out/allocs/libff.$(EXTSO): extern/ff/.patched | out/allocs
	make -C extern/ff $(ff_ENV) -j$(PROCS)
	cp extern/ff/libffmallocnpmt.$(EXTSO) $@

#gd: arc4 on arm
out/allocs/libgd.$(EXTSO): extern/gd/.patched | out/allocs
ifeq ($(shell uname -m), aarch64)
	sed -i_orig 's/getentropy(/_getentropy(/g' extern/gd/rng/arc4random.{c,h}
endif
	make -C extern/gd $(gd_ENV) -j$(PROCS)
	cp extern/gd/libguarder.$(EXTSO) $@

#hd: cmake
out/allocs/libhd.$(EXTSO): extern/hd/.unpacked | out/allocs
	cmake -S extern/hd -B extern/hd/build -DCMAKE_BUILD_TYPE=Release
	cmake --build extern/hd/build -j$(PROCS)
	cp extern/hd/build/libhoard.$(EXTSO) $@

#hm/hml (hm light): built from the same source, differently configured
hm_ENV=CONFIG_NATIVE=true CONFIG_WERROR=false VARIANT=default
hml_ENV=CONFIG_NATIVE=true CONFIG_WERROR=false VARIANT=light
out/allocs/libhm.$(EXTSO): extern/hm/.patched | out/allocs
	make -C extern/hm $(hm_ENV) -j$(PROCS)
	cp extern/hm/out/libhardened_malloc.$(EXTSO) $@

out/allocs/libhml.$(EXTSO): extern/hm/.patched | out/allocs
	make -C extern/hm $(hml_ENV) -j$(PROCS)
	cp extern/hm/out-light/libhardened_malloc-light.$(EXTSO) $@

#je: needs configure
#je: needs configure
out/allocs/libje.$(EXTSO): extern/je/config.status | out/allocs
	make -C extern/je -j$(PROCS)
	cp extern/je/lib/libjemalloc.$(EXTSO) $@

extern/je/config.status: extern/je/.unpacked
	cd $(@D) && ./autogen.sh --enable-doc=no --enable-static=no --disable-stats

# lp: partial checkout and some fixes
out/allocs/liblp.$(EXTSO): extern/lp/.unpacked | out/allocs
	cd extern/lp/Source/bmalloc/libpas && CC=clang CXX=clang++ LDFLAGS='-lpthread -latomic -pthread' bash ./build.sh -s cmake -v default -t pas_lib
	cp extern/lp/Source/bmalloc/libpas/build-cmake-default/Release/libpas_lib.$(EXTSO) $@

extern/lp/.unpacked: archives/lp-$(lp_LABEL).clone
	rm -rf $(@D)
	git clone --depth 1 --no-checkout --filter=blob:none $(lp_URL) $(@D)
	printf '/*\n!/*/\n/Source/bmalloc/libpas/*\n' > $(@D)/.git/info/sparse-checkout
	git -C $(@D) config core.sparseCheckout true
	git -C $(@D) fetch --depth 1 origin $(lp_VERSION)
	git -C $(@D) checkout --detach FETCH_HEAD
	cd $(@D)/Source/bmalloc/libpas && sed -i $(ORIG) 's/extra_cmake_options=""/extra_cmake_options="-D_GNU_SOURCE=1"/' build.sh
	cd $(@D)/Source/bmalloc/libpas && sed -i $(ORIG) 's/cmake --build $$build_dir --parallel/cmake --build $$build_dir --target pas_lib --parallel/' build.sh
	echo "$(lp_LABEL) $(lp_VERSION)" > $@

# mi,mi2,mi3: cmake, and 3 different variants
out/allocs/libmi.$(EXTSO): extern/mi/.unpacked | out/allocs
	cmake -S extern/mi -B extern/mi/out/release
	cmake --build extern/mi/out/release -j$(PROCS)
	cp extern/mi/out/release/libmimalloc.$(EXTSO) $@

out/allocs/libmi-sec.$(EXTSO): extern/mi/.unpacked | out/allocs
	cmake -S extern/mi -B extern/mi/out/secure -DMI_SECURE=ON
	cmake --build extern/mi/out/secure -j$(PROCS)
	cp extern/mi/out/secure/libmimalloc-secure.$(EXTSO) $@

out/allocs/libmi-dbg.$(EXTSO): extern/mi/.unpacked | out/allocs
	cmake -S extern/mi -B extern/mi/out/debug -DMI_CHECK_FULL=ON
	cmake --build extern/mi/out/debug -j$(PROCS)
	cp extern/mi/out/debug/libmimalloc-debug.$(EXTSO) $@

out/allocs/libmi2.$(EXTSO): extern/mi2/.unpacked | out/allocs
	cmake -S extern/mi2 -B extern/mi2/out/release
	cmake --build extern/mi2/out/release -j$(PROCS)
	cp extern/mi2/out/release/libmimalloc.$(EXTSO) $@

out/allocs/libmi2-sec.$(EXTSO): extern/mi2/.unpacked | out/allocs
	cmake -S extern/mi2 -B extern/mi2/out/secure -DMI_SECURE=ON
	cmake --build extern/mi2/out/secure -j$(PROCS)
	cp extern/mi2/out/secure/libmimalloc-secure.$(EXTSO) $@

out/allocs/libmi2-dbg.$(EXTSO): extern/mi2/.unpacked | out/allocs
	cmake -S extern/mi2 -B extern/mi2/out/debug -DMI_CHECK_FULL=ON
	cmake --build extern/mi2/out/debug -j$(PROCS)
	cp extern/mi2/out/debug/libmimalloc-debug.$(EXTSO) $@

out/allocs/libmi3.$(EXTSO): extern/mi3/.unpacked | out/allocs
	cmake -S extern/mi3 -B extern/mi3/out/release
	cmake --build extern/mi3/out/release -j$(PROCS)
	cp extern/mi3/out/release/libmimalloc.$(EXTSO) $@

out/allocs/libmi3-sec.$(EXTSO): extern/mi3/.unpacked | out/allocs
	cmake -S extern/mi3 -B extern/mi3/out/secure -DMI_SECURE=ON
	cmake --build extern/mi3/out/secure -j$(PROCS)
	cp extern/mi3/out/secure/libmimalloc-secure.$(EXTSO) $@

out/allocs/libmi3-dbg.$(EXTSO): extern/mi3/.unpacked | out/allocs
	cmake -S extern/mi3 -B extern/mi3/out/debug -DMI_CHECK_FULL=ON
	cmake --build extern/mi3/out/debug -j$(PROCS)
	cp extern/mi3/out/debug/libmimalloc-debug.$(EXTSO) $@

#mesh: cmake, out of tree
out/allocs/libmesh.$(EXTSO): extern/mesh/.patched | out/allocs
	cmake -S extern/mesh -B extern/mesh/out
	# single job: https://github.com/plasma-umass/Mesh/issues/96
	cmake --build extern/mesh/out -j1
	cp extern/mesh/build/lib/libmesh.$(EXTSO) $@

#nomesh: cmake, with meshing switched off, on a fresh unpatched copy
out/allocs/libnomesh.$(EXTSO): archives/mesh-$(mesh_LABEL).tar.gz | out/allocs
	rm -rf extern/nomesh
	mkdir -p extern/nomesh
	tar -x --strip-components=1 --overwrite -f $< -C extern/nomesh
	cmake -S extern/nomesh -B extern/nomesh/out -DDISABLE_MESHING=ON
	# single job: https://github.com/plasma-umass/Mesh/issues/96
	cmake --build extern/nomesh/out -j1
	cp extern/nomesh/build/lib/libmesh.$(EXTSO) $@

#mng: make
out/allocs/libmng.$(EXTSO): extern/mng/.patched | out/allocs
	make -C extern/mng $(mng_ENV) -j$(PROCS)
	cp extern/mng/libmallocng.$(EXTSO) $@

# rmalloc: uses CMake presets
out/allocs/librmalloc.$(EXTSO): extern/rmalloc/.unpacked | out/allocs
	cmake -S extern/rmalloc -B extern/rmalloc/build --preset linux-release
	cmake --build extern/rmalloc/build --preset linux-release -j$(PROCS)
	cp extern/rmalloc/build/lib/release/librmalloc.$(EXTSO) $@

#rp: uses ninja, one fix in build.ninja
extern/rp/build.ninja: extern/rp/.unpacked
	cd $(@D) && python3 configure.py
	sed -i 's/-Werror//' $(@D)/build.ninja

out/allocs/librp.$(EXTSO): extern/rp/build.ninja | out/allocs
	cd extern/rp && ninja
	cp $$(find extern/rp/bin -name librpmalloc.$(EXTSO) | head -n 1) $@

#kp: cmake, builds in kp/out
out/allocs/libkp.$(EXTSO): extern/kp/.unpacked | out/allocs
	cmake -S extern/kp -B extern/kp/out -DCMAKE_BUILD_TYPE=Release
	cmake --build extern/kp/out -j $(PROCS)
	cp extern/kp/out/libkamepoolalloc.$(EXTSO) $@

#sc: gyp -> make
sc_ENV=BUILDTYPE=Release
out/allocs/libsc.$(EXTSO): extern/sc/Makefile | out/allocs
	make -C extern/sc $(sc_ENV) -j$(PROCS)
	cp extern/sc/out/Release/lib.target/libscalloc.$(EXTSO) $@

extern/sc/Makefile: extern/sc/tools/gyp
	cd $(@D) && tools/gyp --depth=. scalloc.gyp

extern/sc/tools/gyp: extern/sc/.unpacked
	cd extern/sc && tools/make_deps.sh

#scudo: partial checkout, native clang, in a sub-directory
extern/scudo/.unpacked: archives/scudo-$(scudo_LABEL).clone
	rm -rf $(@D)
	git clone --depth 1 --no-checkout --filter=blob:none $(scudo_URL) $(@D)
	printf '/*\n!/*/\n/compiler-rt/lib/scudo/standalone/*\n' > $(@D)/.git/info/sparse-checkout
	git -C $(@D) config core.sparseCheckout true
	git -C $(@D) fetch --depth 1 origin $(scudo_VERSION)
	git -C $(@D) checkout --detach FETCH_HEAD
	echo "$(scudo_LABEL) $(scudo_VERSION)" > $@

out/allocs/libscudo.$(EXTSO): extern/scudo/.unpacked | out/allocs
	cd extern/scudo/compiler-rt/lib/scudo/standalone && clang++ -flto -fuse-ld=lld -fPIC -fno-exceptions $(CXXFLAGS) -fno-rtti -fvisibility=internal -O3 -I include -shared -o libscudo.$(EXTSO) *.cpp
	cp extern/scudo/compiler-rt/lib/scudo/standalone/libscudo.$(EXTSO) $@

#sm: make, but a fix before
out/allocs/libsm.$(EXTSO): extern/sm/.patched | out/allocs
	sed -i "s/-Werror//" extern/sm/Makefile.include
	make -C extern/sm/release -j$(PROCS) ../release/lib/libsupermalloc.so
	cp extern/sm/release/lib/libsupermalloc.$(EXTSO) $@

#sn: cmake+ninja, builds in sn/release; also builds the checks variant
extern/sn/release/build.ninja: extern/sn/.unpacked
	env CXX=clang++ cmake -S $(@D)/.. -B $(@D) -G Ninja -DCMAKE_BUILD_TYPE=Release -DSNMALLOC_CLEANUP=CXX11_DESTRUCTORS

out/allocs/libsn.$(EXTSO) out/allocs/libsn-sec.$(EXTSO) &: extern/sn/release/build.ninja | out/allocs
	cd extern/sn/release && ninja libsnmallocshim.$(EXTSO) libsnmallocshim-checks.$(EXTSO)
	cp extern/sn/release/libsnmallocshim.$(EXTSO) out/allocs/libsn.$(EXTSO)
	cp extern/sn/release/libsnmallocshim-checks.$(EXTSO) out/allocs/libsn-sec.$(EXTSO)

#tbb: cmake to configure; the proxy needs libtbbmalloc alongside it
out/allocs/libtbb.$(EXTSO): extern/tbb/.unpacked | out/allocs
	cd extern/tbb && cmake -DCMAKE_BUILD_TYPE=Release -DTBB_BUILD=OFF -DTBB_TEST=OFF -DTBB_OUTPUT_DIR_BASE=bench -DCMAKE_POLICY_VERSION_MINIMUM=3.5 .
	make -C extern/tbb -j$(PROCS)
	cp extern/tbb/bench_release/libtbbmalloc.$(EXTSO) out/allocs/libtbbmalloc.$(EXTSO)
	cp extern/tbb/bench_release/libtbbmalloc_proxy.$(EXTSO) out/allocs/libtbb.$(EXTSO)

#tc: autogen+configure
extern/tc/configure: extern/tc/.unpacked
	cd $(@D) && ./autogen.sh

extern/tc/Makefile: extern/tc/configure
	cd $(@D) && CXXFLAGS="$(CXXFLAGS) -w -DNDEBUG -O2" ./configure --enable-minimal --disable-debugalloc

out/allocs/libtc.$(EXTSO): extern/tc/Makefile | out/allocs
	make -C extern/tc -j $(PROCS)
	cp extern/tc/.libs/libtcmalloc_minimal.$(EXTSO) $@

#tcg: bazel
out/allocs/libtcg.$(EXTSO): extern/tcg/.patched | out/allocs
	cd extern/tcg && bazel build -c opt tcmalloc //tcmalloc:libtcmalloc.so
	cp extern/tcg/bazel-bin/tcmalloc/libtcmalloc.$(EXTSO) $@

#s: rust workspace
out/allocs/libs.$(EXTSO): extern/s/.unpacked | out/allocs
	cd extern/s && cargo build --release --package smalloc-ffi
	cp extern/s/target/release/libsmalloc_ffi.$(EXTSO) $@

#yal: custom shell script
out/allocs/libyal.$(EXTSO): extern/yal/.patched | out/allocs
	cd extern/yal && ./build.sh -V
	cp extern/yal/yalloc.so $@

########################################################################
# BENCHMARKS: redis, rocksdb and lean's binaries are collected into    #
# out/bench; lean's workload (the library sources its run compiles)    #
# and leanpkg's sources stay working state in the tree; lua, linux     #
# and mathlib are fetch-only - building them IS the benchmark.         #
########################################################################
out/bench:
	mkdir -p $@

# one redis build produces server, cli and benchmark
out/bench/redis-server out/bench/redis-cli out/bench/redis-benchmark &: extern/redis/.unpacked | out/bench
	make -C extern/redis $(redis_ENV) -j$(PROCS)
	cp -f extern/redis/src/redis-server extern/redis/src/redis-cli extern/redis/src/redis-benchmark out/bench/

# rocksdb: musl defines neither _POSIX_C_SOURCE nor _XOPEN_SOURCE by default,
# which makes rocksdb allocate its cache shards with plain malloc.
# db_bench is built shared (RUNPATH $ORIGIN) and needs its SONAME beside it.
# The patch step tolerates an already-patched tree (warm collect): -N skips
# applied hunks but exits 1, so failure falls back to a reverse-dry-run probe.
out/bench/db_bench out/bench/librocksdb.so.11.1 &: extern/rocksdb/.unpacked patches/rocksdb_cacheline_alloc.patch | out/bench
	patch -d extern/rocksdb -p1 -N -r- < patches/rocksdb_cacheline_alloc.patch || \
	  patch -d extern/rocksdb -p1 -r- -R --dry-run < patches/rocksdb_cacheline_alloc.patch >/dev/null 2>&1
	make -C extern/rocksdb $(rocksdb_ENV) -j$(PROCS)
	cp -f extern/rocksdb/db_bench extern/rocksdb/librocksdb.so.11.1 out/bench/

# lean: cmake; the build stays in the tree (its bin/ is the freshness unit).
# The patch step tolerates an already-patched tree (see rocksdb).
lean_CMAKE_FLAGS = -DCUSTOM_ALLOCATORS=OFF -DLEAN_EXTRA_CXX_FLAGS="-w" -DCMAKE_POLICY_VERSION_MINIMUM=3.5

extern/lean/library/init/version.lean: extern/lean/.unpacked patches/lean.patch
	patch -d extern/lean -p1 -N -r- < patches/lean.patch || \
	  patch -d extern/lean -p1 -r- -R --dry-run < patches/lean.patch >/dev/null 2>&1
	env CC=gcc CXX="g++" cmake -S extern/lean/src -B extern/lean/out/release $(lean_CMAKE_FLAGS)

extern/lean/bin/lean: extern/lean/library/init/version.lean
	make -C extern/lean/out/release -j$(PROCS) bin_lean

out/bench/lean: extern/lean/bin/lean | out/bench
	cp -f extern/lean/bin/lean out/bench/
