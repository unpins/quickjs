{
  description = "QuickJS (qjs + qjsc) as a single self-contained binary";

  nixConfig = {
    extra-substituters = [ "https://unpins.cachix.org" ];
    extra-trusted-public-keys = [ "unpins.cachix.org-1:DDaShjbZ8VvcqxeTcAU3kV9vxZQBlyb7V/uLBHfTynI=" ];
  };

  inputs.unpins-lib.url = "github:unpins/nix-lib";

  # Every target builds via the unpin-llvm engine + emits a bitcode multicall
  # module. The standalone self-folds qjs (the interpreter, with the REPL
  # bytecode embedded) + qjsc (the bytecode compiler) into ONE dispatcher binary
  # at $out/bin/quickjs from the captured module.bc; `qjs`/`qjsc` are embedded
  # as UNPIN_META aliases; `quickjs` itself is not a program, so a bare
  # invocation lists the two.
  #
  # QuickJS needs none of the VFS machinery perl (@INC) / python (stdlib zip)
  # require — the REPL is compiled to bytecode and linked in, the stdlib is C —
  # and unlike lua there is no readline/terminfo leak (qjs line-edits in JS via
  # raw tty). The one store-path leak is qjsc's baked-in CONFIG_CC / CONFIG_PREFIX
  # (the compiler + install prefix qjsc shells out to in its executable-output
  # mode); both are neutralized to bare `cc` / `/usr/local` in `retarget`.
  outputs = { self, unpins-lib }:
    let
      ulib = unpins-lib.lib;

      # repl.c is QuickJS bytecode the interpreter embeds; upstream generates it
      # at build time with `qjsc -s -c -o repl.c -m repl.js`. In a cross build
      # that runs the TARGET qjsc — fine under qemu for the linux crosses, but on
      # the Intel Mac builder the arm64 qjsc is "Bad CPU type in executable", and
      # the engine cross-compiles via `clang -target` with no CROSS_PREFIX, so
      # upstream's own host-qjsc fallback never trips. The bytecode is endian /
      # word-size independent, so generate repl.c ONCE on the build host (a native
      # qjsc, the same trick upstream's Makefile uses for cross) and inject it —
      # no target qjsc ever runs, identical bytes on every arch.
      preGenRepl = pkgs: let q = pkgs.pkgsBuildBuild.quickjs; in pkgs.pkgsBuildBuild.stdenv.mkDerivation {
        pname = "quickjs-repl-c";
        inherit (q) version src;
        dontConfigure = true;
        buildPhase = ''
          runHook preBuild
          for s in quickjs dtoa libregexp libunicode cutils quickjs-libc qjsc; do
            $CC -O2 -D_GNU_SOURCE -DCONFIG_VERSION='"${q.version}"' \
              -DCONFIG_CC='"cc"' -DCONFIG_PREFIX='"/usr/local"' -c "$s.c" -o "$s.o"
          done
          $CC *.o -o host-qjsc -lm -ldl -lpthread
          ./host-qjsc -s -c -o repl.c -m repl.js
          runHook postBuild
        '';
        installPhase = "cp repl.c $out";
      };

      # Makefile edits as patches (each says why), plus the host-generated
      # repl.c.
      retarget = pkgs: drv: drv.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [
          ./patches/makefile-no-examples.patch
          ./patches/makefile-repl-pregenerated.patch
          ./patches/makefile-qjsc-defines.patch
        ];
        postPatch = (old.postPatch or "") + ''
          cp ${preGenRepl pkgs} repl.c
          chmod +w repl.c
        '';
      });
    in
    ulib.mkStandaloneFlake {
      inherit self;
      name = "quickjs";
      pkgsAttr = "quickjs";
      # QuickJS ships no man pages (docs are texi → pdf/html only), so there is
      # nothing to embed.
      embedMan = false;
      # qjs has no `--version` flag (its banner only prints via `-h`, which
      # exits 1), so smoke by evaluating a computed marker — proves the
      # interpreter actually runs JS (a shell ignoring `-e` wouldn't emit it)
      # and exits 0.
      smoke = [ "--unpin-program=qjs" "-e" "console.log('quickjs ' + 6 * 7)" ];
      smokePattern = "quickjs 42";
      engine = "unpin-llvm";
      multicall = {
        windows = true;
        programs = [
          # quickjs installs no man pages at all.
          { name = "qjs"; noMan = true; }
          { name = "qjsc"; noMan = true; }
        ];
      };
      # Upstream's quick in-tree suite (`make test`); test262 is an external
      # corpus and stays out. CONFIG_SHARED_LIBS= drops the two tests that load
      # a native .so module, which a static binary cannot.
      build = pkgs: (retarget pkgs pkgs.pkgsStatic.quickjs).overrideAttrs {
        doCheck = pkgs.stdenv.buildPlatform.canExecute pkgs.stdenv.hostPlatform;
        checkTarget = "test";
        checkFlags = [ "CONFIG_SHARED_LIBS=" ];
      };
      windowsBuild = pkgs:
        let cross = ulib.mingwStaticCross pkgs; in
        (retarget pkgs cross.quickjs).overrideAttrs (o: {
          # QuickJS includes <pthread.h> and links -lpthread (worker threads,
          # JS atomics) on every platform; mingw needs winpthreads for the
          # header + static lib (same as aom/vim's windows builds).
          buildInputs = (o.buildInputs or [ ]) ++ [ cross.windows.pthreads ];
          # Upstream's Makefile only takes its Windows branch when told to:
          # without CONFIG_WIN32 it appends -ldl to LIBS, passes -rdynamic and
          # names the targets with no .exe. CROSS_PREFIX is forced empty because
          # CONFIG_WIN32 otherwise defaults it to `x86_64-w64-mingw32-`, which
          # switches the build onto a host-qjsc bootstrap it doesn't need (the
          # repl.c `retarget` injects is already host-generated) and looks for a
          # build-host gcc that isn't on PATH.
          makeFlags = (o.makeFlags or [ ]) ++ [ "CONFIG_WIN32=y" "CROSS_PREFIX=" ];
          patches = (o.patches or [ ]) ++ [ ./patches/makefile-windows-no-run-test262.patch ];
        });
    };
}
