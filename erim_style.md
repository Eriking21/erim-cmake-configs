<!--
    This project is licensed under the Apache License, Version 2.0.
    See the LICENSE file for details.
    Developer: Erivaldo Jair Xavier Mate (ErimCompany)
-->

# Erim Style Guide (`erim_style.md`)

Guia oficial de arquitetura, estilo C++23, organização de diretórios e convenções de build dos projetos **ErimCompany** (`erim-*`).

---

## 1. Convenções de Código C++23

- **Padrão:** C++23 (`CMAKE_CXX_STANDARD 23`, `CMAKE_CXX_EXTENSIONS OFF`), compilado preferencialmente com **Clang + Ninja** e flags estritas `-Wall -Wextra -Wpedantic -Werror`.
- **Structs & Unions (ISO C++23 `-Wpedantic` clean):**
  - Usar **`union` anónima dentro de uma `struct` nomeada** (ex.: `struct alignas(8) Unit { union { uint64_t u64; ... }; };`) em vez de unions cruas ou structs auxiliares soltas no escopo global — mantém tipo trivial/aggregate (`Unit{.u64 = 0u}`) com métodos próprios.
  - Qualquer **`struct` anónima dentro de uma `union` anónima DEVE ter uma instância nomeada** (ex.: `union { uint64_t raw; struct { uint32_t lo; uint32_t hi; } parts; };`), evitando a extensão GNU de anonymous struct (que falha em `-Wpedantic -Werror`) e evitando declarar structs nomeadas no escopo global.
- **Gestão de Recursos (Zero-Cost RAII & `erim::remember_to` de `erim-primitives/raii.hpp`):**
  - **Construção infalível:** usar **zero-cost RAII** direto (destrutor determinístico inline, sem `bool active` nem exceções).
  - **Construção falível (handles, FDs, pipes, tokens, buffers):** validar o erro primeiro e registar imediatamente o cleanup por referência (`T&`) com **`erim::remember_to<callback>`** (evitando duplicação de `close`/`CloseHandle`/`free` em múltiplos `if (...) return err;`):
    ```cpp
    int fd = ::open(path, O_RDONLY);
    if (fd == -1)
        return error;
    erim::remember_to<::close, erim::only_if(true), decltype(fd)> _guard(fd);
    ```
    Suporta funções livres (`callback(val)`), métodos por valor (`(val.*cb)()`) e por ponteiro (`(val->*cb)()`), além de eliminação em compile-time via `erim::only_if(cond)`.
- **Casts:** usar **C-style casts** (`(int)x`, `(DWORD)len`, `(LPWSTR)&msg`, `(unsigned char)c`). Evitar `static_cast`, `reinterpret_cast`, `const_cast` e `dynamic_cast`.
- **Pré-processador (`#`):**
  - **Nada de constantes C-style (`#define`)** — usar `constexpr`, `inline constexpr` ou `enum`.
  - **`#if` / `#ifdef` apenas** para:
    1. Condicionar inclusão de headers de sistema operacional (ex.: escolher `*.win.hpp` vs `*.unix.hpp` vs `*.rtos.hpp` / `*.esp32.hpp` num header agregador), ou
    2. Condicionar capacidades de CPU/arquitetura (ex.: `__SIZEOF_INT128__`, instruções SIMD) ou perfis de memória embarcada (`ERIM_TLS_EMBEDDED`).
  - Não usar `#ifdef _WIN32` / `#ifdef ESP_PLATFORM` no meio da lógica de funções: separar por ficheiros `.win.`, `.unix.`, `.rtos.` e `.esp32.`.
- **Formatação:** seguir estritamente o [`.clang-format`](.clang-format) deste repositório:
  - `ColumnLimit: 80`, `IndentWidth: 4`, `UseTab: Never`
  - `NamespaceIndentation: All`
  - `BraceWrapping.AfterNamespace: true`, `BraceWrapping.BeforeElse: true`
  - `AlignConsecutiveAssignments: Consecutive`
  - `SortIncludes: Never`, `IncludeBlocks: Preserve`

---

## 2. Separação Multiplataforma (`.win.` / `.unix.` / `.rtos.` / `.esp32.`)

A separação de código específico de sistema operacional / RTOS é feita por sufixo no nome do ficheiro e filtrada automaticamente por [`platform.cmake`](platform.cmake), [`build_targets.cmake`](build_targets.cmake) e [`cxx_modules.cmake`](cxx_modules.cmake):

