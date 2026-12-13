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
      group     = "Telescope find";
    }
    {
      __unkeyed = "<leader>g";
      group     = "Telescope Git";
    }
  ];

  keymaps = [
    {
      key = "<leader>fd";
      action = "<cmd>Telescope file_browser<cr>";
      options = {
        silent = false;
        desc = "File Browser";
      };
    }
    {
      key = "<leader>ff";
      action = "<cmd>Telescope find_files<cr>";
      options = {
        silent = false;
        desc = "Find files ";
      };
    }
    {
      key = "<leader>fg";
      action = "<cmd>Telescope live_grep<cr>";
      options = {
        silent = false;
        desc = "Live Grep";
      };
    }
    {
      key = "<leader>fb";
      action = "<cmd>Telescope buffers<cr>";
      options = {
        silent = false;
        desc = "Buffers";
      };
    }
    {
      key = "<leader>fh";
      action = "<cmd>Telescope help_tags<cr>";
      options = {
        silent = false;
        desc = "Help Tags";
      };
    }
    {
      key = "<leader>fk";
      action = "<cmd>Telescope keymaps<cr>";
      options = {
        silent = false;
        desc = "Chercher un raccourci";
      };
    }
    {
      key = "<leader>fc";
      action = "<cmd>Telescope commands<cr>";
      options = {
        silent = false;
        desc = "Chercher une commande";
      };
    }
    {
      key = "<leader>gC";
      action.__raw = "function() require('shincraft.git-difft').commits() end";
      options = {
        silent = false;
        desc = "Lists all commit";
      };
    }
    {
      key = "<leader>gf";
      action.__raw = "function() require('shincraft.git-difft').bcommits() end";
      options = {
        silent = false;
        desc = "Historique du fichier courant";
      };
    }
    {
      key = "<leader>gb";
      action = "<cmd>Telescope git_branches<cr>";
      options = {
        silent = false;
        desc = "Lists all branches";
      };
    }
    {
      key = "<leader>gs";
      action.__raw = "function() require('shincraft.git-difft').status() end";
      options = {
        silent = false;
        desc = "Lists current changes";
      };
    }
    {
      key = "<leader>gS";
      action.__raw = "function() require('shincraft.git-difft').stash() end";
      options = {
        silent = false;
        desc = "Lists stash";
      };
    }
    {
      key = "<leader>gc";
      action = "<cmd>Git commit<cr>";
      options = {
        silent = false;
        desc = "Create new commit";
      };
    }
    {
      key = "<leader>gd";
      action = "<cmd>Gvdiffsplit<cr>";
      options = {
        silent = false;
        desc = "Show curent diff";
      };
    }
    {
      key = "<leader>gD";
      action = ":Gvdiffsplit ";
      options = {
        silent = false;
        desc = "Ask for diff";
      };
    }
  ];
}
