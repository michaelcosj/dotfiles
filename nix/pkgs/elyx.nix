# Elyx CLI (npm: @elyx-design/cli), https://elyx.design/docs/ai/elyx-cli.
#
# npm installs a Node launcher plus a native `elyx` from a platform package
# (@elyx-design/cli-linux-x64). The launcher only runs the native binary and
# points it at the props analyzer that `elyx code` uses, so this skips the
# launcher and sets ELYX_PROPS_ANALYZER itself. The analyzer runs on Node and
# finds TypeScript's native compiler in props-analyzer/typescript/.
#
# Elyx publishes no Intel macOS build (CLI or app), so this is Linux only.
#
# Version and hashes are in npm-pins.json; the `extras` there (the launcher
# package and the TypeScript compiler it depends on) follow the CLI version.
# To update: run `update-npm-binary elyx`, then nix-rebuild.
{
  callPackage,
  lib,
  fetchurl,
  stdenvNoCC,
  makeWrapper,
  curl,
  fontconfig,
  nodejs,
}:
let
  pin = (lib.importJSON ./npm-pins.json).elyx;
  native = callPackage ./npm-binary.nix { } {
    pname = "elyx-native";
    inherit (pin) version platforms;
    packagePrefix = pin.package;
    binaries.elyx = "bin/elyx";
    # Upstream requires Fontconfig and libcurl on Linux.
    buildInputs = [
      curl
      fontconfig
    ];
  };
  fetchNpm =
    { package, version, hash, ... }:
    fetchurl {
      url = "https://registry.npmjs.org/${package}/-/${lib.last (lib.splitString "/" package)}-${version}.tgz";
      inherit hash;
    };
in
stdenvNoCC.mkDerivation {
  pname = "elyx";
  inherit (pin) version;

  srcs = [
    (fetchNpm pin.extras.launcher)
    (fetchNpm pin.extras.typescript)
  ];
  sourceRoot = ".";
  # Both tarballs unpack to package/; keep them apart.
  unpackCmd = ''
    mkdir -p "$(stripHash "$curSrc")"
    tar xzf "$curSrc" -C "$(stripHash "$curSrc")"
  '';

  nativeBuildInputs = [ makeWrapper ];
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    analyzer=$out/lib/elyx/props-analyzer
    mkdir -p $out/lib/elyx
    cp -r cli-${pin.extras.launcher.version}.tgz/package/dist/props-analyzer $analyzer
    cp -r typescript-linux-x64-${pin.extras.typescript.version}.tgz/package/lib $analyzer/typescript
    makeWrapper ${native}/bin/elyx $out/bin/elyx \
      --set-default ELYX_PROPS_ANALYZER '["${lib.getExe nodejs}","'"$analyzer"'/analyzer.mjs"]'
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    export HOME=$TMPDIR
    "$out/bin/elyx" --version | grep -F "${pin.version}"
    "$out/bin/elyx" man >/dev/null
    test -x "$out/lib/elyx/props-analyzer/typescript/tsc"
    runHook postInstallCheck
  '';

  meta = {
    description = "Command-line tools for Elyx design files";
    homepage = "https://elyx.design/docs/ai/elyx-cli";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "elyx";
  };
}
