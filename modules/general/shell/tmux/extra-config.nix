# Configuration tmux (`programs.tmux.extraConfig`), partagée avec modules/home
{ pkgs, lib, kube, weatherCity }:
let
  tmux_conf       = builtins.readFile ./tmux.conf;
  catppuccin_conf = builtins.readFile ./catppuccin.conf;
  kube_conf       = builtins.readFile ./kube.conf;
  tmux-menu       = ./plugin/menu-plugin.tmux;
  tmux-kubectx    = pkgs.callPackage ./plugin/tmux-kubectx.nix { };
in
with lib;
with pkgs; mkMerge [
  (optionalString kube ''
    set -ogq "@catppuccin_kube_text" \
       " #{l:#[fg=#{@catppuccin_kube_context_color}]#{kubectx_context}#[fg=default]:#[fg=#{@catppuccin_kube_namespace_color}]#{kubectx_namespace}}"
  '')
  ''
    set -ogq "@catppuccin_window_text" " #W"
    set -ogq "@catppuccin_window_current_text" " #W"
    set -g @catppuccin_status_left_separator "█"
    run-shell ${tmuxPlugins.catppuccin}/share/tmux-plugins/catppuccin/catppuccin.tmux
    set -g status-right ""
  ''
  (optionalString (weatherCity != null) "set-option -g @tmux-weather-location \"${weatherCity}\"\n")
  (optionalString kube kube_conf)
  catppuccin_conf
  ''
    #run-shell ${tmuxPlugins.cpu}/share/tmux-plugins/cpu/cpu.tmux
    run-shell ${tmuxPlugins.battery}/share/tmux-plugins/battery/battery.tmux
    run-shell ${tmuxPlugins.weather}/share/tmux-plugins/weather/tmux-weather.tmux
  ''
  (optionalString kube "run-shell ${tmux-kubectx}/share/tmux-plugins/tmux-kubectx/kubectx.tmux\n")
  ''
    tmux_menu="${tmux-menu}"
  ''
  tmux_conf
]
