{
  # Presse-papier système : y, d et p restent internes à Neovim, les raccourcis
  # <leader>y… et <leader>p passent par le registre "+.
  # Sans session graphique (SSH), Neovim se rabat tout seul sur tmux ou OSC 52.
  clipboard.providers.wl-copy.enable = true;
  clipboard.providers.xclip.enable   = true;

  plugins.which-key.settings.spec = [
    {
      __unkeyed = "<leader>y";
      group     = "Presse-papier";
      mode      = [ "n" "x" ];
      icon      = "";
    }
  ];

  keymaps = [
    {
      mode   = "n";
      key    = "<leader>yb";
      action = "<cmd>%y+<cr>";
      options.desc = "Copier tout le buffer";
    }
    {
      mode   = "n";
      key    = "<leader>yy";
      action = "\"+yy";
      options.desc = "Copier la ligne";
    }
    {
      mode   = "x";
      key    = "<leader>y";
      action = "\"+y";
      options.desc = "Copier la sélection";
    }
    {
      mode   = "n";
      key    = "<leader>yp";
      action.__raw = ''
        function()
          local chemin = vim.fn.expand("%:.")
          vim.fn.setreg("+", chemin)
          vim.notify("Copié : " .. chemin)
        end
      '';
      options.desc = "Copier le chemin du fichier";
    }
    {
      mode   = "n";
      key    = "<leader>yP";
      action.__raw = ''
        function()
          local chemin = vim.fn.expand("%:p")
          vim.fn.setreg("+", chemin)
          vim.notify("Copié : " .. chemin)
        end
      '';
      options.desc = "Copier le chemin absolu du fichier";
    }
    {
      mode   = [ "n" "x" ];
      key    = "<leader>p";
      action = "\"+p";
      options.desc = "Coller le presse-papier";
    }
    {
      mode   = [ "n" "x" ];
      key    = "<leader>P";
      action = "\"+P";
      options.desc = "Coller le presse-papier avant le curseur";
    }
  ];
}
