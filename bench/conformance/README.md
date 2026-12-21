# Conformance tests

One small program per allocator behavior that ISO C, POSIX, or common
practice requires to work. Each program exercises one behavior of the
malloc API family and reports its outcome through its exit code:

- exit 0: the behavior works
- exit 77: the behavior does not apply here (clean skip, e.g. an
  extension entry point that the allocator does not provide)
- exit 1 or a crash: the allocator mishandles the behavior

The runner (bench.sh, testsuite "conf") records every outcome per
allocator, prints a `CONF-FAIL <allocator> <test>: <reason>` line for
every deviation, and summarizes at the end of the job.
