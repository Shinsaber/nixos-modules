# Variante légère pour les serveurs (`shincraft.shell.nixvim.light`) : même éditeur, sans Claude Code
# ni les serveurs LSP de développement, dont les chaînes d'outils (Rust, Java, Go…) pèsent plusieurs Gio.
# Restent : Nix, YAML, JSON, Bash, Dockerfile, Compose et nginx.
{ config, lib, ... }:
{
  imports         = [ ./default.nix ];
  disabledModules = [ ./plugins/claude.nix ];

  plugins.lsp.servers = lib.genAttrs [
    "terraformls"
    "helm_ls"
    "java_language_server"
    "kotlin_language_server"
    "eslint"
    "elmls"
    "ts_ls"
    "vue_ls"
    "gopls"
    "rust_analyzer"
  ] (_: { enable = lib.mkForce false; });

  # Coloration et replis : langages d'administration, au lieu de toutes les grammaires
  plugins.treesitter.grammarPackages = with config.plugins.treesitter.package.builtGrammars; [
    bash comment diff dockerfile git_config git_rebase gitcommit gitignore ini json lua luadoc make
    markdown markdown_inline nginx nix python query regex sql ssh_config toml vim vimdoc xml yaml
  ];

  # Aucun plugin n'utilise ces interpréteurs
  withRuby    = false;
  withPython3 = false;
}
