# ERIM Workspace Guardrails

- **CMake presets mandatory:** Every CMake repo must have `CMakePresets.json` (version 8, Ninja) with explicit `"CMAKE_C_COMPILER": "clang"` and `"CMAKE_CXX_COMPILER": "clang++"`. Validate with `erim-driver-audit.exe <path> --check-presets`.
- **Benchmarks via `erim-bench`:** Always add benchmarks as `<repo>/benchmarks/<name>.cpp` (auto-discovered by `erim-bench/CMakeLists.txt`) and run `bin\erim-bench.exe --plugins bin\plugins`. Do not write ad-hoc scratch benchmark scripts.
- **No spinlocks in drivers:** Do not use `std::atomic_flag` spinlocks, `compare_exchange` spin loops, empty `while (...) {}`, `SwitchToThread`, or `_mm_pause`. Use `PoolKind::SingleWriter` + `ServiceId::Io` + `TIMER_POOL` with generation checks, or single-attempt seqlock reads.
- **Hotlib v2 context & leaf-driver invariants:** Receive `void* ctx` (`DriverVirtualDevice*`) in exported callbacks — never `snaps.dev->pull()`. Do not call `getaddrinfo()`, `std::filesystem::weakly_canonical()`, `Sleep()`, `WaitOnAddress()`, or link DLL->DLL (`erim-unified-core.dll` / `dns.dll`). Use `inet_pton` + optional header-only `DnsLib` via `HostResolver`.
- **Windows shell & builds:** PowerShell 5.1 (no `&&`/`||`). Load `vcvars64.bat` inside `cmd /c` for builds. Use UTF-8 no-BOM for file edits.
- **Git hygiene:** Never commit untracked `dependencies/erim_primitives` directories (use explicit paths or `git add -u`). Follow `erim-cmake-configs/erim_style.md`.
