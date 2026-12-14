# Changelog

All notable changes to Ryn are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses a `0.x` version
sequence: minor releases may change language details while the compiler is pre-1.0.

## [0.1.29] — 2026-12-15 — unions and a friendlier installer

### Added

- `union` declarations: fields share one storage (largest field wins), so reading a different
  field reinterprets the bytes — for FFI structures and bit punning (`u32` <-> `f32`, halves of
  a word). A literal initializes at most one field (or none, for the zero union); fields must be
  scalars or raw pointers (no owned or destructor types, no structures or arrays — their cell
  layout is not byte overlap). One field may carry a default value, written by a literal with
  no initializer. Unions are generic (`union Slot<T>`) since this change; they still take no
  destructors. `sizeof` and `#[repr(C)]` embedding use the C layout. Diagnostics:
  `R0261` (empty union), `R0263` (field type), `R0264` (literal field count), `R0265` (spread).

### Changed

- The Linux installer (`install.sh`) makes sure the install directory ends up on `PATH`: it
  teaches `~/.profile` (creating it when missing), existing `~/.bashrc`/`~/.zshrc` and fish's
  `config.fish`, all idempotently; when none of that is writable it asks at the terminal
  before falling back to a sudo symlink in `/usr/local/bin`, and otherwise prints the exact
  `export PATH=...` line. Install directories are also created up front (with the same sudo
  question on permission errors), so a permissions problem fails fast and clearly instead of
  aborting mid-install.

## [0.1.28] — 2026-12-14 — loop hoisting in for loops and linear vector iteration

### Fixed

- Iterating a vector with `for x in vec` no longer takes each element from the front
  (`Vec::Take` at index 0 shifted the rest of the buffer every iteration, making the loop
  O(n^2) — a 20M-element loop effectively hung). Elements are now read by index; only
  move-only elements (whose type has a destructor) still take, because an index read
  would clone them instead of moving them out.

### Changed

- Performance: loop vector hoisting (data pointer + length in registers for a loop that only
  indexes, sets and measures one local vector) now also applies to `for` loops, and one-cell
  scalar locals of a function inlined as statements keep their value in a callee-saved
  register for the body, like its parameters.

## [0.1.27] — 2026-12-14 — windowless rendering support

### Added

- `std::window::Window::closed(width, height)`: a window with no connection behind it
  (`is_open` is false, every operation a no-op, dimensions as given), for renderers that
  draw into a caller-owned framebuffer — their own swapchain — and reuse window-shaped
  APIs without opening a window.

## [0.1.26] — 2026-12-14 — Self, field defaults and operator methods

### Added

- `Self` inside an `extend` block is the extended type: usable in method signatures
  (parameters and results) and in structure literals (`Self { ... }`), including in generic
  `extend<T>` blocks, where it is the instantiated type. Outside an `extend` block `Self`
  remains an unknown type (`R0230`).
- Operator methods `index_set` and `call` complete the operator set: `obj[i] = v` (and compound
  assignment through the index) calls `index_set` when present, and `obj(args)` calls the `call`
  method of a structure local, in expression and statement position. Without those methods the
  syntax keeps its existing meanings.
- Structure fields may declare a default value (`x: i32 = 0`): a literal that omits the
  field uses the default expression (explicit initializers and `..base` spread win over
  it), in ordinary and constant contexts, and `#[derive(Default)]` keeps declared defaults
  instead of zeroing those fields. A field without a default is still required.

## [0.1.25] — 2026-12-14 — deeper inlining and hoisted loop vectors

### Changed

- Performance: the inliner now expands calls two levels deep (the depth guard is a counter,
  not a flag), and a one-cell inlined parameter keeps its value in a callee-saved register
  for the body (saved before the arguments, written back to its cell at the end), so its
  reads need no load. `fib(40)` drops from 0.51 s to about 0.40 s on the development
  machine (was 0.51 s before self-inlining; the register parameters alone take roughly
  half of the remaining gain).
- Performance: a loop that only indexes, sets and measures one local vector hoists the
  vector's data pointer and length into registers for the whole loop. Any other call, a
  write or drop of the vector, a second vector, or a return inside the loop keeps the
  header loads (the analysis is deliberately conservative). The sieve improves by a few
  percent more.

## [0.1.24] — 2026-12-14 — escaping closures and packed scalar vectors

### Added

- Escaping closures: a capturing lambda used where a `fun` type is expected — passed to a
  higher-order function, returned from a factory (directly or through a bound local), stored
  in a field or vector, bound with an annotation, or kept in a lazy iterator adapter — becomes
  a closure value: a tagged heap block (wrapper code pointer plus the captured values, owned
  ones moved in). Indirect calls through function pointers carry the env as a hidden first
  argument (0 for plain functions, whose values are generated wrappers), selected at run time
  by the tag bit; `extern "C"` function pointers keep the old convention. Env blocks are
  not freed yet (function values have no drop glue), so creating closures in a loop leaks
  one small allocation per closure until that lands.
- An untyped lambda that captures nothing is now a plain function value: passing
  `apply(21, x => x * 2)` to a `fun` parameter, binding `f: fun(i32) -> i32 = x => x + 1`, or
  storing it in a lazy iterator adapter registers it as a real function at the use site.

### Changed

- Performance: the native backend now packs plain-scalar `Vec` buffers at the element's own
  width (`u8`/`i8`/`bool` at 1 byte, `i16`/`u16` at 2, `i32`/`u32`/`char`/`f32` at 4; every
  other element type keeps 8-byte cells), and slice descriptors carry the element stride in
  bytes (data pointer, length, stride), so slices of packed vectors and slices of fixed
  arrays share one indexing path. The sieve benchmark (20M-entry `Vec<u8>`) drops from
  0.42 s to 0.19 s. The inliner also expands a self-call for one level (`fib` 0.51 s to
  0.40 s): the checker allows a call of the function being checked, and generation stays
  depth-guarded, so recursion still terminates in real calls.

## [0.1.23] — 2026-12-13 — std::window and the X11 canvas backend

### Added
- Iterators work in `for` loops and drain with `count()`: `for x in v.iter().map(f) { ... }`
  pulls the iterator per iteration (consuming it, with `break` leaving the rest unread), and
  `it.count()` counts what remains. Lowered as a `While` over the same `next()` segment the
  adapters use, so lazy adapters compose with loops exactly as with `collect()`.
- `std::window` (`stdlib/std/src/window.ryn`): one window API on Linux (X11) and
  Windows (Win32) — `open`, `is_open`, `closed`, `key_pressed`, `wait_key`,
  `poll_event` (chars, wheel, resizes, destroy), `present_pixels`, `mouse_pos`,
  `mouse_buttons`, `keys_snapshot`, `has_focus`, `set_size`, `maximize_window`
  and `close`. `open` tries X11 then Win32 and never panics: with neither
  backend available the window reports closed and every operation is a no-op.
  This is the same program in a dozen lines instead of hand-written FFI:
  `mut win := window::open("Ryn", 1280, 720)` then `win.wait_key()`.
- `std::canvas` gained the matching X11 backend behind the existing API
  (`Canvas::open` falls back to X11 when Win32 is unavailable; `present`,
  `is_open` and release branch on the backend), so canvas programs build and
  run unchanged on both systems. `present_pixels` buffers must be heap
  buffers in natural order (`XDestroyImage` frees the image data, and Ryn
  arrays keep their elements in reverse raw layout).

## [0.1.22] — 2026-12-13 — Vec combinators, local closures, lazy iterators

### Added

