# HeapHopper per-allocator configs

HeapHopper's tracer needs the allocator under analysis as a shared
library implementing the C allocator API plus its internal layout
constants. A config is a YAML file named `<alloc>.yaml` in this
directory; without one the allocator is reported as `not analyzable`
by `../run-heaphopper.sh`.

## Config requirements

- Fully explicit: upstream `parse_config()` follows only ONE
  `global_config` level, so a config that inherits two levels silently
  misses keys (observed: `KeyError: chunk_fill_size`). Copy the union
  of upstream's `tests/analysis.yaml` and the how2heap example, then
  override the allocator-specific values.
- `allocator`/`libc`/`loader` are resolved to absolute paths; use
  absolute paths on the host for a machine-specific library. A config
  may use these placeholders, which `run-heaphopper.sh` fills in when
  installing the config into the tool tree:
  - `allocator: /alloc.so` — the target library, rewritten to
    `out/allocs/lib<alloc>.so`
  - `@LIBC@` / `@LOADER@` — the host's own libc/loader, resolved via
    `ldd` at run time (used by `sys.yaml`, so the config works on any
    glibc arch instead of pinning one distro's paths)
- The harness program is upstream's how2heap fastbin_dup: a
  glibc-chunk-model program. Configs are meaningful for allocators
  with glibc-style inline chunk metadata; an allocator without inline
  headers does not fit the corruption model

