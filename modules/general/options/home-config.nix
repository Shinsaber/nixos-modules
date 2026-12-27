# Options `home-config`, partagées entre le module NixOS et le module home-manager (modules/home)
{ lib }:

with lib;
with types;
{
  packages = mkOption {
    default = [];
    type    = listOf package;
  };
  git = {
    enable    = mkOption {
      default = false;
      type    = bool;
    };
    user = {
      name  = mkOption {
        default = "";
        type    = str;
      };
      email = mkOption {
        default = "";
        type    = str;
      };
    };
  };
  vscode.enable   = mkEnableOption "Enable VS Code (pkgs.vscode from nixpkgs unstable) with its extensions";
  chromium.enable = mkEnableOption "Enable Chromium Browser";
  kube.enable     = mkEnableOption "Install tools for managing kube cluster";
  nodejs.enable   = mkEnableOption "Install yarn";
  java.enable     = mkEnableOption "Install Java tool";
  database.enable = mkEnableOption "Install tools for database work";
  ssh = {
    enable    = mkOption {
      default = false;
      type    = bool;
    };
    listAlias = mkOption {
      default     = {};
      type        = attrs;
      example     = { "mon-serveur" = { HostName = "192.168.1.10"; User = "root"; }; };
      description = ''
        Alias SSH, écrits dans `programs.ssh.settings` de home-manager.
        Accepte les directives OpenSSH (`HostName`, `User`, `LocalForward`…) ou
        l'ancien format `matchBlocks` (`hostname`, `user`, `localForwards`…), converti automatiquement.
      '';
    };
  };
}
