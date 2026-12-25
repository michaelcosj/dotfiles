# Elyx desktop app (https://elyx.design), the official Linux x64 AppImage.
#
# The URL and hash come from the app's update feed, which names an immutable
# build URL for each release (the download page only links "latest"):
#
#   curl -fsSL https://updates.elyx.design/public/890bfdbe18a861eae8eb8d2a3ec8323a/latest-linux.yml
#
# To update: copy `version`, `path` (the URL) and `sha512` from it below, with
# the hash as "sha512-<sha512>". The in-app updater does not run here (it needs
# $APPIMAGE), so Nix owns the version. The `elyx` CLI is pkgs/elyx.nix; skip the
# app's offer to install its own CLI and skills (they are in this repo).
{
  lib,
  appimageTools,
  fetchurl,
}:
let
  pname = "elyx";
  version = "1.0.3";
  src = fetchurl {
    url = "https://updates.elyx.design/public/builds/68152cb3-e69b-4cc3-9631-19bd4ba97018/Elyx-${version}-x86_64.AppImage";
    hash = "sha512-k1k0RRZ7TPjEKvRJc9deTqSa3rUMJFcqbOdvj1zBQtWCMA6VgeWgB6wRYp3WsLRimWHtsJJLLo5vuy3N4u7a3g==";
  };
  contents = appimageTools.extractType2 { inherit pname version src; };
in
appimageTools.wrapType2 {
  inherit pname version src;
  # The CLI package also installs bin/elyx; name the app's launcher apart.
  executableName = "elyx-desktop";

  extraInstallCommands = ''
    install -Dm444 ${contents}/elyx.desktop $out/share/applications/elyx.desktop
    substituteInPlace $out/share/applications/elyx.desktop \
      --replace-fail 'Exec=AppRun' 'Exec=elyx-desktop'
    cp -r ${contents}/usr/share/icons $out/share/
  '';

  meta = {
    description = "Design tool for production-ready interfaces, with AI-friendly files";
    homepage = "https://elyx.design";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "elyx-desktop";
  };
}
