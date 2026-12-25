# Collectionnard construit depuis les sources d'une release (tag vX.Y.Z) :
#   server : binaire colec-server + migrations SQL (share/collectionnard/db/migrations)
#   web    : SPA Vue compilée par Vite (fichiers statiques servis par nginx)
#
# Mise à jour : changer `version`, puis remplacer les trois hashes par `lib.fakeHash` un par un
# et reprendre la valeur donnée par l'erreur de `nix build` (src, puis vendorHash, puis npmDepsHash).
{ lib, fetchFromGitHub, fetchurl, buildGoModule, buildNpmPackage, go_1_27, nodejs_22 }:

let
  version = "v0.9.0";

  # Go ≥ 1.27.5 (GO-2026-7037 à 7039, 7049, 7051, 7052 : net/http, mime/multipart, encoding/json, signalées par
  # govulncheck sur le binaire compilé en 1.27.4), comme le flake et l'image de Collectionnard v0.9.0. nixpkgs en est
  # à 1.27.4 le 2026-12-20 : source officielle de go.dev, empreinte reprise du flake amont. La surcharge s'efface
  # d'elle-même quand nixpkgs fournit go_1_27 ≥ 1.27.5 (la retirer alors).
  go = if lib.versionAtLeast go_1_27.version "1.27.5" then go_1_27
       else go_1_27.overrideAttrs (old: rec {
         version = "1.27.5";
         src = fetchurl {
           url  = "https://go.dev/dl/go${version}.src.tar.gz";
           hash = "sha256-cri6xmlmaxpycG8HA7q/iTbzFhg6/UzcR5rbKlmzR3k=";
         };
       });

  src = fetchFromGitHub {
    owner = "Shinsaber";
    repo  = "collectionnard";
    rev   = "${version}";
    hash  = "sha256-eBgXUOtGq1uAOC5aToZbH/lPHzxz3pCtstgprEDSx9E=";
  };

  meta = {
    description = "Gestion de collections générique (séries, livres, BD, vinyles…)";
    homepage    = "https://github.com/Shinsaber/collectionnard";
    license     = lib.licenses.mit;
  };
in
{
  server = (buildGoModule.override { inherit go; }) {
    pname = "collectionnard-server";
    inherit version src;
    sourceRoot = "${src.name}/server";
    vendorHash = "sha256-YviXFwJLWqS32AGNol1ZHcDjkEiCBuE12GZD2Kpnbxk=";
    # Seul le serveur : internal/tools/covercheck est un outil de la CI
    subPackages = [ "." ];

    env.CGO_ENABLED = 0;
    ldflags = [ "-s" "-w" ];
    # Les tests d'intégration demandent une base PostgreSQL : la CI du projet les lance
    doCheck = false;

    postInstall = ''
      mv $out/bin/colec $out/bin/colec-server
      mkdir -p $out/share/collectionnard/db
      cp -r ../db/migrations $out/share/collectionnard/db/
    '';

    meta = meta // { mainProgram = "colec-server"; };
  };

  web = buildNpmPackage {
    pname = "collectionnard-web";
    inherit version src;
    sourceRoot  = "${src.name}/web";
    nodejs      = nodejs_22;
    npmDepsHash = "sha256-GoxDo66mtohL/OFja1Aod3QZ4njOa3Mhs/P0do3Se+E=";

    installPhase = ''
      runHook preInstall
      cp -r dist $out
      runHook postInstall
    '';

    inherit meta;
  };
}
