# Options `shincraft.shell`, partagées entre le module NixOS et le module home-manager (modules/home)
{ lib }:

with lib;
with types;
{
  vim.enable  = mkEnableOption "Activate Vim advanced config";
  nixvim = {
    enable = mkEnableOption "Activate NeoVim advanced config";
    light  = mkEnableOption "la variante légère de NeoVim, pour les serveurs : sans Claude Code ni les serveurs LSP de développement (Rust, Java, Go, TypeScript…)";
  };
  tmux.enable = mkEnableOption "Activate tmux advanced config";
  weatherCity = mkOption {
    type        = nullOr str;
    default     = null;
    example     = "Paris";
    description = "Ville de la météo (barre tmux, variable `CITY` dans zsh). `null` : détection automatique par tmux-weather.";
  };
  zsh = {
    enable = mkEnableOption "Activate ZSH as default shell";
    powerlevel10k = {
      enable = mkEnableOption "Setup powerlevel10k for ZSH";
      setupInstantPrompt = mkEnableOption "Setup instant prompt, might crash zsh";
    };
  };
}
