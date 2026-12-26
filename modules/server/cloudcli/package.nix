# CloudCLI (siteboon/claudecodeui) construit depuis les sources d'une release (tag vX.Y.Z) :
# interface web pour piloter des sessions Claude Code.
#
# Les binaires de Claude Code et de Codex livrés par npm (toutes plateformes) sont retirés du fichier de
# verrouillage : `claude` vient de nixpkgs (CLAUDE_CLI_PATH), Codex n'est pas fourni.
#
# `node` est mis dans le PATH (en dernier) : CloudCLI lance les serveurs des plugins avec la commande `node`.
#
# Mise à jour : lire les avis de sécurité du projet, changer `version`, puis remplacer les deux hashes par
# `lib.fakeHash` un par un et reprendre la valeur donnée par l'erreur de `nix build` (src, puis npmDepsHash).
{ lib, buildNpmPackage, fetchFromGitHub, nodejs_22, python3, jq, ripgrep, makeWrapper, claude-code, git, openssh, bash }:

buildNpmPackage rec {
  pname   = "cloudcli";
  version = "1.37.14";

  src = fetchFromGitHub {
    owner = "siteboon";
    repo  = "claudecodeui";
    rev   = "v${version}";
    hash  = "sha256-6hjhgX/j2PqaY5KDiJib4/NkGrNT060WD8gytbRceAE=";
  };

  nodejs      = nodejs_22;
  npmDepsHash = "sha256-o8rwK+BgMAF5FacZKvuMdrrYvZjonu2ILqDh2/mWvzg=";

  # Appliqué aussi au téléchargement des dépendances (fetchNpmDeps)
  postPatch = ''
    ${lib.getExe jq} '
      def binaire: test("^(node_modules/)?@(anthropic-ai/claude-agent-sdk|openai/codex)-(linux|darwin|win32)-");
      .packages |= (with_entries(select(.key | binaire | not))
        | map_values(if .optionalDependencies
                     then .optionalDependencies |= with_entries(select(.key | binaire | not))
                     else . end))
    ' package-lock.json > package-lock.json.new
    mv package-lock.json.new package-lock.json
  '';

  nativeBuildInputs = [ python3 makeWrapper ];

  # Aucun script d'installation (téléchargements d'Electron, de ripgrep…) : seuls les modules natifs utiles
  # au serveur sont compilés
  npmRebuildFlags = [ "--ignore-scripts" ];
  env.HUSKY = "0";
  preBuild = ''
    npm_config_build_from_source=true npm rebuild better-sqlite3 node-pty bcrypt
  '';

  installPhase = ''
    runHook preInstall
    npm prune --omit=dev --ignore-scripts --no-audit --no-fund
    mkdir -p node_modules/@vscode/ripgrep/bin
    ln -sf ${lib.getExe ripgrep} node_modules/@vscode/ripgrep/bin/rg

    app=$out/lib/cloudcli
    mkdir -p $app
    cp -r package.json LICENSE NOTICE public shared scripts dist dist-server node_modules $app/

    makeWrapper ${lib.getExe nodejs_22} $out/bin/cloudcli \
      --add-flags $app/dist-server/server/modules/cli/cli.js \
      --set-default CLAUDE_CLI_PATH ${lib.getExe claude-code} \
      --set-default NODE_ENV production \
      --suffix PATH : ${lib.makeBinPath [ claude-code git openssh bash ripgrep nodejs_22 ]}
    runHook postInstall
  '';

  meta = {
    description = "Interface web et mobile pour Claude Code";
    homepage    = "https://github.com/siteboon/claudecodeui";
    license     = lib.licenses.agpl3Plus;
    mainProgram = "cloudcli";
    platforms   = lib.platforms.linux;
  };
}