| Ficheiro | Incluído em |
| --- | --- |
| `*.win.cpp` / `*.win.hpp` | Apenas Windows (`WIN32`) |
| `*.unix.cpp` / `*.unix.hpp` | Apenas Linux / macOS / Unix (desktop, `NOT WIN32` e `NOT ERIM_RTOS` / `ESP_PLATFORM`) |
| `*.rtos.cpp` / `*.rtos.hpp` | RTOS genérico (`ERIM_RTOS` ou `ESP_PLATFORM`: FreeRTOS, LwIP, Zephyr, STM32, RP2040, ESP32) |
| `*.esp32.cpp` / `*.esp32.hpp` | Apenas ESP-IDF (`ESP_PLATFORM`: TRNG `esp_fill_random`, `esp_timer`, aceleradores hardware, PSRAM). Sobrepõe-se automaticamente ao `*.rtos.*` com o mesmo nome base |
| `*.common.cpp` / `*.cpp` | Todas as plataformas |

- Em alvos `ESP_PLATFORM` ou `ERIM_RTOS`, `erim_set_build_targets` converte automaticamente targets `SHARED` (`shared.cpp`) em bibliotecas `STATIC`.
- **Headers públicos** (`includes/*.hpp`) não devem expor `<windows.h>`, headers POSIX nem headers ESP-IDF/FreeRTOS diretamente.
- Quando um header precisa de especialização por SO, usar um único bloco `#if defined(ESP_PLATFORM)` / `#elif defined(ERIM_RTOS)` / `#elif defined(_WIN32)` / `#else` apenas para escolher `#include "<modulo>.<plat>.hpp"`.

---

## 3. Auto-geração de Targets (`build_targets.cmake`)

Os projetos devem usar `erim_set_build_targets("srcs")` de [`build_targets.cmake`](build_targets.cmake) em vez de listar targets manualmente.

O helper percorre `srcs/` recursivamente, filtra `.win.` / `.unix.` automaticamente e cria um target com o nome da pasta (ou `${PROJECT_NAME}` na raiz de `srcs/`) conforme o ficheiro entry point:

| Entry point | Target gerado |
| --- | --- |
| `main(.win\|.unix)?.cpp` | `add_executable(<nome>)` |
| `shared(.win\|.unix)?.cpp` | `add_library(<nome> SHARED)` |
| `static(.win\|.unix)?.cpp` ou `lib(.win\|.unix)?.cpp` | `add_library(<nome> STATIC)` |
| `object(.win\|.unix)?.cpp` | `add_library(<nome> OBJECT)` |

Regras importantes:
- Cada pasta de target deve ter **no máximo 1 entry point** após o filtro de SO.
- Sub-targets aninhados são suportados: os ficheiros de um sub-target são excluídos automaticamente do target pai.
- Um `<pasta>/config.cmake` opcional é carregado na 3.ª passagem (após todos os targets existirem), recebendo `${erim_target_name}`.
- A lista de targets criados é exportada em `${ERIM_BUILD_TARGETS}`.

---

## 4. Tipos de Projeto & Estrutura de Pastas

### 4.1. Nomenclatura e Saída
- **Nomes no filesystem e GitHub (repositórios, pastas, submodules, ficheiros e binários `.exe`/`.dll`):** **`kebab-case`** (`-`) — ex.: `erim-snapshot`, `erim-snapshot.dll`, `erim-scada-m.exe`, `events-eev.dll`.
- **Identificadores dentro dos ficheiros (C++ namespaces, módulos, funções, macros e targets CMake):** **`snake_case`** (`_`) — ex.: `erim::snapshot`, `erim_snapshot`, `ERIM_SNAPSHOT_*`.
- **Estrutura padrão de módulos (3 blocos):** `driver/` (base + plugin com `driver/CMakeLists.txt` próprio, consumido via repo irmão ou `SPARSE_PATHS "driver"`), `cli/` e `gui/`.
- Compilação local (`clang-debug` / `clang-native`): gera binários na pasta partilhada do workspace **`../bin/`** (via `ERIM_OUTPUT_DIR`).
- Drivers/plugins (`VirtualDevice`): saída em **`../bin/drivers/`**.
- **Plugins por projeto (`audits/` e `benchmarks/`):**
  - `<repo>/audits/*.cpp`: plugins específicos de auditoria do projeto (descobertos automaticamente pelo `erim-driver-audit` via `erim_add_audit_plugins`, viram `--<nome>`). Regras globais do ecossistema ficam em `erim-driver-audit/plugins/`.
  - `<repo>/benchmarks/*.cpp`: plugins de benchmark/stress específicos do projeto (descobertos automaticamente pelo `erim-bench` via `erim_add_benchmark_plugins`, compilados em `../bin/plugins/<nome>.dll`).
- Distribuição portátil (`ERIM_PORTABLE_DIST=ON`, static CRT `/MT` no Windows): saída em **`dist/<preset>/`**.

### 4.2. Apps / Utilitários CLI & GUI
Exemplos: `erim-ftp`, `erim-mms`, `erim-musa`, `erim-scada-m`, `erim-login`, `erim-git-share`.

