{ pkgs, ... }:
{
  # Telescope config
  plugins.telescope = {
    enable = true;
    extensions = {
      file-browser = {
        enable = true;
        settings.hidden = { file_browser = false; folder_browser = true; };
      };
      media-files = {
        enable = true;
      };
      ui-select.enable = true;
      undo.enable = true;
    };
    settings.defaults = {
      sorting_strategy = "ascending";
      layout_config = {
        horizontal = {
          prompt_position = "top";
        };
      };
    };
  };

  plugins.fugitive.enable = true;
  # Lignes ajoutées, modifiées ou supprimées signalées dans la marge
  plugins.gitsigns.enable = true;

  # Pickers git dont l'aperçu montre le diff en couleur avec difftastic (<leader>g…)
  extraFiles."lua/shincraft/git-difft.lua".source = ./git-difft.lua;
  extraPackages = [ pkgs.difftastic ];

  colorschemes.onedark.settings.highlights = {
    # https://github.com/nvim-telescope/telescope.nvim/blob/fac83a556e7b710dc31433dec727361ca062dbe9/plugin/telescope.lua#L11
    # Sets the highlight for selected items within the picker.
    TelescopeSelection = { fg = "$fg"; fmt = "bold"; };
    TelescopeSelectionCaret = { fg = "$green"; bg = "$green"; fmt = "bold"; };
    TelescopeMultiSelection = { fg = "#b7bae0"; fmt = "bold"; };
    TelescopeMultiIcon = { fg = "$black"; bg = "$black"; fmt = "bold"; };

    TelescopePreviewTitle = { fg = "$grey"; fmt = "bold"; };
    TelescopePreviewNormal = { bg = "$bg0"; };
    TelescopePreviewBorder = { fg = "$bg0"; bg = "$bg0"; };

    TelescopePromptTitle = { fg = "$cyan"; fmt = "bold"; };
    TelescopePromptPrefix = { fg = "$dark_red"; fmt = "bold"; };
    TelescopePromptCounter = { fg = "$grey"; };
    TelescopePromptNormal = { fg = "$light_grey"; bg = "$bg3"; fmt = "bold"; };
    TelescopePromptBorder = { fg = "$bg3"; bg = "$bg3"; };

    TelescopeResultsTitle = { fg = "$grey"; fmt = "bold"; };
    TelescopeResultsNormal = { bg = "$black"; };
    TelescopeResultsBorder = { fg = "$black"; bg = "$black"; };

    # Used for highlighting characters that you match.
    TelescopeMatching = { fg = "$dark_purple"; fmt = "bold"; };
  };

    plugins.which-key.settings.spec = [
    {
      __unkeyed = "<leader>f";
      group     = "Rechercher (Telescope)";
      mode      = [ "n" "x" ];
    }
    {
      __unkeyed = "<leader>g";
      group     = "Git";
      mode      = [ "n" "x" ];
    }
  ];

  keymaps = [
    {
      mode = "n";
      key = "<leader>fd";
      action = "<cmd>Telescope file_browser<cr>";
      options = {
        silent = false;
        desc = "Explorateur de fichiers";
      };
    }
    {
      mode = "n";
      key = "<leader>ff";
      action = "<cmd>Telescope find_files<cr>";
      options = {
        silent = false;
        desc = "Chercher un fichier";
      };
    }
    {
      mode = "n";
      key = "<leader>fg";
      action = "<cmd>Telescope live_grep<cr>";
      options = {
        silent = false;
        desc = "Chercher du texte (grep)";
      };
    }
    {
      mode = "n";
      key = "<leader>fb";
      action = "<cmd>Telescope buffers<cr>";
      options = {
        silent = false;
        desc = "Buffers ouverts";
      };
    }
    {
      mode = "n";
      key = "<leader>fh";
      action = "<cmd>Telescope help_tags<cr>";
      options = {
        silent = false;
        desc = "Chercher dans l'aide";
      };
    }
    {
      mode = "n";
      key = "<leader>fk";
      action = "<cmd>Telescope keymaps<cr>";
      options = {
        silent = false;
        desc = "Chercher un raccourci";
      };
    }
    {
      mode = "n";
      key = "<leader>fc";
      action = "<cmd>Telescope commands<cr>";
      options = {
        silent = false;
        desc = "Chercher une commande";
      };
    }
    {
      mode = "n";
      key = "<leader>fu";
      action = "<cmd>Telescope undo<cr>";
      options = {
        silent = false;
        desc = "Historique des annulations";
      };
    }
    {
      mode = "n";
      key = "<leader>gC";
      action.__raw = "function() require('shincraft.git-difft').commits() end";
      options = {
        silent = false;
        desc = "Commits du dépôt";
      };
    }
    {
      mode = "n";
      key = "<leader>gf";
      action.__raw = "function() require('shincraft.git-difft').bcommits() end";
      options = {
        silent = false;
        desc = "Historique du fichier courant";
      };
    }
    {
      mode = "n";
      key = "<leader>gb";
      action = "<cmd>Telescope git_branches<cr>";
      options = {
        silent = false;
        desc = "Branches";
      };
    }
    {
      mode = "n";
      key = "<leader>gs";
      action.__raw = "function() require('shincraft.git-difft').status() end";
      options = {
        silent = false;
        desc = "Fichiers modifiés";
      };
    }
    {
      mode = "n";
      key = "<leader>gS";
      action.__raw = "function() require('shincraft.git-difft').stash() end";
      options = {
        silent = false;
        desc = "Stash";
      };
    }
    {
      mode = "n";
      key = "<leader>gc";
      action = "<cmd>Git commit<cr>";
      options = {
        silent = false;
        desc = "Nouveau commit";
      };
    }
    {
      mode = "n";
      key = "<leader>gd";
      action = "<cmd>Gvdiffsplit<cr>";
      options = {
        silent = false;
        desc = "Diff du fichier courant";
      };
    }
    {
      mode = "n";
      key = "<leader>gD";
      action = ":Gvdiffsplit ";
      options = {
        silent = false;
        desc = "Diff avec une révision…";
      };
    }
  ];
}
