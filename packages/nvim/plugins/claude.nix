{
  # Claude Code (claudecode.nvim) : même protocole que l'extension VS Code officielle.
  # Claude voit le fichier courant, la sélection et les diagnostics, et propose ses
  # modifications en diff (:w ou <leader>aa pour accepter, :q ou <leader>ad pour refuser).
  # Le CLI `claude` est ajouté au PATH de Neovim par nixvim (dependencies.claude-code).
  plugins.claudecode = {
    enable   = true;
    settings = {
      terminal = {
        provider               = "native";
        split_side             = "right";
        split_width_percentage = 0.4;
        # Claude démarre à la racine du dépôt git du fichier ouvert
        git_repo_cwd           = true;
      };
    };
  };

  plugins.which-key.settings.spec = [
    {
      __unkeyed = "<leader>a";
      group     = "Claude Code";
      mode      = [ "n" "x" ];
      icon      = "󰚩";
    }
  ];

  keymaps = [
    {
      mode   = "n";
      key    = "<leader>ac";
      action = "<cmd>ClaudeCode<cr>";
      options.desc = "Ouvrir/fermer Claude";
    }
    {
      mode   = "n";
      key    = "<leader>af";
      action = "<cmd>ClaudeCodeFocus<cr>";
      options.desc = "Aller dans Claude";
    }
    {
      # Bascule aussi depuis le terminal de Claude (<C-\><C-n> pour passer en mode normal)
      mode   = [ "n" "t" ];
      key    = "<M-,>";
      action = "<cmd>ClaudeCodeFocus<cr>";
      options.desc = "Basculer entre Claude et le code";
    }
    {
      mode   = "n";
      key    = "<leader>ar";
      action = "<cmd>ClaudeCode --resume<cr>";
      options.desc = "Reprendre une ancienne session";
    }
    {
      mode   = "n";
      key    = "<leader>aC";
      action = "<cmd>ClaudeCode --continue<cr>";
      options.desc = "Continuer la dernière session";
    }
    {
      mode   = "n";
      key    = "<leader>am";
      action = "<cmd>ClaudeCodeSelectModel<cr>";
      options.desc = "Choisir le modèle";
    }
    {
      mode   = "n";
      key    = "<leader>ab";
      action = "<cmd>ClaudeCodeAdd %<cr>";
      options.desc = "Ajouter le buffer au contexte";
    }
    {
      mode   = "x";
      key    = "<leader>as";
      action = "<cmd>ClaudeCodeSend<cr>";
      options.desc = "Envoyer la sélection à Claude";
    }
    {
      mode   = "n";
      key    = "<leader>aa";
      action = "<cmd>ClaudeCodeDiffAccept<cr>";
      options.desc = "Accepter le diff proposé";
    }
    {
      mode   = "n";
      key    = "<leader>ad";
      action = "<cmd>ClaudeCodeDiffDeny<cr>";
      options.desc = "Refuser le diff proposé";
    }
  ];
}
