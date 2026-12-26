{
  lib,
  fetchFromGitHub,
  stdenv,
}:
let
  rtpPath = "share/tmux-plugins";

  addRtp =
    path: rtpFilePath: attrs: derivation:
    derivation
    // {
      rtp = "${derivation}/${path}/${rtpFilePath}";
    }
    // {
      overrideAttrs = f: mkTmuxPlugin (attrs // f attrs);
    };

  mkTmuxPlugin =
    a@{
      pluginName,
      rtpFilePath ? (builtins.replaceStrings [ "-" ] [ "_" ] pluginName) + ".tmux",
      namePrefix ? "tmuxplugin-",
      src,
      unpackPhase ? "",
      configurePhase ? ":",
      buildPhase ? ":",
      addonInfo ? null,
      preInstall ? "",
      postInstall ? "",
      path ? lib.getName pluginName,
      ...
    }:
    addRtp "${rtpPath}/${path}" rtpFilePath a (
      stdenv.mkDerivation (
        a
        // {
          pname = namePrefix + pluginName;

          inherit
            pluginName
            unpackPhase
            configurePhase
            buildPhase
            addonInfo
            preInstall
            postInstall
            ;

          installPhase = ''
            runHook preInstall

            target=$out/${rtpPath}/${path}
            mkdir -p $out/${rtpPath}
            cp -r . $target
            if [ -n "$addonInfo" ]; then
              echo "$addonInfo" > $target/addon-info.json
            fi

            runHook postInstall
          '';
        }
      )
    );

in
mkTmuxPlugin {
  pluginName = "tmux-kubectx";
  version = "unstable-2026-06-30";
  src = fetchFromGitHub {
    owner = "tony-sol";
    repo = "tmux-kubectx";
    rev = "b1305022d8260995372c4a8dbfa8bf6ca48e496f";
    sha256 = "sha256-2W4OJhhvw+7ZAe6wTBkFxVaHb9b2pHxpLIWXBialD9w=";
  };
}