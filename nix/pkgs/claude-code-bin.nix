# Claude Code, official prebuilt release (npm: @anthropic-ai/claude-code-<platform>).
# nixpkgs lags behind new releases, and a new release can bring new models.
#
# The wrapper matches nixpkgs' claude-code: Nix owns this copy (no auto-update or install
# checks), and the sandbox and search tools come from Nix.
#
# Version and hash are in npm-pins.json. To update: run
# `update-npm-binary claude-code`, then nix-rebuild.
{
  callPackage,
  lib,
  symlinkJoin,
  makeWrapper,
  bubblewrap,
  procps,
  ripgrep,
  socat,
  alsa-lib,
}:
let
  pin = (lib.importJSON ./npm-pins.json).claude-code;
  unwrapped = callPackage ./npm-binary.nix { } {
    pname = "claude-code-unwrapped";
    inherit (pin) version platforms;
    packagePrefix = pin.package;
    binaries.claude = "claude";
  };
in
symlinkJoin {
  pname = "claude-code-bin";
  inherit (pin) version;
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  postBuild = ''
    wrapProgram $out/bin/claude \
      --set DISABLE_AUTOUPDATER 1 \
      --set-default FORCE_AUTOUPDATE_PLUGINS 1 \
      --set DISABLE_INSTALLATION_CHECKS 1 \
      --set USE_BUILTIN_RIPGREP 0 \
      --set-default CLAUDE_CODE_CERT_STORE system \
      --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [ alsa-lib ]} \
      --prefix PATH : ${
        lib.makeBinPath [
          socat
          bubblewrap
          ripgrep
          procps
        ]
      }
  '';
  meta = {
    description = "Claude Code (official prebuilt release)";
    homepage = "https://claude.com/claude-code";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "claude";
  };
}
