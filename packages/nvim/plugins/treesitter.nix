{ pkgs, ... }:
{
  # Fichiers ouverts entièrement dépliés (sinon tout est replié à l'ouverture)
  opts.foldlevelstart = 99;

  # CMP config
  plugins = {
    treesitter = {
      enable = true;
      # Replis (za, zc, zR…) selon la syntaxe : accolades, listes, fonctions…
      folding.enable = true;
      highlight.enable = true;
    };

    treesitter-context = {
      enable = true;
      settings = {
        mode = "topline"; # one of “cursor”, “topline”
      };
    };

    twilight = {
      enable = true;
      # Depuis Neovim 0.12, vim.treesitter.get_parser renvoie nil au lieu de lever une
      # erreur quand le buffer n'a pas de parseur (buffer vide, texte, terminal) : twilight
      # plantait puis replantait à chaque mouvement. Sans parseur, il revient au mode par lignes.
      package = pkgs.vimPlugins.twilight-nvim.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          substituteInPlace lua/twilight/view.lua \
            --replace-fail \
              'local parser = vim.treesitter.get_parser(buf)' \
              'local ok, parser = pcall(vim.treesitter.get_parser, buf) if not (ok and parser) then return nil end' \
            --replace-fail \
              'config.options.treesitter and pcall(vim.treesitter.get_parser, buf)' \
              'config.options.treesitter and (function() local ok, p = pcall(vim.treesitter.get_parser, buf) return ok and p ~= nil end)()'
        '';
      });
      settings = {
        treesitter = true;
        dimming = {
          alpha = 0.35;
          color = ["#e0e0e0"];
        };
      };
    };

    indent-blankline = {
      enable = true;
      settings = {
        indent.highlight = [
          "RainbowRedD"
          "RainbowYellowD"
          "RainbowBlueD"
          "RainbowOrangeD"
          "RainbowGreenD"
          "RainbowVioletD"
          "RainbowCyanD"
        ];
        scope = {
          enabled = false;
          show_exact_scope = true;
          #char = "#";
        };
      };
    };

    rainbow-delimiters = {
      enable = true;
      settings.highlight = [
        "RainbowRed"
        "RainbowYellow"
        "RainbowBlue"
        "RainbowOrange"
        "RainbowGreen"
        "RainbowViolet"
        "RainbowCyan"
      ];
    };
  };

  plugins.which-key.settings.spec = [
    {
      __unkeyed = "<leader>h";
      group     = "Affichage";
      icon      = "󰙵";
      mode      = [ "n" "x" ];
    }
  ];
  colorschemes.onedark.settings.highlights = {
    #TelescopeMultiIcon      = { fg = "$black"; bg = "$black"; fmt = "bold"; };
  };

  keymaps = [
    {
      mode = "n";
      key = "<leader>hf";
      action = "<cmd>Twilight<cr>";
      options= {
        silent = false;
        desc = "Mettre en évidence la fonction (Twilight)";
      };
    }
  ];
}