```text
erim-<projeto>/
├── CMake/
│   └── compiler_options.cmake
├── dependencies/
│   └── erim_cmake_configs/       # submodule shallow (--depth 1) via git_submodules.cmake
├── includes/
│   ├── cli.hpp                   # erim::cli (argumentos e help)
│   ├── colors.hpp                # erim::ui (ANSI: banner, step, ok, warn, error)
│   └── platform.hpp              # fronteira OS-agnóstica
├── resources/
│   └── erim_<projeto>.rc         # VS_VERSION_INFO (CompanyName = "ErimCompany")
├── scripts/
│   ├── local_build.ps1
│   ├── install.ps1
│   └── build_msi.ps1             # opcional (com installer/*.wxs)
├── srcs/
│   ├── main.cpp                  # entry point -> auto-gera executável via build_targets.cmake
│   ├── cli.cpp
│   ├── platform.common.cpp
│   ├── platform.win.cpp
│   └── platform.unix.cpp
├── .clang-format
├── .gitignore
├── .gitmodules
├── CMakeLists.txt
├── CMakePresets.json             # clang-debug, clang-native, win64, win32, unix64, unix86
├── LICENSE
└── README.md
```

### 4.3. Bibliotecas Base & Módulos C++23
Exemplos: `erim-primitives`, `erim-snapshot`, `erim-tickets`, `erim-concurrency`.

Carregadas via [`cxx_modules.cmake`](cxx_modules.cmake) (como `OBJECT` em `cxx_modules/` ou `dependencies/`):
- `*.ixx` / `*.cppm`: interface do módulo (`export module <nome>;`).
- `*.hxx`: cabeçalho de re-exportação incluído dentro de `export { #include "<nome>.hxx" }` (também utilizável via `#include` clássico).
- `config.cmake`: flags e dependências específicas do módulo (`${cxx_module_name}`).

---

## 5. Presets CMake Padrão (`CMakePresets.json`)

- **Obrigatório em todo repositório `erim-*`** (regra de **projeto**, não auditada pelo plugin por-ficheiro `--erim-style`, que só inspeciona `.cpp/.hpp/.h/.hxx/.ixx/.c`).
- Definir sempre **ambos** `"CMAKE_C_COMPILER": "clang"` e `"CMAKE_CXX_COMPILER": "clang++"` nos presets — nunca omitir `CMAKE_C_COMPILER` no Windows (evita que o CMake caia no MSVC `cl.exe` para C e falhe com `C1902`).
- Configurar e compilar sempre via preset (`cmake --preset clang-native && cmake --build --preset clang-native` ou `clang-debug`), em vez de invocar `cmake -S ... -B ... -G Ninja` manualmente.

| Preset | Build | Arquitetura | Saída |
| --- | --- | --- | --- |
| `clang-debug` | Debug | `-march=native` | `../bin` |
| `clang-native` | Release (`-O3`) | `-march=native` | `../bin` |
| `win64` | Release portátil (`/MT`) | `x86-64` | `dist/win64` |
| `win32` | Release portátil (`/MT`) | `i686` | `dist/win32` |
| `unix64` | Release portátil (`-m64`) | `x86-64` | `dist/unix64` |
| `unix86` | Release portátil (`-m32`) | `i686` | `dist/unix86` |

---

## 6. Convenções de CLI e Interface de Terminal

- Ativar ANSI/UTF-8 no arranque com `erim::ui::enable_ansi()` (implementação Windows/Unix separada em `platform.win.cpp` / `platform.unix.cpp`).
- Usar helpers uniformes em `namespace erim::ui`: `banner(...)`, `step(...)`, `ok(...)`, `warn(...)`, `error(...)`.
- Separar parsing de argumentos e ajuda em `namespace erim::cli` (`includes/cli.hpp` + `srcs/cli.cpp`).
- Quando o comando opera sobre nomes de contas/alvos, suportar **wildcards (`*`, `?`) case-insensitive** e listas separadas por vírgula ou espaço (ex.: `erim_dev*`, `erim_dev6,erim_dev7`).

---

## 7. Checklist Antes de Commit

1. **Formatação:** `clang-format -i` aplicado a todos os `.hpp` / `.cpp` com o `.clang-format` deste repositório.
2. **Sem C++ casts:** grep por `_cast<` em `includes/` e `srcs/` devolve **0 ocorrências**.
3. **Pré-processador limpo:** grep por `^\s*#` confirma **0 `#define` de constantes** e `#if`/`#ifdef` restritos apenas a inclusão de headers de SO ou CPU.
4. **Presets e build limpo:** `CMakePresets.json` presente com `CMAKE_C_COMPILER: "clang"` e `CMAKE_CXX_COMPILER: "clang++"`; `cmake --preset clang-native && cmake --build --preset clang-native` compila com **0 warnings** (`-Werror`).
