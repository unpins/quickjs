# quickjs

[QuickJS](https://bellard.org/quickjs/) — Fabrice Bellard's small, fast,
spec-compliant JavaScript engine. A single self-contained binary (`qjs` +
`qjsc`), built natively for Linux, macOS, and Windows.

[![CI](https://github.com/unpins/quickjs/actions/workflows/quickjs.yml/badge.svg)](https://github.com/unpins/quickjs/actions)
![Linux](https://img.shields.io/badge/Linux-✓-success?logo=linux&logoColor=white)
![macOS](https://img.shields.io/badge/macOS-✓-success?logo=apple&logoColor=white)
![Windows](https://img.shields.io/badge/Windows-✓-success?logo=windows&logoColor=white)

Part of the [unpins](https://unpins.org) catalog; install it with [`unpin`](https://github.com/unpins/unpin): `unpin install quickjs`.

## Usage

Run the interpreter with [unpin](https://github.com/unpins/unpin):

```bash
unpin quickjs --unpin-program=qjs script.js              # run a script
unpin quickjs --unpin-program=qjs -e 'console.log(1+1)'  # run a one-liner
unpin quickjs --unpin-program=qjs -i                     # interactive REPL
```

To install it onto your PATH:

```bash
unpin install quickjs
```

Installing also creates the `qjsc` command (the bytecode compiler) alongside
`qjs`:

```bash
qjsc -c -o out.c -m script.js    # compile to a C bytecode array
```

## Build locally

```bash
nix build github:unpins/quickjs
./result/bin/quickjs --unpin-program=qjs -e 'console.log("hi")'
```

Or run directly:

```bash
nix run github:unpins/quickjs -- --unpin-program=qjs -e 'console.log("hi")'
```

The first invocation will offer to add the [unpins.cachix.org](https://unpins.cachix.org) substituter so most pulls come pre-built.

## Manual download

The [Releases](https://github.com/unpins/quickjs/releases) page has standalone binaries for manual download.

## Build notes

- **One binary for `qjs` and `qjsc`.** `qjs` (interpreter) and `qjsc` (bytecode
  compiler) are one binary; run either by name or with
  `--unpin-program=<name>`. A bare `quickjs` lists the two and exits 1.
- **REPL embedded as bytecode.** The interactive REPL (`repl.js`) is compiled to
  QuickJS bytecode (`qjsc -c`) and linked into the binary — there is no external
  `.js` file to ship. That bytecode is architecture-independent (the same trick
  upstream uses for cross builds), so it is generated once on the build host and
  compiled for every target.
- **No VFS / embedded data needed.** QuickJS's standard library is C, and the
  REPL is the only bundled script (embedded as above). `import` of external
  *JS* modules still works from the filesystem; loading external *native* (`.so`)
  modules does not, as expected for one self-contained binary (and is stubbed on
  Windows upstream).
- **Windows** is built with mingw. Its `os` module has no process, pipe or
  symlink functions (`exec`, `waitpid`, `pipe`, `kill`, `dup`, `symlink`,
  `readlink`, `lstat`), as upstream's Windows port does not provide them.
- **No man pages:** upstream ships none.
- **`qjsc` executable output.** `qjsc -c` / `qjsc -e` (emit a C bytecode array /
  a standalone-`main` C file) work out of the box. `qjsc`'s default
  *executable* output mode shells out to a C compiler and needs the QuickJS dev
  headers/library, which a single self-contained binary does not carry — so use it with
  an explicit `-c`/`-e`, or compile the emitted C yourself. The baked compiler
  path is neutralized to a bare `cc` (no `/nix/store` reference).
- **Tests:** QuickJS's in-tree test suite (`make test`) runs on native builds
  (0 failures under static-musl) and is skipped on cross targets the build host
  can't execute. Its two tests of native `.so` modules are left out, and the
  external test262 corpus is not run.
