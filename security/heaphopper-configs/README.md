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

## Derived configs

The tracer loads the target .so into angr and hooks its real
malloc/free, and the harness's corruption primitive is a UAF write of
header_size bytes into a freed chunk's user memory. So a config is
meaningful exactly when free() leaves trusted state in the freed
chunk. Classification of all 30 allocator archives:

- **Plain inline freelist**: tc, sc, ff, tbb, rp, sg, kp, lf
- **Inline but encoded**: mi, mi2, mi3, pa, sn
- **Inline header before user memory**: scudo
- **Out-of-band metadata - no config**: dh, fg, gd, hd, hm, hml, iso,
  je, mesh, nomesh, mng, sm, tcg, yal, lp

