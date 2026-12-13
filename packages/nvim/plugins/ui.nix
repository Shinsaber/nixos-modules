{
  plugins = {
    web-devicons.enable = true;
    tmux-navigator.enable = true;
    # Tabs, as understood by any other editor.
    barbar = {
      enable = true;
    };
    # This is a VS Code like winbar
    barbecue = {
      enable = true;
      settings.context_follow_icon_color = true;
      # navic s'attache lui-même : un seul serveur par buffer, sans avertissement
      # quand plusieurs sont présents (vue_ls + ts_ls sur un .vue)
      settings.attach_navic = false;
    };
    navic = {
      enable = true;
      settings.lsp = {
        auto_attach = true;
        preference  = [ "ts_ls" ];
      };
    };
    # Botome info bar
    lualine = {
      enable = false;
      settings.options.globalstatus = true;
    };

    # Which-key config : affiche les suites possibles d'un raccourci commencé
    # (<leader>, g, z, ], [, ", <C-w>…)
    which-key = {
      enable = true;
    };

    cursorline = {
      enable = true;
      settings.cursorline.enable = true;
      settings.cursorword.enable = false;
    };

    noice = {
      enable = true;
      settings = {
        views = {
          cmdline = {
            backend = "popup";
            relative = "editor";
            position = {
              row = -1;
              col = 2;
            };
            size = {
              width = 60;
              height = "auto";
            };
            border = {
              style = "none";
              padding = [ 0 2 ];
            };
            win_options = {
              #winhighlight = "NormalFloat:RainbowRedD,FloatBorder:FloatBorder";
              winhighlight = {
                NormalFloat = "NoiceCmdlinePopup";
                #Normal = "NoiceCmdline";
                FloatTitle = "NoiceCmdlinePopupTitle";
                #FloatBorder = "NoiceCmdlinePopupBorder";
                #IncSearch   = "";
                #CurSearch   = "";
                Search = "NoiceCmdlinePopupSearch";
              };
            };
          };
          popupmenu = {
            backend = "popup";
            relative = "editor";
            position = {
              row = -2;
              col = 0;
            };
            size = {
              width = 56;
              height = "auto";
              max_height = 10;
            };
            border = {
              style = "none";
              padding = [ 0 4 ];
            };
            win_options = {
              winhighlight = {
                Normal = "NoicePopupmenu"; # change to NormalFloat to make it look like other floats
                #FloatBorder = "NoicePopupmenuBorder"; # border highlight
                CursorLine = "NoicePopupmenuSelected"; # used for highlighting the selected item
                PmenuMatch = "NoicePopupmenuMatch"; # used to highlight the part of the item that matches the input
              };
            };
          };
        };
        cmdline = {
          enabled = true;
          view = "cmdline";
        };
      };
    };
  };

  colorschemes.onedark.settings.highlights = {
    # https://github.com/folke/noice.nvim?tab=readme-ov-file#-highlight-groups
    # Sets the highlight for selected items within the picker.
    NoiceCmdline = { fg = "$fg"; bg = "$black"; fmt = "bold"; };
    NoiceCmdlinePopup = { fg = "$light_grey"; bg = "$black"; fmt = "bold"; };
    NoiceCmdlinePopupTitle = { fg = "$cyan"; fmt = "bold"; };
    NoiceCmdlinePopupSearch = { fg = "$green"; };
    NoicePopupmenu = { fg = "#b7bae0"; bg = "$bg0"; }; # change to NormalFloat to make it look like other floats
    NoicePopupmenuSelected = { bg = "$bg1"; }; # used for highlighting the selected item
    NoicePopupmenuMatch = { fg = "$dark_red"; }; # used to highlight the part of the item that matches the input
  };

  keymaps = [
    {
      mode = "n";
      key = "<leader>?";
      action.__raw = "function() require('which-key').show({ global = false }) end";
      options = {
        silent = true;
        desc = "Raccourcis propres au buffer";
      };
    }
    {
      mode = "n";
      key = "<A-x>";
      action = "<cmd>BufferClose<cr>";
      options = {
        silent = true;
        desc = "Fermer le buffer";
      };
    }
    {
      mode = "n";
      key = "<A-Right>";
      action = "<cmd>BufferNext<cr>";
      options = {
        silent = true;
        desc = "Buffer suivant";
      };
    }
    {
      mode = "n";
      key = "<A-Left>";
      action = "<cmd>BufferPrevious<cr>";
      options = {
        silent = true;
        desc = "Buffer précédent";
      };
    }
    {
      mode = "n";
      key = "<A-S-Right>";
      action = "<cmd>BufferMoveNext<cr>";
      options = {
        silent = true;
        desc = "Déplacer le buffer à droite";
      };
    }
    {
      mode = "n";
      key = "<A-S-Left>";
      action = "<cmd>BufferMovePrevious<cr>";
      options = {
        silent = true;
        desc = "Déplacer le buffer à gauche";
      };
    }
    {
      mode = "n";
      key = "<C-A-s>";
      action = "<C-w>s";
      options = {
        silent = true;
        desc = "Diviser la fenêtre horizontalement";
      };
    }
    {
      mode = "n";
      key = "<C-A-v>";
      action = "<C-w>v";
      options = {
        silent = true;
        desc = "Diviser la fenêtre verticalement";
      };
    }
    {
      # Terminaux (dont Claude Code) : un Échap seul reste au programme (interrompre
      # Claude, fermer un menu), deux Échap repassent en mode normal pour changer de split.
      # En revenant dans la fenêtre de Claude, la saisie reprend toute seule.
      mode = "t";
      key = "<Esc><Esc>";
      action = "<C-\\><C-n>";
      options = {
        silent = true;
        desc = "Quitter le mode terminal";
      };
    }
    {
      mode = "n";
      key = "<C-t>";
      action = "<cmd>TmuxNavigateLeft<cr>";
      options = {
        silent = true;
        desc = "Fenêtre ou panneau tmux à gauche";
      };
    }
    {
      mode = "n";
      key = "<C-s>";
      action = "<cmd>TmuxNavigateDown<cr>";
      options = {
        silent = true;
        desc = "Fenêtre ou panneau tmux en bas";
      };
    }
    {
      mode = "n";
      key = "<C-r>";
      action = "<cmd>TmuxNavigateUp<cr>";
      options = {
        silent = true;
        desc = "Fenêtre ou panneau tmux en haut";
      };
    }
    {
      mode = "n";
      key = "<C-n>";
      action = "<cmd>TmuxNavigateRight<cr>";
      options = {
        silent = true;
        desc = "Fenêtre ou panneau tmux à droite";
      };
    }
  ];
}
