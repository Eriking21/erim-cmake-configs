---
name: erim-hotlib-driver
description: >-
  Create, migrate, audit, and benchmark ERIM Hotlib v2 protocol/device driver
  DLLs (abi=2, .erim manifest, pure-Ticket ServiceId::Io + TIMER_POOL, zero
  spinlocks, zero getaddrinfo, zero DLL->DLL imports). Use whenever building a
  new erim-* driver, migrating a legacy ABI v1 driver, or fixing Hotlib v2
  contract violations.
---

# ERIM Hotlib v2 Driver Runbook

Use **`C:\Users\erim\Documents\erim_projects\erim-dns`** as the golden reference repository for layout, CMake, manifest, tests, and benchmarks.

## 1. Standard Repository Layout

```text
erim-<proto>/
├── CMakeLists.txt                   # Default ERIM_OUTPUT_DIR="${PROJECT_SOURCE_DIR}/bin"
├── CMakePresets.json                # version 8, Ninja, clang-debug/clang-native, explicit clang + clang++
├── driver/
│   ├── CMakeLists.txt               # erim_<proto>_headers INTERFACE + erim_set_build_targets("srcs")
│   ├── includes/
│   │   ├── <proto>_driver.hpp       # POD structs, <Proto>Lib with LibSlot<"op", Req> (no SnapsT)
│   │   └── <proto>_wire.hpp         # Pure C++23 zero-dependency codec (overflow-safe, bounds-checked)
│   └── srcs/<proto>/
│       ├── config.cmake             # erim_configure_driver, .def on WIN32, ws2_32/iphlpapi if needed
│       ├── <proto>.def              # EXPORTS erim_lib_query (ONLY symbol exported)
│       ├── tcp_sock|udp_sock.{hpp,win.cpp,unix.cpp}
│       └── shared.cpp               # SingleWriter pool, kExports, kErimHotManifest, erim_lib_query
├── tests/
│   ├── CMakeLists.txt
│   └── test_<proto>_driver.cpp      # Codec unit tests + loopback mock via SysStoreInit/SysInstallDriver
└── benchmarks/
    └── <proto>-bench.cpp            # Auto-discovered by erim-bench/CMakeLists.txt
```

## 2. Non-Negotiable Architecture Rules

- **ABI v2 only:** export ONLY `extern "C" const erim::ErimLibDesc* erim_lib_query(erim::hotlib::HotVersionBlock*) noexcept`, attach `[[gnu::section(".erim"), gnu::used]] kErimHotManifest` with `erim::make_hot_manifest<erim::kHotFlagDeviceDriver, ...>()`, and use `kDeclOf<>`.
- **Callback signature:** always `(void* ctx, Ticket* tk) noexcept` casting `(MyVirtualDevice*)ctx`. NEVER use `snaps.dev->pull()`.
- **Zero locks / zero spinlocks:** put mutable state, cache, and inflight slot arrays inside a dedicated `PoolKind::SingleWriter` pool (`"<proto>"`). For read fast-paths, use a **single-attempt** seqlock (fall through on odd `seq`, never loop/spin).
- **Pure-Ticket async I/O:** drive TCP/UDP via `ServiceId::Io` (`IoRegister`, `IoConnect`, `IoRead`, `IoWrite`, `IoSendTo`, `IoRecvFrom`, `IoUnregister`). Attach a `TIMER_POOL` delay (`CoreTask::Wait` + `set_delay_ms`) per stage with a monotonic `gen` counter so stale timers are ignored cleanly.
- **Zero blocking DNS / zero DLL->DLL links:** use `inet_pton` fast-path inline for IP literals; resolve hostnames asynchronously via header-only `erim-dns/driver/includes/dns_driver.hpp` (`HostResolver`). Never call `getaddrinfo()`, `WSAPoll()`, `::poll()`, `::select()`, `Sleep()`, `WaitOnAddress()`, `std::atomic::wait()`, `CreateFileW()`, `fopen()`, or `std::filesystem::weakly_canonical()`.
- **ERIM style:** follow `erim-cmake-configs/erim_style.md` (C-style casts only, no `#define` constants, `kebab-case` repos/binaries, `snake_case` C++ identifiers, `-Wall -Wextra -Wpedantic -Werror`).

## 3. Windows & Test Pitfalls

1. **Always load MSVC env in `cmd /c`:**
   `cmd /c 'call "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat" >nul && ...'`
2. **Parallel builds:** use `ERIM_OUTPUT_DIR="${PROJECT_SOURCE_DIR}/bin"` or `--target <driver>` so parallel builds never overwrite shared `bin/erim-unified-core.dll` or `bin/plugins/*.dll`.
3. **E2E tests:** call `erim::hotlib::install` + `erim::hotlib::load("erim-unified-core", ...)` **before** `pool(...).start()`, call `SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX)`, isolate sandbox dirs by PID, and keep `std::string` alive across `Routine::deliver()` (never pass `.string().c_str()` temporaries into `SysPathReq`).
4. **Windows IOCP:** create sockets with `WSASocketW(..., WSA_FLAG_OVERLAPPED)`, set `FIONBIO = 1`, and `bind()` to an ephemeral local port (`0`) before calling `ConnectEx` (`IoConnect`) or `WSARecvFrom` (`IoRecvFrom`).
5. **No `WaitOnAddress` in tests:** wait on `std::atomic<uint32_t>` completion flags with bounded 1 ms `sleep_for` polling + timeout (e.g. 5000 ms), never `pool_slot_wait`.
6. **Benchmarks:** always place benchmarks in `<repo>/benchmarks/<name>.cpp` and run `bin\erim-bench.exe --plugins bin\plugins` (never write ad-hoc scratch benchmarks).

## 4. Mandatory Verification Gates

Run all 5 before committing:

```powershell
# 1. Build with preset (0 warnings under -Wall -Wextra -Wpedantic -Werror)
cmd /c 'call "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat" >nul && cmake -S . --preset clang-native && cmake --build .build\clang-native'

# 2. Standalone test (loopback mock + offline SysInstallDriver audit gate)
$env:PATH = "$PWD\bin;$env:PATH"; & .\.build\clang-native\tests\test_<proto>_driver.exe

# 3. Manifest & binary PE64 audit
$AUDIT = "C:\Users\erim\Documents\erim_projects\erim-scada-m\bin\drivers\erim-driver-audit.exe"
& $AUDIT bin\drivers\<proto>.dll --inspect-manifest   # expect [MANIFEST-OK] abi=2
& $AUDIT bin\drivers\<proto>.dll                      # expect [CLEAN] (0 violacoes)

# 4. Preset check
& $AUDIT . --check-presets                            # expect 1 CLEAN

# 5. Source plugin audits
& $AUDIT driver --erim-style --no-pool-bypass --no-stdio --hotlib-contract --async-lifetime --vec-snap-safety --driver-security --noexcept-safety
```
