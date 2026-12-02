{
  lib,
  pi-coding-agent,
  fetchFromGitHub,
  fetchNpmDeps,
  fetchurl,
}:
# Pi first reports native Rex program resume in 1.7.0. Use the nixpkgs
# package directly once the Linux lock includes this release.
if lib.versionAtLeast pi-coding-agent.version "1.7.0" then
  pi-coding-agent
else
  pi-coding-agent.overrideAttrs (final: _: {
    version = "1.7.0";
    src = fetchFromGitHub {
      owner = "earendil-works";
      repo = "pi";
      tag = "v${final.version}";
      hash = "sha256-EevNAo5UMNFm9PqKnBpShkbzw+qUtSgdmd5K+bY/EGc=";
    };
    npmDeps = fetchNpmDeps {
      name = "pi-coding-agent-${final.version}-npm-deps";
      inherit (final) src;
      hash = "sha256-ca1P7AdtYPeJ77N9qjLXCav5ZwcNxrANm+qrybmdtiI=";
    };
    modelData = fetchurl {
      url = "https://registry.npmjs.org/@earendil-works/pi-ai/-/pi-ai-${final.version}.tgz";
      hash = "sha256-0N1Ubnx8Hf2rZYK+ihd+0RhMyFe2qHbT71dqHMgIihI=";
    };
  })