- `Vec` combinators `map`, `filter`, `fold`, `any`, `all`, `for_each`, `find`, `take_first`, `skip`,
  `take_while`, `enumerate`, `zip`, `sum`, `min_by`, `max_by` and `sort_by`
  (`selfhost/src/middle/lower.ryn`): the argument is an untyped lambda (`x => expr`, a captured
  local is read on every application), a typed lambda, or a named function. The lowering writes
  the loop in the caller, so captured locals keep their slots; moving a capture inside the body
  is `R0240`, a predicate that does not return `bool` is `R0212`, and a lambda with the wrong
  number of parameters is `R0211`. Captures are read by reference: a body that mutates a captured
  collection through a method call (for example `sink.push(x)` in `for_each`) sees its own updates
  on later elements, and the receiver must not be resized while it is iterated. A receiver that is
  not a plain local (a field, a temporary, `&Vec<T>`, or another combinator's result) is cloned
  into a hidden local first. Combinators nest: a combinator inside a lambda body runs its loop
  per outer element, and its setup statements are spliced into the outer loop body. `find`,
  `min_by` and `max_by` return an `Option` (`None` on an empty vector), `zip` stops at the
  shorter vector, and `sort_by` orders a copy by its comparator (`take_first`, not `take`, which
  already removes an element by index).
- Local closures (`selfhost/src/middle/lower.ryn`): a lambda bound to a name — untyped
  (`f := x => x + limit`), annotated, or a typed lambda that captures — is recorded instead of
  lowered as a value, and each call `f(args)` lowers its body in the scope where it was bound,
  so captures are read on every call and moving one is `R0240`. A closure local can be passed
  to a `Vec` combinator at its definition. Returning, storing or otherwise letting a closure
  escape its function is `R0235`, as is using a capturing typed lambda as a plain function
  value; non-capturing typed lambdas keep their existing function-value meaning. Not yet:
  escaping closures with a heap environment.
- Lazy iterators (`selfhost/src/middle/lower.ryn`): `Vec::iter()` returns an iterator over a
  clone of the elements; `next()` pulls one element and `collect()` drains it into a `Vec`.
  The adapters `map`, `filter`, `take_while`, `take_first`, `skip`, `enumerate` and `zip` wrap
  an iterator and do no work until pulled, chain in any order, and stay exhausted once done
  (`take_while` included). An adapter stores its function, so it takes a named function or a
  typed lambda without captures; a capturing or untyped lambda there is `R0235` (use the eager
  combinators). Adapters are minted structures lowered inline (`next` is a setup segment), so
  no new backend code exists; `for x in it` is not accepted yet — use `next()`/`collect()`.
- Tests: `vec_combinators_map_filter_fold_any_all`, `vec_combinators_captures_for_each_and_owned`,
  `vec_combinators_find_take_skip_sum`, `vec_combinators_zip_enumerate_min_max_sort` and
  `vec_combinators_nested_in_lambda_body` in `tests/suite/collections/`, plus the
  `R0212`/`R0240`/`R0211` negatives next to them, `iter_lazy_adapters_collect` with its `R0235`
  negative, and the closure escape `R0235` negative. The suite inventory count is set to the actual
  802 entries (784 before these changes; the pinned 744 was stale).

## [0.1.21] — 2026-12-10 — Fix `sync_shadows` clobbering `RAX` on `&raw mut` call arguments

- Native backend (`selfhost/src/back/gen.ryn`):
  - Preserved `RAX` across `sync_shadows(asm, false)` in `call_named` when `last_in_rax` is true, fixing segmentation faults when passing inline `(&raw mut repr_c_struct)` as the last complex argument.
  - Fixed `shadow_address` to sync the matched shadow slot index (`found`) instead of always syncing the last entry.

## [0.1.20] — 2026-12-10 — Standard library: std::map & std::ini

- Standard library (`stdlib/std/src/`):
  - Added `std::map` (`StringMap` and `IntMap` open-addressing hash maps with automatic rehashing).
  - Added `std::ini` (`Ini::parse`, `Ini::load`, `.ini` sections + `.env` / `export KEY=VAL`, `get`, `get_i32`, `get_bool`, `save`).

## [0.1.19] — 2026-12-09 — Standard library: std::uuid, std::log, std::cli

- Standard library (`stdlib/std/src/`):
  - Added `std::uuid` (`Uuid::v4`, `Uuid::from_seed`, `Uuid::parse`, `Uuid::is_valid`, `to_string`).
  - Added `std::log` (`Logger`, `TRACE`/`DEBUG`/`INFO`/`WARN`/`ERROR`/`OFF`, ANSI colors, monotonic timestamps, global helpers).
  - Added `std::cli` (`Cli::from_args`, `Cli::parse`, `--flag`, `--key=val`, `--key val`, positionals, subcommands, `--` separator).

## [0.1.18] — 2026-12-08 — Package publish fix & language ergonomics

- Parser & interpolation (`selfhost/src/frontend/parser.ryn`, `selfhost/src/middle/lower.ryn`):
  - Optional `;` statement separators inside all control-flow and block bodies (`when true { a = 1; b = 2 }`).
  - Compound dereference assignment (`*p += 1`, `*p -= 2`, `*p *= 3`, etc.).
  - Zero-argument method and function calls in string literal interpolation (`"len={nums.len()} ans={answer()}"`).
- Standard library (`stdlib/std/src/math.ryn`):
  - Added `PI`, `TAU`, `lerp`, `smoothstep`, `deg_to_rad`, `rad_to_deg`, `abs_i32`/`min_i32`/`max_i32`/`clamp_i32`, `abs_i64`/`min_i64`/`max_i64`/`clamp_i64`.
- CLI & packaging (`selfhost/src/driver/pkg.ryn`):
  - Fixed `copy_tree` and `pack` in `ryn publish` to join directory paths with `pkg_entry_name` (`name`) instead of raw `read_dir` paths, fixing `R0439: the archive must contain Ryn sources under src/` on Windows and Linux.

## [0.1.17] — 2026-12-08 — Multiline & raw strings, Luau ergonomics, std::noise & keyboard input names

- Lexer & string literals (`selfhost/src/frontend/lexer.ryn`):
  - Triple-quoted multiline strings `"""..."""` with automatic indentation dedent.
  - Raw string literals `r"..."` and `r#"..."#`.
- Lowering & Luau-style ergonomics (`selfhost/src/middle/lower.ryn`):
  - Automatic promotion of string literals `"..."` to `String` (`OwnedString`) when `String` is expected (function arguments, struct fields, `return`, `let`, `Vec<String>`).
  - Vector literal initialization `[a, b, c]` and `[]` when `Vec<T>` is declared.
- Standard library (`stdlib/std/src/noise.ryn`, `stdlib/std/src/rng.ryn`, `stdlib/std/src/keyboard.ryn`):
  - Added `std::noise` (`hash2d`, `hash3d`, `hash2d_f32`, `hash2d_f64`, `value_noise2d`, `fbm2d`) and `rng::hash2d` / `rng::hash3d`.
  - Added `keyboard::input(name)`, `keyboard::input_pressed(name)`, `keyboard::input_released(name)`, `keyboard::axis(neg, pos)`, `keyboard::key_from_name(name)`, and public `key_code` / `key_from_code`.
- Tests:
  - Added `multiline_and_raw_strings.ryn`, `noise_hash2d.ryn`, `luau_ergonomics.ryn`, and `keyboard_input_names.ryn` in `tests/suite/sugar/`.

## [0.1.16] — 2026-12-08 — Ergonomics & syntactic sugar

- Imports (`selfhost/src/frontend/parser.ryn`, `selfhost/src/rync.ryn`):
  - Grouped module imports (`use pkg::{a, b as alias}`) and wildcard imports (`use pkg::*`).
- Control flow sugar (`selfhost/src/frontend/parser.ryn`):
  - Contextual `unless <cond> { ... } [else { ... }]`, `until <cond> { ... }`, `repeat <count> { ... }` (nest-safe), and `loop { ... }`.
- Type ergonomics & borrowing (`selfhost/src/middle/lower.ryn`):
  - Read-only methods (`len()`, `is_empty()`, `capacity()`, `first()`, `last()`, `get()`, `as_slice()`, `slice()`) and indexing (`v[i]`) directly on `&Vec<T>`.
  - Contextual `f32` literal propagation through `IndexE` (`hint_of_index`), e.g. `floats[i] < 2.25` without `as f32`.
- Tests:
  - Added regression tests in `tests/suite/sugar/` and `tests/suite/modules/grouped_and_wildcard_import/`.

## [0.1.15] — 2026-12-08 — Package isolation, auto-lock, Windows fixes & codegen optimizations

- Compiler & module system:
  - Cross-module and cross-package isolation for `struct`, `enum`, type aliases, and function aliases (`selfhost/src/middle/lower.ryn`, `selfhost/src/middle/ast.ryn`, `selfhost/src/rync.ryn`): packages exporting matching type or module names (e.g. `rynix` and `rgpu`) can now be used together without `R0220` or alias collisions.
- Codegen optimizations (`selfhost/src/back/gen.ryn`):
  - Added `RBX` as a 5th callee-saved register for hot locals (`r12`–`r15`, `rbx`).
  - Added unsigned power-of-two `Rem` (`%=`) strength reduction in registers (`and reg, mask`).
  - Raised leaf inlining limit from 32 to 48 IR nodes.
- CLI & Windows fixes:
  - Automatic `ryn.lock` creation and stale-lock refresh on `ryn check`, `ryn build`, `ryn run`, `ryn test`, `ryn bench`, and `ryn asm`.
  - Fixed `ryn test` / `ryn fmt` directory collection and self-package resolution on Windows (`fs::is_dir` before `fs::is_file`, `\`-aware basename).
  - Fixed `ryn publish` archive staging on Windows (`pkg_entry_name` + self-copy guard in `selfhost/src/driver/pkg.ryn`).
  - Fixed `install.ps1` self-update when `ryn.exe` is locked by a running process on Windows.

## [0.1.14] — 2026-12-08 — Windows parity, stdlib expansion, fmt, test & sugar

- CLI tooling:
  - `ryn fmt [--check] [path...]`: official lossless formatter (`selfhost/src/driver/fmt.ryn`), 4-space indentation, comment/string/UTF-8 safe, `--check` exits 1 when formatting is needed.
  - `ryn test [path] [--filter <name>]`: built-in `#[test]` attribute and isolated per-test runner (`selfhost/src/ryn.ryn`, `selfhost/src/frontend/parser.ryn`).
- Windows parity:
  - `std::net` (`TcpStream`, `TcpListener`, `UdpSocket`, `Dns::resolve`) via Winsock2 (`ws2_32.dll`).
  - Full `std::sync` on Windows (`JoinHandle`, `RwLock`, `Condvar`, `Barrier`, `Once`, `Local`) via Win32 `CreateThread`/`SRWLock`/`CONDITION_VARIABLE`/`TlsAlloc`.
  - Variadic `extern "C"` calls on Windows (Win64 ABI XMM+GPR float passing; `wsprintfA`/`wsprintfW` and `_snprintf` mapping).
  - `std::math::random()` on Windows via `ucrtbase!rand_s`.
- Standard library additions:
  - `std::canvas`: 2D Win32 window + `Texture` + `Color` + 2D shapes + software 3D renderer (`Vec3`, `Camera3D`, `Mesh::cube`/`pyramid`/`floor`, Z-buffer, directional lighting).
  - `std::json` (arena-based `JsonDoc`), `std::http` (`HttpResponse`, `get`, `post`), `std::sha256`, `std::rng`, `std::csv`, `std::base64`, `std::hex`, `std::args`, `std::fmt`, and `TcpStream::write_string`.
- Language & compiler improvements:
  - Multiple attributes per declaration (`#[repr(C)] #[derive(Default)]`), top-level `static_assert`, `()` unit tuple, runtime integer cast wrapping consistent with `const` (`300 as u8 == 44`).
  - `..base` struct update spread, expressions in `echo "{a + b}"` interpolation, `[a, b, ..]` array destructure rest, writable swizzles (`v.xy = other`, `v.xz += delta`).
  - `R0426` privacy check for private fields in struct literals from other modules; `shape` bound checking on `&T`/`&mut T` generic parameters; CRLF fix in `rync_prune_runtime`.

### Earlier 0.1.14 (Unreleased) work included in this release:

- GPU kernels and the SPIR-V target. `#[kernel(local = N)]` (1 to 1024) marks a free function without a result whose
  parameters are buffers, `&[T]` (read only) or `&mut [T]`, of u32, i32, u64, i64, f32 or f64. `global_id()`, `local_id()`
  and `group_id()` are u32 builtins; `barrier()` is a workgroup barrier; `atomic_add(buffer, index, value)` returns the
  value before the add; `shared name: [T; N]` declares a workgroup array, zeroed by the workgroup before the barrier.
  `rync --target spirv` and `rync check` need no `main`: the kernels are written as a SPIR-V 1.3 module with one
  GLCompute entry point per kernel. Kernels cannot print, call Ryn functions, or be called from Ryn code (`R0920` to
  `R0926`). `tests/gpu` runs the kernels on a Vulkan device with `tools/tests/test_spirv_gpu.py`.
- `&raw mut value` passed to a generic `*T` parameter infers `T` from the value (it was `R0263`).
- A field of a structure that was moved as a whole, or whose field was moved out, is `R0240` when read; before, the read
  compiled and failed at run time with a segmentation fault.

- `io::stdout_is_terminal()` answers whether standard output is a terminal (`ioctl TCGETS` on Linux, `GetConsoleMode` on
  Windows), the question the output buffer decides by; `tests/suite/output/stdout_is_terminal_for_a_pipe.ryn` runs it on a pipe.
- Standard output is buffered on Windows too, with the Linux rules (64 KiB, flushed at exit, before an error message,
  before reading standard input or starting a process, and by `io::stdout_flush()`). A console is still written at once:
  the syscall emulation answers `ioctl TCGETS` with `GetConsoleMode`. Integers are printed without `div`, and short
  writes skip `rep movsb`: 1 000 000 `echo` lines to a file on Windows take 4.96 s before and 0.038 s now (process
  wrapper left out). `tests/suite/output/print_u64_and_short_writes.ryn` checks the digit limits and every copy length.
- Borrow scalar, aggregate and custom-destructor structures with `&T` / `&mut T`; moving an owner out of a
  reference remains rejected. Guard releases local loans after their last reachable use, retains loans across
  loop backedges and `defer`, tracks reborrows and reference reassignment, and reports both conflict and loan origin.
- Mutable slices `&mut [T]`, `Vec.as_mut_slice()` and `Vec.slice_mut(start, end)`, with checked indexing and in-place
  replacement/drop. Fixed-array slices use the original stack storage, including aggregate elements. Known-source
  slice views can be bound locally; descriptor returns and structure fields still require unsupported lifetimes.
- Windows startup parses arguments and imports `shell32` only for programs using argument builtins. It uses the
  Windows stack guarantee without allocating an unused Linux signal stack, retains the exception handler, and
  exits directly through `ExitProcess` after main's cleanup. Constant echo/template fragments share one write.
- x86-64 integer multiplication by constants uses immediate `imul`, single `lea` for 3/5/9 and shift plus add/subtract
  for `2^k +/- 1`, preserving sign, width, wrapping and operand evaluation. Benchmark sources and a paired
  five-series / 100-launch runner record checked outputs and all process/computation samples.
- The native source-suite runner also runs directly on Windows, without Wine or POSIX `resource`.

## [0.1.13] — 2026-10-12 — Registers, AArch64, variadic C calls, sugar and gamedev

- Native language fixes (2026-10-13): move custom-destructor values into enum payloads from locals and calls,
  propagate them with `?`, and extract them with `unwrap`/`expect`/`unwrap_err` without copying the handle or double
  dropping. Integer `as char` validates Unicode scalars without truncation. `Map()` infers types from its context,
  including structure fields. `use module::PublicItem` supports public types, functions and type aliases. Source-file
  check/build/run discovers the enclosing manifest and resolves path dependencies relative to it; Windows CLI paths
  are normalized. Regression programs verify execution, drop counts, diagnostics, imports and CLI consistency.
- Windows threads and mutexes (2026-10-13): `std::thread::Thread` supports spawn/id/join/drop through Windows APIs,
  with an independent worker startup context and synchronized allocator state. `std::sync::Mutex`, `MutexGuard`
  and `lock_raw` use non-recursive exclusive SRW locks on Windows and pthread mutexes on Linux through a common
  runtime interface. Six execution tests cover parallel allocation, cleanup, failed creation and mutex contention.
  Other `std::sync` primitives, including `JoinHandle`, remain Linux-only.
- FFI pointers into arrays and C strings: `&array[index]` and `&mut array[index]` of a local array of integers or `bool`,
  passed directly to an `extern "C"` function, give the function a pointer to that element. The elements are packed into
  bytes for the call (`u8` is one byte), and a mutable pointer's elements are copied back after the call. The index is checked.
  Elsewhere a pointer into a local array is `R0271`. New `std::cstring`: `CString::from_text(text)` owns a copy of a `str`
  with a zero byte, freed by its destructor; `as_ptr()` gives the C string for the lifetime of the `CString`.
  Tests: `tests/suite/ffi/array_element_pointer_*`, `cstring_title_for_glfw_create_window`.
- FFI: `&name` and `&mut name` of a local are passed as the local's address to a pointer parameter (`*T`) of an
  `extern "C"` function, also when it is called through an `extern "C"` function pointer (Vulkan loader functions from
  `load_symbol`). `time(&value)` and `frexp(x, &mut exponent)` write the result into the local. Before, these were
  `unsupported: argument type`. Ordinary Ryn functions are unchanged. Tests: `tests/suite/ffi/ref_argument_*`,
  `repr_c_struct_reference_and_out_pointer`, `vulkan_loader_through_a_function_pointer`.

- Windows keyboard hotfix (2026-10-13): `std::keyboard` uses `GetAsyncKeyState` from `user32.dll` for continuous
  key state, pressed/released edges and blocking `read_key`, without Linux `opendir` calls (R0905). Five Windows
  regression tests cover CLI check/build/run, imports, polling, virtual-key mappings, deterministic transitions and
  building and running the release archive on Windows. Release packaging normalizes compiler paths to forward slashes.
- `extern "C" fun printf(format: *u8, ...) -> i32;`: `...` after the named parameters of an `extern "C"` function. Call
  it with any number of variable arguments: integers of any width, `f64` and raw pointers are passed as they are; an
  `f32` (`R0270`, write `as f64`), a string or a structure is rejected. The native backend sets `al` to the number of
  vector registers in use before each C call, as the System V convention requires. Variadic calls on Windows are
  rejected. `...` in a non-`extern "C"` function is `R0010`. Tests: `tests/suite/ffi/variadic_*`.
- The function-record encoding carries a `variadic` flag (parser, AST and generics).
- Documentation: `docs/language-0.2.md` replaces the old "cannot be declared" limitation.
- x86-64 encoder (`selfhost/src/back/x64.ryn`): EVEX for 512-bit `zmm0`-`zmm31` (`evex_rr`, `zmm_move_at`, opmask
  `{%kN}` and zeroing `{z}`), opmask instructions (`kmovw`/`kmovq` to and from general registers, `kandw`, `korw`,
  `kxorw`, `knotw`, `kortestw`, `ktestw`), MMX on `mm0`-`mm7` (`mmx_rr`, `movq`, `emms`), and VEX registers 8 to 15 for
  `ymm` (the VEX prefix now carries R and B). `tools/tests/test_encoder_bytes.py` checks 31 instructions against llvm-mc
  (19 identical bytes, the rest equivalent forms that decode the same). These encodings are not yet reachable from Ryn
  programs; the AVX-512 forms have not been executed, since the development machine has no AVX-512.
- Vector types from Ryn programs: `std::simd` has 512-bit types `F32x16`, `F64x8`, `I32x16`, `I64x8` (generated by
  `tools/gen-simd.py`). Arithmetic uses EVEX on one zmm register when `std::cpu` reports AVX-512F and two 256-bit halves
  otherwise. Comparisons return integer lane masks (`u16` for 16 lanes, `u8` for 8); `blend(other, mask)` merges by mask.
  The AVX-512 form is verified by its bytes and by llvm-objdump only: this host has no AVX-512.
- `std::mmx` (`Mmx`, a 64-bit value): add, subtract, multiply, compare and bit operations on 8, 16, 32 or 64-bit lanes.
  Each operation runs in mm0/mm1 and ends with `emms`. Tests: `tests/suite/mmx/`, `tests/suite/simd/zmm_*`.
- AArch64 backend for Linux: `ryn build --target aarch64-linux` and `rync --target aarch64-linux` write a static ARM64
  executable from the same IR. The subset (integer and `bool` functions, loops, `echo` of integers and `bool`s, self tail
  calls, the x86-64 runtime errors and their exit statuses) is compiled; everything else is refused with a named reason.
  Verified by encoding checks against llvm-mc and by running the suite's accepted programs under the Unicorn emulator:
  70 of 538 run programs are accepted, all match. See `docs/arm64-backend.md`.
- `RYN_DUMP_IR=<path>` writes the IR text of a program (a debugging aid for the code generators).
- Unknown types and enums: a path such as `Missing::make()`, `Missing::A` or a `choose` arm that names a variant of
  another enum is reported as `R0230` (`unknown type or enum`) or `R0233` (no such variant) at the statement, with the
  name and the help. Before, these showed the generic `unsupported: unknown enum` (R0905) without a name.

## [0.1.12] — released in 0.1.13 — Sugar Rush and GameDev Essentials

Everyday syntax and what games, renderers and physics need. `docs/sugar-and-gamedev.md` has each item with its limits;
`examples/sugar_rush.ryn` and `examples/gamedev_essentials.ryn` run as tests.

- `choose`: integer and character ranges (`1..=5`, `..=-1`, `'a'..='z'`) and `when` guards (`x when x > 50 => ...`, also on
  variant arms); a guarded arm falls through to the next arms.
- String interpolation in any string: `"Hello {name}"`, `"{p.name} {p.hp}"` build a `String` when every name in braces is a
  variable (`String`, `str`, numbers, `bool`, `char`); other braces stay text, and `String("...")` is left alone.
- `for` over literal ranges takes the counter's type from its use; `for x in array`; `a.len()` of an array is a constant.
- Array patterns in declarations (`[a, b, c] := array`), nested with tuples and structure patterns.
- Compound assignment on array elements (`a[i] += 1`, `grid[y][x] -= 1`, `self.m[i] *= 2`) and on structures with the
  operator method; element assignment of fields of a structure, through `self` and `&mut`, of nested arrays (checked per
  dimension) and of arrays of structures. The native backend reads and writes arrays that lie behind a reference.
- Operators for your types: `neg`, `not`, `eq`/`ne`, `lt le gt ge`, `bitand bitor bitxor shl shr`, `index`, and `rmul`-style
  methods for `2.0 * v`; an operator without a method is R0206 and names the method.
- Swizzles: `v.xy`, `v.zyx`, `c.rgb` on structures with `x y z w` / `r g b a` fields.
- `bitflags Name: u32 { A = 1, B = 2, AB = A | B }`: a flag-set structure with constants, set operators and methods, no heap.
- `defer statement` without braces.
- Fixed: float `==` and `!=` were true for any two ordered values; `String::concat(str)` leaked a copy of its argument.
- Tests: `tests/suite/sugar/` and `tests/suite/gamedev/`, suite 725/725, bootstrap stage2 == stage3, 260 command-line tests.

## [0.1.11] — released in 0.1.13 — Hash map, loops, structures

The fifth pass over the code `rync` generates and over the hash map (`docs/native-performance.md`, "fifth pass"). `RYN_NO_OPT=1`
turns the code-generation items off.

- `Map` and `Set` are a compact dictionary: an array of entries and an open-addressed array of (hash, entry) slots probed
  linearly, with swap-remove and backward shifting instead of chains and a node per entry. 2 000 000 keys: 0.78 s to 0.35 s
  (Rust 0.30 s, C++ 0.36 s). The scalar hash is a multiply and an xor-shift; the order in which `keys()` and `values()` give
  entries changed with it (it was already unspecified).
- Registers `r12` to `r15` are given by live range, not to four locals for the whole function: locals whose ranges do not
  meet share a register.
- In `while i < v.len()` and `for i in 0..v.len()` loops, `v[i]` and `v.set(i, x)` have no bounds check when the body keeps
  the length of `v` and `i` as the loop test saw them; any other access keeps its check (tests in `tests/suite/optimize/`).
  A scalar `v[i]`, `v.set(i, x)` and `v.push(x)` use an indexed addressing mode and keep the value in a register; the
  failure of `set` is one routine at the end of the program.
- `x = x op y` of a register local is one instruction for `+ - * & | ^`, `/ 2^k`, `* 2^k` and constant shifts; `3x+c`,
  `5x+c` and `9x+c` are one `lea`; simple call arguments go straight into their registers; `cmov` selection writes the
  register. `collatz` 0.56 s to 0.36 s, faster than `rustc -O` (0.46 s).
- A local structure of scalars that is only read and written by field lives in registers, field by field (otherwise nothing
  changes). A loop over three fields of such a structure: 0.51 s to 0.21 s. `RYN_REGPOISON=1` checks it with the suite and
  the bootstrap.
- Small programs build 4x faster: `hello` 105 ms to 24 ms (Rust 60 ms, C++ 42 ms). The runtime module (`std::native`, 2700
  lines) was parsed twice and read by every phase for every program; it is no longer parsed by the loader, and its unused
  `__rt_` functions are cut down to a header for programs under 120 KB (if the lowering reaches one anyway, the front end runs
  again with the whole module; `RYN_NO_PRUNE=1` turns it off, `RYN_PRUNE_STRESS=1` forces that retry for testing).
- A function that starts with `when p <op> constant { return p or constant }` returns that base case before it builds its
  frame: `fib(40)` 0.66 s to 0.50 s (Rust 0.33 s, C++ 0.17 s).
- Not done: escape analysis with stack allocation of heap values, hoisting vector headers out of loops, narrow vector
  elements (the sieve stays at 0.39 s, bound by 160 MB of 8-byte cells), a frame without `rbp`.
- Seven new tests; suite 702/702.

## [0.1.10] — 2026-10-12 — Faster code, buffered output

Code speed: a fourth pass over what `rync` generates for calls, locals, small functions and frames, with the assembly of
the same programs in Rust and C++ next to it (`docs/native-performance.md`, `benches/versus/`). `RYN_NO_OPT=1` turns it all off.

- Arguments of a function with at most six one-cell parameters travel in registers (`rdi`, `rsi`, `rdx`, `rcx`, `r8`, `r9`),
  not on the stack; the callee does not copy them. `fib(40)`: 49 instructions and 219 bytes became 25 and 104.
- The four most used scalar locals of a function live in `r12` to `r15` (saved in the frame, restored on every return);
  `x = x + c`, comparisons and `lea` use them directly.
- A function with no owned value no longer zeroes its frame (14 instructions per call); `leave`, no second epilogue, no jump
  over an empty `else`; a comparison is one compare and one jump (`&&`, `||`, `!` are jumps); `x & mask == 0` and
  `x % 2^k == 0` are one `test`; loops test at the bottom; `when c { x = a } else { x = b }` of integers is a `cmov`.
- Small functions of `let`, assignment, `if` and `return` (four parameters, eight locals, 40 nodes) are inlined, with their
  locals in the caller's frame.
- Signed division and remainder by any constant use the multiply-high form (only unsigned and powers of two had it);
  indexing and `set` of a vector with a constant or local index push nothing.
- Measured against `rustc -O` and `g++ -O2` on one machine: `fib(40)` 1.07 s to 0.67 s (Rust 0.32, C++ 0.16), `collatz`
  1.05 s to 0.58 s (0.44, 0.32), the sieve 0.45 s to 0.39 s (0.12, 0.10); the hash map is unchanged at 0.76 s (0.25, 0.27).
  Ryn starts in 0.19 ms (Rust 0.62, C++ 0.43), `hello` is 8 KB (4.3 MB, 16 KB), 3000 functions build in 2.5 s (15.2 s, 13.3 s),
  `std::simd::sum_f32` sums in 0.0085 s (0.052 s, 0.014 s) and 5 000 000 list nodes from `std::alloc::Pool` take 0.15 s
  (0.21 s, 0.21 s). Ryn is slower on compute-bound code, as the document says.
- Standard output that is not a terminal is buffered on Linux (64 KiB, flushed at exit, after a panic or runtime error, before
  an error message, before reading standard input or starting a process, and by `io::stdout_flush()`); a terminal and a program
  with threads write at once. Printing 1 000 000 lines: 1.50 s to 0.037 s (Rust 0.46 s, C++ 0.068 s). The frame cell of a local
  that lives in a register is no longer written (checked by running the suite and the bootstrap with `RYN_REGPOISON=1`).
- Seven new tests in `tests/suite/` (`optimize/` and `output/`); suite 695/695, `tools/run-tests.py` 260 tests. A function with only a few
  statements is now inlined, so `tools/tests/test_perf_019.py` gives its functions a loop to keep them out of line.

## [0.1.9] — 2026-10-12 — Performance Revolution

Compiler speed, code speed and systems features. `docs/native-performance.md` has the state of each item, the
measurements and the limits. Suite 688/688 with the self-built compiler. The committed seed is still the 0.1.8 compiler:
stage2 == stage3 holds when the seed is a compiler built from this source (one stage), and the seed in `bootstrap/` has to be
updated to a stage2 of this tree (and its checksum regenerated) before the CI bootstrap, which starts from the seed, passes.

Scalar optimizations (`RYN_NO_OPT=1` turns them off): constant propagation of locals defined once, removal of
unreachable statements, constant `if` conditions and unused scalar `let`s, strength reduction (division and remainder
by constants without a divide, signed shifts, immediates), self-recursive tail calls in constant stack, and operands
read without push/pop. `loop_sum` 1.97 s to 0.49 s. Copy propagation, loop invariant code motion, common
subexpression elimination, loop bounds check elimination and escape analysis are not implemented
(`docs/native-performance.md` says why). Suite 687/687.

Compiling the compiler: 15.5 s to 6.7 s, bootstrap 32 s to 23 s, same peak memory. A field of a vector element
(`self.structs[id].field_names`) is read where the element lies and cloned alone, or lent to a builtin that only
borrows it, instead of copying the whole element; a few linear scans became hash lookups.
`RYN_SYMBOLS=1` writes the function offsets of a build to standard error, for profiling the compiler.

Compiler speed (all measured on one machine, medians of 5 runs; "before" is the shipped 0.1.8 `bootstrap/rync-seed`):

- Lowering finds types, structures, functions and aliases through hash indexes instead of scanning every declaration
  (`type_index`, `struct_index`, `signature_map`, `alias_index`), and the code generator finds drop and glue routines
  the same way. This was the quadratic part: compiling the compiler took 152 s and takes 15 s; the bootstrap
  (stage2 + stage3) took 4 min 50 s and takes 32 s.
- Functions of the native runtime module (`std::native`) are lowered only when something reaches them, so a small
  program no longer pays for the whole module: `hello` compiles in 0.11 s instead of 0.38 s. `RYN_LOWER_ALL=1`
  lowers all of them (to check the module itself).
- `RYN_TIMINGS=1` makes `rync` write the time of each phase to standard error.

Code speed and size:

- Leaf functions whose body is one small expression are inlined; a structure literal that is returned is written
  straight into the result cells; expressions made of literals are folded to immediates (and multiplications,
  divisions and remainders by a power of two become shifts and masks); a small frame is zeroed by a counted qword loop.
  `inline_leaf_calls`: 1.11 s to 0.15 s; `alloc_pool`: 0.58 s to 0.22 s.
- Only the runtime routines the code names are written, equal string literals share one copy, and large blocks own their
  mapping: a hello program is 8.3 KB instead of 16 KB.
- Profile-guided code layout: `rync build --profile-generate FILE` makes an executable that writes the entry count of
  each function at exit; `rync build --profile-use FILE` generates the functions most entered first. An unreadable
  or damaged profile only costs the layout (a warning is printed).
- `std::simd::sum_f32`, `sum_i32`, `dot_f32` and `add_f32`: fused array loops that keep the vector registers across
  iterations (AVX2 when `std::cpu` reports it, SSE2 otherwise, identical results on both). `simd_fused_sum`: 0.010 s
  against 0.27 s for the scalar loop.

Systems features (see `docs/native-performance.md` for the exact state and the limits).

- `std::bits`, `std::mem`, `std::overflow`: bit and memory intrinsics (compiled to `bsr`/`bsf`/`bswap`/`rol`/`ror`/`rep movsb`), checked, wrapping and saturating arithmetic.
- `std::atomic` (`Atomic<T>`, `AtomicCell`, orderings; `lock xadd`, `lock cmpxchg`, `xchg`, `mfence`), `std::sync` (threads with arguments, `Mutex`, `RwLock`, `Condvar`, `Barrier`, `Once`, thread-local storage).
- `std::alloc`: `Stack` and `Pool` allocators next to `std::arena`.
- `#[repr(C, packed)]`, `#[repr(C, packed(N))]`, `#[repr(C, align(N))]`; compile-time `size_of::<T>()`, `align_of::<T>()`, `offset_of::<S>("field")`.
- `std::cpu` (CPUID and XGETBV with OS-state checks) and `std::simd` (SSE2/AVX2 vectors with runtime dispatch and scalar fallback).
- `ryn asm` (assembly listing, `--function`, `--summary`, `--compare`), `ryn update`, and `benches/` for `ryn bench`.
- Fixes: operator methods (`a + b`) on structures declared in a module; instances of a public generic structure are public; IR carries function names.
- Known: the SIMD vector types are still slower than the scalar loop (only the fused array loops are fast); no ARM64/NEON.

## [0.1.8] — 2026-10-11

Maintenance release. The version strings say 0.1.8; the compiler and the language are unchanged from 0.1.7.

- Issue and pull request templates and `SUPPORT.md` no longer ask for a `cranelift` backend or `ryn bootstrap --native`
  (both were removed in 0.1.6); they ask for the target and point at `tools/bootstrap-native.sh`.
- `docs/native-ownership-validation.md`, `docs/native-float-validation.md` and `docs/language-0.2.md` are marked as
  historical: they describe the Rust and Cargo era.

## [0.1.7] — 2026-10-11

"Native Power & Benchmarks". The version strings (`VERSION`, `ryn --version`, `rync --version`, the registry header, the CI
archive names) say 0.1.7.

### Nested structures

- A path of fields is stored through a reference: `self.q.p.y = 1` and `l.a.x += 1` in a `mut self` method or through a
  `&mut` parameter (the native backend declined these as "assignment through this reference"). The store goes to the
  address of the nested field (`PlaceAddress` in the IR), so the old value is dropped and the new one moved in once.
- A `mut self` method is called on a structure nested in another one (`self.b.shift(1)`, `l.b.shift(1)`), in place, with the
  mutability of the root checked (`R0204` on an immutable local). It was `R0235` ("method receivers must be a local
  variable").
- A field of a structure nested in the result of a call is read (`make().q.p.x`), and the rest of the result is dropped.
- A method is called on a `String` field of a call result (`make().label.len()`, `make().q.p.name.clone()`): the string moves
  into a hidden local that lives as long as the enclosing block, so nothing leaks or is freed twice (it was R0905). A `let`
  whose statement needed such a temporary no longer drops the bound name at the end of the statement.
- A structure stored through a pointer as a whole (`self.seen = ...` of a `Vec`, a `String` or a nested structure) works
  for the native backend; it was declined as "a structure field of a structure type". This is what stopped programs with
  a collection field changed through `self` inside loops from compiling.
- C calls with more than six integer arguments pass the rest on the stack, for named functions and for calls through a
  function pointer (scalar arguments only; records and the freestanding and Windows targets still decline).
- The help of `R0905` no longer points at the removed `--backend cranelift`.
- Tests: `tests/suite/structs/nested_struct_*`, `vec_field_mutated_through_self_in_loops`,
  `raii/nested_destructor_runs_once_per_resource`, `ffi/foreign_call_with_stack_arguments`.

### `ryn bench`

- `ryn bench <file.ryn|project-dir>` compiles the program, times the compiler (`--compile-runs N`), runs the program
  `--warmup N` times without counting and then `--iterations N` times with its output captured, and prints the minimum,
  median, mean, maximum and standard deviation. `--json` prints the report as JSON, `--save-baseline FILE` writes it,
  `--baseline FILE --threshold PERCENT` compares medians (default 10%) and exits 1 on a regression. A project with a
  `benches/` directory times every `.ryn` file in it by name. Written in Ryn (`selfhost/src/driver/bench.ryn`).
- The peak resident memory of the compiler and of the program is reported and written to the JSON (`peak_memory_kb`), and a
  baseline that has it makes memory growth past the threshold a regression too. `std::process::ProcessResult` has a new
  field `peak_memory_kb` (the child's `ru_maxrss` from `wait4`; 0 on Windows, where it is not measured).
- Tests: `tools/tests/test_bench.py`.

## [0.1.6] — 2026-10-11

"Native First". The `ryn` command, the native compiler and the runtime are written in Ryn, and the Rust implementation and
the Cranelift backend are removed. There is also an experimental Windows target. Items marked "not verified" were not run.


### The Rust implementation is gone

- The tree has no Rust. The `ryn` command (`selfhost/src/ryn.ryn`), the native compiler `rync`, the runtime and the
  Windows target are written in Ryn. `src/`, `Cargo.toml`, `Cargo.lock`, `build.rs`, `benches/` and the 34 Rust test
  files were deleted. Everything stays in the git history; the commit before the removal is the last that builds with
  Cargo (the local branch `rust-reference-0.1.6` points at it).
- Removed with the Rust code: the Cranelift backend (`--backend`), `--frontend`, `RYN_SEMA`, `RYN_LINKER`,
  `RYN_DUMP_SEMA`, `ryn ast`, `ryn bootstrap`, the `ryn-frontend` comparison tests, and `tools/ryn-diagnostic-coverage.sh`.
  Programs, projects, diagnostics and manifests that worked with the native backend work the same.
- The compiler is built by itself from the committed seed: `tools/bootstrap-native.sh` (stage 2 must equal stage 3,
  and the seed equals both). `tools/make-dist.py` builds the Linux and the Windows archives with that compiler.
  Compiler changes that the seed cannot compile are built in two steps (see `CONTRIBUTING.md`).
- `ryn` now also does `lock`, `login` and `publish` (registry, Git and path dependencies, SHA-256, `ryn.lock` text
  identical to what the Rust command wrote); they use the system `curl`, `tar` and `git`.
- `rync` reports every independent error, rejects invalid UTF-8 sources and a project manifest without `name`, and
  writes the executable through a temporary file renamed over the output, so an output that is a link to a source file
  never overwrites the source (the old Rust CLI refused such an output; now the link is replaced).
- Ownership: moving a field out of a local makes the whole value unusable (`R0240`) while the other fields stay
  usable; a store into the field makes it available again. An argument that moves the receiver of the method call is
  `R0242`. These were rules of the Rust guard that the Ryn analysis did not have; the Python tests that ported the Rust
  tests found them.
- Recovery: after an invalid `for` range start, the end and the body are still analyzed. `String::clear` works natively.
- Tests: the Rust tests were ported to Python (`tools/tests`, run by `tools/run-tests.py`; 241 tests, 6 skipped because they are Windows-only or need a Windows host), and
  `tools/tests/REMOVED_RUST_TESTS.md` lists, for each Rust test file, what it checked and why it was not ported (it used
  the Rust implementation as an oracle or called its library API). The diagnostics of the corpus are checked against the
  code and message the Rust analyzer produced (`test_diagnostic_corpus.py`, 195 rows). Not kept: the exact spans, help
  texts and suggestions of the Rust analyzer, and the AST/IR round-trip tests of the Rust codecs.

### Windows target (experimental)

- `rync --target windows` writes a PE32+ executable; a `rync` that runs on Windows targets Windows by default.
  `ryn.exe` and `rync.exe` are built that way (`tools/make-dist.py` cross-compiles them on Linux). See
  `docs/native-compiler.md`.
- Under Wine 10 (not on Windows itself): `ryn.exe new/check/build/run` work and pass the program's exit status; the
  Windows `rync.exe` compiles and runs 618 of 631 suite entries; 629 of 636 entries pass when compiled for Windows by the
  Linux compiler and run under Wine.
- Not available on Windows yet, and declined when compiling: threads, sockets, `pipe`/`fork`, keyboard input, records
  passed to or returned from C by value. The CI workflow has a job that runs `ryn.exe` on a real Windows runner; it has
  not been run.

### Diagnostics and ownership

- `ryn build` and `ryn run` run the same analysis as `ryn check` before code generation; before, `build` accepted
  programs that `check` rejected (a mutating `String` method on an immutable `self` was compiled and mutated the value).
- The Ryn analysis reports the original messages for, among others: unknown function (`R0210`) and unknown variable
  (`R0203`) with a did-you-mean hint, unknown field in an assignment (`R0225`), integer literal out of range
  (`R0206`), `Vec` of a set (`R0234`), `R0204`, `R0220`, `R0238`, `R0248`, and the `R0240`/`R0241`/`R0242` ownership
  rules (moving a field makes the whole value unusable; an argument that moves the receiver of a method call is `R0242`).
- Several independent errors are reported together (declarations in three groups, then each function and each
  statement); after an invalid `for` range start the end and the body are still analyzed.
- `tests/fixtures/ryn_sema_coverage.tsv` records the code and message the original analyzer gave for 195 invalid
  programs; `tools/tests/test_diagnostic_corpus.py` requires `rync check` to give the same (all match).


### Language and runtime fixes

- `extend String` methods with `mut self` changed the caller's value unreliably. A statement-level
  `String` method on a `&mut String` receiver passed the reference instead of the String handle, so
  `push` and `append` corrupted memory. This affected both backends and predates 0.1.6; it is fixed in
  the native compiler (the Rust frontends it was also fixed in were removed later in this release).
- Native programs support, among others: file handles and `read_file_result`, `String::repeat`, Linux
  keyboard input, slices of structures, enum and array payloads, `echo` of structures and enums,
  structure equality, `repr(C)` updates through methods and raw pointers, structure keys in maps,
  vectors of destructor values with `set`, `take` and consuming iteration, maps whose values have a
  destructor (insert, replace, remove, clear, scope end), and vectors and maps of structures whose
  destructor sits in a field.
- Maps and vectors whose values have destructors still reject `get`, `values` and `clone` with
  `R0234` in both frontends.
- Float records: the runtime shims for `f32` and `f64` records (`ryn_ffi_float_pair_sum`,
  `ryn_ffi_make_float_pair`, `ryn_ffi_double_value`) are now built for every x86_64 target, and the
  native backend implements the same three functions in assembly. Before, they existed only on
  Windows, so `examples/ffi_float_records.ryn` failed to link on Linux. Verified on Linux x86_64
  (see Verification below).
- The live-allocation counter `ryn_native_live_allocations` is declined with `R0905` in a program
  that links the C library. Its counter covers only the freestanding allocator, so the symbol used to
  be left unresolved at run time.
- A struct literal whose fields are written out of declaration order now compiles natively when it is a
  `return` value, a call argument or another value that is not a `let` initializer. Before, the native
  compiler refused it with `R0905` (a structure value out of field order). The fields are evaluated in the
  order they are written into temporaries and then passed in declaration order, so the evaluation order
  is the same as on Cranelift. Three suite tests cover it: one that records the evaluation order, one with
  an owned field (`String`) that checks the printed values, and one that builds such a literal as a
  return value and as a call argument 1000 times and checks that the live-allocation count is unchanged.

### Build, tooling and distribution

- `tools/bootstrap-native.sh <seed> <dir>` builds the compiler from the committed seed; `bootstrap/rync-seed` (digest in
  `bootstrap/rync-seed.sha256`) is a fixed point of the committed sources. `tools/make-dist.py` builds the Linux archive
  and the cross-compiled Windows archive. `tools/list-suite.py` lists the suite entries, `tools/test-native-sources.py`
  runs them (`RYN_TEST_TARGET=windows` for Windows under Wine), and `tools/run-tests.py` runs the Python tests.
- `VERSION` holds the version. `install.sh` and `install.ps1` install the whole archive directory, since `ryn` finds
  `rync` and `stdlib` next to itself. `install.sh` reads the archive listing in full before searching it, so a
  `pipefail` shell no longer reports a killed `tar` instead of the match.
- `.github/workflows/ci.yml` bootstraps to a fixpoint, runs the suite and the Python tests, runs the Windows target under
  Wine, and runs `ryn.exe` on a Windows runner; `release.yml` builds both archives. Not executed before the tag.
- `ryn run` of a single file without `-o` builds the program into a scratch directory that is removed afterwards.


### Known differences and limits

- **Windows was run under Wine only, never on Windows itself.** Threads, sockets, `pipe`/`fork`, keyboard input and
  records passed to or returned from C by value are not available there and are declined when compiling. A thread-safe
  allocator would be needed first for threads.
- The GitHub workflows (CI and release) were rewritten for the Cargo-free build and had not been run when 0.1.6 was
  tagged.
- Linux x86-64 is the only supported native host; macOS is not supported.
- The exact spans, help texts and suggestions of the removed Rust analyzer are no longer pinned by tests; codes and
  messages are.
- An output that is a link to a source file is replaced by the executable (the source is not touched); the removed Rust
  CLI refused such an output.
- `realpath(path, NULL)` returns `NULL` in native binaries, with `errno` 22. The standard library passes a 4096-byte
  buffer instead. The cause is not found; ruled out: the NULL argument itself, `malloc`/`sysconf`/`pathconf` values, and
  absolute versus relative paths.
- Thread ids are pthread ids on Linux. Keyboard input state (`key_down`, `key_pressed`, `key_released`) is not
  thread-safe. TCP and UDP `read` do not replace invalid UTF-8 with replacement characters.
- `ryn_native_live_allocations` and `ryn_native_live_bytes` count only freestanding native programs; programs that use
  file, process, thread or socket operations are linked against libc and are declined for these counters.
- Native declines: `Map.get`, `Map.values` and `Map.clone` of destructor values are rejected by the frontends, so
  programs that reach the native backend never use them.
- The two files `tests/native/ownership_30m.ryn` and `tests/native/ownership_paths.ryn` have no `// test:` header and
  are not run by the suite runner.


### Verification after the Rust removal

Run from a clean `git clone` of the commit that removed Rust, with `PATH=/usr/bin:/bin` (no `cargo`, `rustc`, `cc` or
`ld` on it):

- `sha256sum --check bootstrap/rync-seed.sha256`: ok.
- `tools/bootstrap-native.sh bootstrap/rync-seed <dir>`: stage 2 and stage 3 byte-identical, and equal to the committed
  seed (sha256 `1fe730f4...`).
- The suite plus `tests/native` through that compiler: 639 of 641 pass; the other two (`tests/native/ownership_*.ryn`)
  have no `// test:` header and are skipped by design.
- `tools/make-dist.py` builds `ryn-0.1.6-linux-x86_64.tar.gz` and `ryn-0.1.6-windows-x86_64.zip`; `tools/run-tests.py`
  against the extracted Linux `ryn`: 241 tests pass, 6 skipped. The extracted Windows archive runs `ryn.exe run` under Wine.
- Not verified: the GitHub workflows (not executed), Windows itself (only Wine), macOS (not supported).

### Earlier verification (before the Rust removal)

Run in this work, on `release/v0.1.6-native-first`. Nothing is pushed, tagged or published.

- `cargo test` (all test targets) exits 0 with the default analysis (405 tests, 41 targets) and, in an earlier run before the code generator change, with `RYN_SEMA=ryn-only` (405 tests); the Ryn analysis alone is the default, so the two runs are the same configuration. `cargo fmt --check` and `cargo clippy --all-targets -- -D warnings` pass.
- The three new suite tests for out-of-order struct literals fail with the previous seed (`R0905`) and pass with the new one: the evaluation order printed is `4 3 3 4 2 1 1`, the owning-field test prints `two 2 one 1`, and the loop test ends with 0 live allocations.
- Old seed against new seed: all 97 entries of `examples/` compile to byte-identical executables with both. Of the 631 `tests/suite` entries, 628 give the same result with both (identical executable bytes, or the same rejection status and message); the other three are the new out-of-order tests, which the old seed refuses with `R0905`. So the change does not alter the code generated for programs the previous seed accepted. This includes `realtime_input`, whose differing output in the example sweep therefore comes from the keyboard, which the program reads from `/dev/input/event*`.
- `tests/fixtures/ryn_sema_coverage.tsv` regenerated with `tools/ryn-diagnostic-coverage.sh`: two rows changed from DECLINE to EXACT (R0248 for a reference returned from a call; R0225 for a tuple element), and the ratchet test passes.
- `ryn bootstrap --native`: stage 2 and stage 3 byte-identical (9,084,928 bytes, sha256 `d10afe33…`).
- Cargo-free bootstrap: `tools/bootstrap-native.sh` with the committed `bootstrap/rync-seed` and `PATH=/usr/bin:/bin` completes; stage 2 and stage 3 are byte-identical and equal to the seed (9,084,928 bytes). The seed was rebuilt from the current sources, and the archive's own bootstrap reproduces it. The previous seed (`f0e02a3d…`) cannot compile the current sources, because they contain struct literals written out of declaration order, which it refuses with `R0905`; the new seed was therefore built with `ryn bootstrap --native`, which starts from the bootstrap compiler, and not from the old seed.
- Examples: all 97 entries of `examples/` (87 files and 10 project directories) build with the native
  default and with `--backend cranelift`. The two runs agree on stdout, stderr and exit status for
  96 entries. `realtime_input` reads the real keyboard, so its output depends on the keys pressed
  while it runs (one run printed `First key: D`, the other `First key: L`); it cannot be compared
  without a controlled input device, and this run does not show whether the backends agree on it. For
  `network_smoke`, an earlier run timed out on both backends, so that run showed only that both behave
  the same, not that the output is correct.
- Distribution without cargo: the release archive built from the seed was extracted into an empty
  directory. Its `rync`, run with `PATH=/usr/bin:/bin`, compiled and ran all 631 entries of
  `tests/suite` through `tools/test-native-sources.py` (474 that must run, 157 that must be
  rejected); all 631 pass. Its build of `examples/vec.ryn` prints the same output as `ryn run`. The
  archive's own `tools/bootstrap-native.sh`, run from the extracted directory with the same `PATH`,
  gives stage 2 and stage 3 byte-identical to the seed. The sweep used the repository's copy of the
  standard library, which is byte-identical to the archive's.
- Runtime leak tests: file handles, processes, threads and sockets keep the open descriptor count
  unchanged over 100 to 200 rounds. The descriptor count is read from `/proc/self/fd`.
- `ryn check`, `ryn build` and `ryn run` work with an empty `PATH`, so the standard path does not call
  `rustc`, `cc` or `ld`.
- Not verified: the CI workflows (not executed), Windows (not re-run), macOS (not supported).

## [0.1.5] — 2026-10-09

Deterministic ownership in the native backend and a verified self-hosted compiler bootstrap. No
garbage collector was introduced. Published as `v0.1.5` with Linux and Windows archives plus a
standalone native compiler archive.

### Native ownership

- Deterministic cleanup for `String`, `Vec`, `Map`, `Option`, `Result` and owning enum payloads:
  temporaries, replaced values, loop exits and early `?` propagation release their resources.
- Nested enum payloads and unborrowed reference fields are cloned independently; moved owners are
  invalidated so a repeated free is impossible, and the freestanding allocator traps on one.
- Scratch owners of temporaries are zeroed and included in early-return cleanup, so an early return
  releases them too.
- Added live allocation and live byte counters (`ryn_native_live_allocations`,
  `ryn_native_live_bytes`) with a 30,000,000-iteration regression that keeps both unchanged under a
  1 GiB address-space limit.
- Verified bootstrap: seed → stage2 → stage3 byte-identical (SHA-256
  `2e396bbdb65b1c6a0d058c0bcbe05e85ae9d3e1b32e70f1f49014a6a544f8da4`), 374,388 KiB peak RSS; the
  lowerer driver compiles natively in 158,100 KiB. Measurements: `docs/native-ownership-validation.md`.

### Compiler and language

- Consolidated the Ryn front end and middle end under `selfhost/src/`, with the native runtime, ELF
  writer, x86-64 generator and compiler driver, plus Rust analyzer parity checks.
- Output functions `print`, `eprint` and `write`; top-level `const` with a compile-time evaluator
  (`comptime`, `static_assert`, `field_count`, `variant_count`, `type_name`, `has_field`,
  `#[derive(Default)]`); literal, tuple, structure and nested `choose` patterns; generic `extend<T>`
  blocks; `#[repr(C)]` records; `extern "C"` callback parameters; `std::arena`.
- 571-program language suite in `tests/suite/`, native ownership and compiler project parity tests.

### Freestanding float text

- The native backend embeds the typed IR of the Ryn float runtime, so shortest round-tripping
  formatting and direct-width parsing (binary32 and binary64) need no libc. `std::math` runs on SSE2
  and x87: `sqrt`, rounding, logarithms, trigonometry with `fprem1` reduction, and `pow` with full
  special-case classification.
- The 17 previously known freestanding float-text declines all pass; the typed-IR sweep is 424/424.
  Measurements: `docs/native-float-validation.md`.
- `tools/bootstrap-native.sh` performs the Cargo-free bootstrap, `tools/test-native-sources.py` runs
  suite programs through `rync` only, and the Linux `rync-0.1.5-linux-x86_64` archive ships the
  self-hosted compiler with its sources.

## [0.1.3] — 2026-10-08

- Destructuring declarations for tuples and structures: `(a, mut b, _) := pair` and
  `Point { x, y: mut py, .. } := point`, nestable in any combination.
- Range values: `span := 5..20` and `span := lo..=hi` build a structure with `start`, `end` and
  `inclusive`; `for item in span` loops over one.
- Optional field access `option?.field`, where a chain stops at the first `None`. `?.` on a `Result`
  is rejected. `Option::Some(value)` without an expected type takes its payload type from the value.
- `defer { ... }` blocks run on normal exit, `return`, `break` and `continue`, in reverse order; an
  early return from `?` runs pending blocks first.
- Pipe operator `value |> f`, null-coalescing `option ?? fallback`, and inclusive ranges
  `for i in start..=end`.
- Text encoding of the typed IR with a round-trip test, checked by a Ryn program.
- Enum elements in `Vec` with clone and drop callbacks; `?.` and `(expr?).field` disambiguation after
  `?` propagation.

## [0.1.2] — 2026-10-07

- Version dependencies from the [pods](https://pods.ryn-lang.xyz) registry with Cargo-style
  requirements (`^`, `~`, `=`, `*`).
- `ryn lock` pins each package version and its archive SHA-256; the first build without `ryn.lock`
  creates it, and downloads are verified before unpacking.
- `ryn login <token>` and `ryn publish [project-dir]` upload packages; published versions are
  immutable.
- `ryn.yaml` accepts `description`, `license`, `repository`, `homepage` and `keywords`.

## [0.1.1] — 2026-10-07

Correctness update.

- Copyable method receivers used in a `when` / `else when` condition, a `for` range bound, or a
  `for ... in` collection are evaluated before the condition. Previously the temporary was emitted
  into the first statement of the branch or loop body, so a condition such as
  `when first(V::ZERO.add(V::ONE)) != 1` could read an uninitialized value.
- Raw pointers and function pointers can be compared with `==` and `!=`.
- An integer literal range start takes the end bound's type, so `for i in 0..items.count()`
  type-checks when `count()` returns `u64`.

## [0.1.0] — 2026-10-07

- Self-hosted compiler frontend: the Ryn lexer, parser and generic specializer are used by
  `check`, `build` and `run`; `ryn bootstrap` verifies a three-stage fixpoint.
- The Rust lexer and parser remain as the bootstrap and comparison implementation
  (`--frontend rust`).

## [0.0.5] — 2026-10-06

- Interactive console IO: `read_line()`, `ask(prompt)`, `stdin_read()`, direct stdout/stderr writes and
  explicit flushes.
- Expanded `String`, `Vec<T>`, `Map<K,V>`, `Set<T>`, `Option<T>` and `Result<T,E>` APIs, including
  parsing, conversions and owned-value operations.
- Filesystem and Path helpers, environment access, time and duration suffixes, math, process
  management, threads, TCP/UDP sockets and DNS.
- Realtime keyboard APIs on Windows and Linux (`Key`, `key_down`, `key_pressed`, `key_released`,
  `read_key`); Linux reads evdev devices under `/dev/input/event*` and needs OS permissions.
- `Path` parent-directory creation.

## [0.0.4] — 2026-10-06

- First Ryn-written type-checking pass in the self-hosted frontend, reachable through
  `ryn run examples/self_hosted_project -- --check <file.ryn>`. It checks primitive value classes,
  `Vec<T>` signatures, local declarations and assignments, simple function signatures and calls, and
  boolean control-flow conditions. It remains an experimental prototype outside the production
  compiler pipeline.
- Serialized self-hosted frontend integration tests.

## [0.0.1] — 2026-10-05

First bootstrap release.

- Lexer, parser, semantic checks, Cranelift native code generation and the `ryn` project CLI.
- Process arguments and the first examples and tests.
- Linux and Windows x86_64 release archives with installers.

[Unreleased]: https://github.com/rynlanguage/Ryn/compare/v0.1.5...HEAD
[0.1.5]: https://github.com/rynlanguage/Ryn/compare/v0.1.3...v0.1.5
[0.1.3]: https://github.com/rynlanguage/Ryn/compare/v0.1.2...v0.1.3
[0.1.2]: https://github.com/rynlanguage/Ryn/compare/v0.1.1...v0.1.2
[0.1.1]: https://github.com/rynlanguage/Ryn/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/rynlanguage/Ryn/compare/v0.0.5...v0.1.0
[0.0.5]: https://github.com/rynlanguage/Ryn/compare/v0.0.4...v0.0.5
[0.0.4]: https://github.com/rynlanguage/Ryn/compare/v0.0.1...v0.0.4
[0.0.1]: https://github.com/rynlanguage/Ryn/releases/tag/v0.0.1
