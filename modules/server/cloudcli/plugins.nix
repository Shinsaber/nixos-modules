# Plugins CloudCLI construits par Nix, à la place de l'installation depuis l'interface (git clone, npm install et
# npm run build dans le dossier de l'utilisateur, pour chaque projet).
#
# Chaque paquet est le dossier du plugin tel que CloudCLI le lit dans ~/.claude-code-ui/plugins/<nom> :
# manifest.json, icône, dist/ et les node_modules utiles au serveur du plugin.
#
# Mise à jour : changer `rev`, puis remplacer les deux hashes par `lib.fakeHash` un par un et reprendre la valeur
# donnée par l'erreur de `nix build` (src, puis npmDepsHash).
{ lib, buildNpmPackage, fetchFromGitHub, nodejs_22, python3 }:

let
  # runtimeModules : modules npm chargés par le serveur du plugin ; le reste (bundler, code déjà intégré au
  # bundle) ne sert qu'à la compilation
  plugin = { pname, version, owner, repo, rev, hash, npmDepsHash, description, runtimeModules ? [],
             license ? lib.licenses.mit, extra ? {} }:
    buildNpmPackage ({
      inherit pname version npmDepsHash;
      src = fetchFromGitHub { inherit owner repo rev hash; };

      nodejs   = nodejs_22;
      npmFlags = [ "--ignore-scripts" ];

      installPhase = ''
        runHook preInstall
        mkdir -p $out
        cp -r manifest.json package.json dist $out/
        find $out/dist \( -name '*.test.*' -o -name '*.d.ts' -o -name '*.d.ts.map' \) -delete
        icon=$(node -p 'require("./manifest.json").icon || ""')
        if [ -n "$icon" ]; then cp "$icon" $out/; fi
        if [ -e LICENSE ]; then cp LICENSE $out/; fi
        for module in ${lib.escapeShellArgs runtimeModules}; do
          mkdir -p $out/node_modules
          cp -r node_modules/$module $out/node_modules/
        done
        runHook postInstall
      '';

      meta = {
        inherit description;
        homepage  = "https://github.com/${owner}/${repo}";
        inherit license;
        platforms = lib.platforms.linux;
      };
    } // extra);
in
{
  # Onglet « Project Stats » : plugin d'exemple officiel (fichiers, lignes de code, activité récente)
  project-stats = plugin {
    pname       = "cloudcli-plugin-project-stats";
    version     = "1.0.0-unstable-2026-03-18";
    owner       = "cloudcli-ai";
    repo        = "cloudcli-plugin-starter";
    rev         = "4895cd3fd33362471e739b786493aba048487bcc";
    hash        = "sha256-PUx3Ai73O6swZ3Wfy8oceIlk5PgT/Ajmr5Do51ickSQ=";
    npmDepsHash = "sha256-GKCSkCy49x+5QpnD4RNacU+r9LIvcVAvJoT0IyYQp0Y=";
    description = "Plugin CloudCLI : statistiques du projet";
  };

  # Onglet « Terminal » : terminal xterm.js à plusieurs onglets (plugin officiel)
  terminal = plugin {
    pname       = "cloudcli-plugin-terminal";
    version     = "1.1.0-unstable-2026-09-07";
    owner       = "cloudcli-ai";
    repo        = "cloudcli-plugin-terminal";
    rev         = "6757ed0ef067cf7d8e1bf20fa0dd64b97e61889d";
    hash        = "sha256-woyjaxW4YU/Xkw87pFcJtNCZvUHQbZknMRI1EENusEI=";
    npmDepsHash = "sha256-vLHEA8m8ewKOLW4Bb2S71/IAeS/J5hKzxvGPZRjiAEM=";
    description = "Plugin CloudCLI : terminal web";
    runtimeModules = [ "node-pty" "ws" ];
    extra = {
      nativeBuildInputs = [ python3 ];
      # Module natif (N-API : indépendant de la version de Node qui lance le serveur du plugin)
      preBuild = ''
        npm_config_build_from_source=true npm rebuild node-pty
      '';
    };
  };

  # Onglet « Claude Usage » : limites du forfait Claude Code et historique des tokens (plugin tiers)
  claude-usage = plugin {
    pname       = "cloudcli-plugin-claude-usage";
    version     = "1.1.0";
    owner       = "HandyS11";
    repo        = "cloudcli-plugin-claude-usage";
    rev         = "v1.1.0";
    hash        = "sha256-xgjUVuderd6mJ/9Wc4cKDEpOc7GT3xynHieYEyY1p1M=";
    npmDepsHash = "sha256-s8M4k8bSWfWACYgTjpu39+T4ZPubwMlAATLnbYtswUU=";
    description = "Plugin CloudCLI : consommation de Claude Code";
  };

  # Onglet « Scheduled Prompt » : prompts lancés à heure fixe par une commande locale (`claude` par exemple),
  # tant que CloudCLI tourne (plugin tiers)
  scheduled-prompts = plugin {
    pname       = "cloudcli-plugin-scheduled-prompts";
    version     = "0.2.0-unstable-2026-04-28";
    owner       = "grostim";
    repo        = "cloudcli-cron";
    rev         = "60c0c29c78836244e2b5f9fd03350f57d25005c3";
    hash        = "sha256-sunTlbv01ZJ6vrnfWF8j3gjuqChl4I4zp+zRcM/Dzd4=";
    npmDepsHash = "sha256-8tHb2OI/TIjqoh7Qv+xFXVpW2HAGnSUQvbS4BCGsGYs=";
    description = "Plugin CloudCLI : prompts programmés";
    runtimeModules = [ "luxon" ];
    # Aucune licence publiée : à autoriser par `nixpkgs.config.allowUnfreePredicate`
    license     = lib.licenses.unfree;
  };
}
