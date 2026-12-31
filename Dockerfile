ARG platform=ubuntu

FROM ubuntu:24.04 AS ubuntu
RUN apt-get update && apt-get install -y --no-install-recommends build-essential git \
  clang lld gn llvm python-is-python3 unzip dos2unix bc libgmp-dev wget \
  cmake python3 python3-six ruby ninja-build libtool autoconf sed ghostscript patchelf \
  time curl automake libatomic1 libgflags-dev libsnappy-dev \
  zlib1g-dev libbz2-dev liblz4-dev libzstd-dev libreadline-dev \
  pkg-config flex bison libelf-dev
# ci: GHA ships a path-attached AppArmor profile for /usr/bin/gs - run the copy instead
RUN cp -L /usr/bin/gs /usr/local/bin/gs
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain 1.87.0
ENV PATH="/root/.cargo/bin:${PATH}"
# ci: GHA overrides HOME in container steps - pin the rustup homes so cargo finds its toolchain
ENV RUSTUP_HOME=/root/.rustup CARGO_HOME=/root/.cargo
# Install bazel
RUN apt-get install -y --no-install-recommends gnupg
RUN curl -fsSL https://releases.bazel.build/bazel-release.pub.gpg | gpg --dearmor > bazel.gpg
RUN mv bazel.gpg /etc/apt/trusted.gpg.d/bazel.gpg
RUN echo "deb [arch=amd64] http://storage.googleapis.com/bazel-apt stable jdk1.8" > /etc/apt/sources.list.d/bazel.list
RUN apt-get update && apt-get install -y bazel-8.8.0
RUN ln -sf /usr/bin/bazel-8.8.0 /usr/bin/bazel

FROM fedora:44 AS fedora
RUN dnf -y --quiet --nodocs install gcc-c++ clang lld gn llvm unzip \
  dos2unix bc gmp-devel wget cmake python3 python3-six ruby ninja-build libtool patchelf \
  autoconf git patch time sed ghostscript libatomic libstdc++-static which \
  gflags-devel readline-devel snappy-devel cargo flex bison elfutils-libelf-devel procps-ng zstd
# ci: GHA ships a path-attached AppArmor profile for /usr/bin/gs - run the copy instead
RUN cp -L /usr/bin/gs /usr/local/bin/gs
# ci: the package set bumps libzstd past the base's CLI and a broken CLI kills actions/cache saves (no gzip fallback) - align the pair, keep it only if it runs
RUN dnf -y --quiet upgrade zstd libzstd \
  && echo t | zstd | zstd -d >/dev/null 2>&1 \
  || dnf -y --quiet remove zstd
# Install bazel (official release binary, pinned)
RUN wget -q -O /usr/bin/bazel https://github.com/bazelbuild/bazel/releases/download/8.8.0/bazel-8.8.0-linux-x86_64 \
  && chmod +x /usr/bin/bazel

FROM alpine:3.24 AS alpine
RUN echo "@testing http://nl.alpinelinux.org/alpine/edge/testing" >> /etc/apk/repositories
RUN apk update
RUN apk add --no-cache bash
RUN apk update && apk add -q clang lld ninja gn llvm unzip dos2unix bc gmp-dev cmake python3 py3-six ruby \
  automake gawk samurai libtool git build-base linux-headers autoconf patchelf \
  sed ghostscript libatomic gflags-dev readline-dev snappy-dev cargo \
  flex bison elfutils-dev tar zstd
# ci: GHA ships a path-attached AppArmor profile for /usr/bin/gs - run the copy instead
RUN cp -L /usr/bin/gs /usr/local/bin/gs
RUN apk add -q bazel@testing
