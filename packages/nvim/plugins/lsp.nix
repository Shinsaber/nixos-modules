{ pkgs, ... }:
{
  # LSP config
  plugins = {
    lsp = {
      enable = true;
      servers = {
        nil_ls = {
          enable = true;
          settings = {
            formatting.command = [ "${pkgs.nixpkgs-fmt}/bin/nixpkgs-fmt" ];
            # Télécharge les inputs manquants d'un flake sans poser la question à l'ouverture
            nix.flake.autoArchive = true;
          };
        };
        yamlls.enable = true;
        jsonls.enable = true;
        bashls.enable = true;
        ansiblels.enable = false;
        terraformls.enable = true;
        dockerls.enable = true;
        docker_compose_language_service.enable = true;
        helm_ls.enable = true;
        nginx_language_server.enable = true;
        # Prog
        java_language_server.enable = true;
        kotlin_language_server.enable = true;
        eslint.enable = true;
        elmls.enable = true;
        ts_ls.enable = true;
        # Vue : branché sur ts_ls (plugin @vue/typescript-plugin), pas sur vtsls
        vue_ls = {
          enable           = true;
          vtslsIntegration = false;
        };
        gopls.enable = true;
        rust_analyzer = {
          enable = true;
          installCargo = true;
          installRustc = true;
        };
      };
    };
    # Pas de formatage automatique à la sauvegarde : nixpkgs-fmt casserait l'alignement
    # en colonnes des fichiers Nix. Formater à la demande avec <leader>lf.
  };

  # Neovim n'affiche plus les diagnostics dans le texte par défaut (depuis 0.11)
  diagnostic.settings = {
    virtual_text  = true;
    severity_sort = true;
    float         = { border = "rounded"; source = "if_many"; };
    # Ouvre le détail du diagnostic après un saut (]d, [d, ]e…)
    jump.on_jump.__raw = ''
      function(_, bufnr)
        vim.diagnostic.open_float({ bufnr = bufnr, scope = "cursor", focus = false })
      end
    '';
  };

  # Configuration des groupes Which-key pour l'organisation des raccourcis
  plugins.which-key.settings.spec = [
    {
      __unkeyed = "<leader>l";
      group     = "Code (LSP)";
      mode      = [ "n" "x" ];
    }
    {
      __unkeyed = "<leader>d";
      group     = "Diagnostics";
      mode      = [ "n" "x" ];
    }
    {
      __unkeyed = "gr";
      group     = "Code (LSP)";
      mode      = [ "n" "x" ];
    }
  ];

  colorschemes.onedark.settings.highlights = {
    #TelescopeMultiIcon      = { fg = "$black"; bg = "$black"; fmt = "bold"; };
  };

  keymaps = [
    # Raccourcis pour la navigation des diagnostics
    {
      mode = "n";
      key = "]d";
      action.__raw = "function() vim.diagnostic.jump({ count = 1 }) end";
      options = {
        silent = true;
        desc = "Aller au diagnostic suivant";
      };
    }
    {
      mode = "n";
      key = "[d";
      action.__raw = "function() vim.diagnostic.jump({ count = -1 }) end";
      options = {
        silent = true;
        desc = "Aller au diagnostic précédent";
      };
    }
    {
      mode = "n";
      key = "]e";
      action.__raw = "function() vim.diagnostic.jump({ count = 1, severity = vim.diagnostic.severity.ERROR }) end";
      options = {
        silent = true;
        desc = "Aller à l'erreur suivante";
      };
    }
    {
      mode = "n";
      key = "[e";
      action.__raw = "function() vim.diagnostic.jump({ count = -1, severity = vim.diagnostic.severity.ERROR }) end";
      options = {
        silent = true;
        desc = "Aller à l'erreur précédente";
      };
    }
    {
      mode = "n";
      key = "]w";
      action.__raw = "function() vim.diagnostic.jump({ count = 1, severity = vim.diagnostic.severity.WARN }) end";
      options = {
        silent = true;
        desc = "Aller au warning suivant";
      };
    }
    {
      mode = "n";
      key = "[w";
      action.__raw = "function() vim.diagnostic.jump({ count = -1, severity = vim.diagnostic.severity.WARN }) end";
      options = {
        silent = true;
        desc = "Aller au warning précédent";
      };
    }
    # Raccourcis avec leader pour les diagnostics
    {
      mode = "n";
      key = "<leader>dd";
      action.__raw = "vim.diagnostic.open_float";
      options = {
        silent = true;
        desc = "Afficher les diagnostics de la ligne courante";
      };
    }
    {
      mode = "n";
      key = "<leader>dl";
      action = "<cmd>Telescope diagnostics bufnr=0<cr>";
      options = {
        silent = true;
        desc = "Liste des diagnostics du buffer courant";
      };
    }
    {
      mode = "n";
      key = "<leader>dL";
      action = "<cmd>Telescope diagnostics<cr>";
      options = {
        silent = true;
        desc = "Liste de tous les diagnostics";
      };
    }
    {
      mode = "n";
      key = "<leader>dq";
      action.__raw = "vim.diagnostic.setloclist";
      options = {
        silent = true;
        desc = "Ajouter les diagnostics à la location list";
      };
    }
    # Actions LSP courantes
    {
      mode = "n";
      key = "gd";
      action.__raw = "vim.lsp.buf.definition";
      options = {
        silent = true;
        desc = "Aller à la définition";
      };
    }
    {
      mode = "n";
      key = "gD";
      action.__raw = "vim.lsp.buf.declaration";
      options = {
        silent = true;
        desc = "Aller à la déclaration";
      };
    }
    {
      mode = "n";
      # Même touche que Neovim (grn, gra, gri…) : `gr` seul attendrait la suite
      key = "grr";
      action = "<cmd>Telescope lsp_references<cr>";
      options = {
        silent = true;
        desc = "Lister les références";
      };
    }
    {
      mode = "n";
      key = "gi";
      action.__raw = "vim.lsp.buf.implementation";
      options = {
        silent = true;
        desc = "Aller à l'implémentation";
      };
    }
    {
      mode = "n";
      key = "K";
      action.__raw = "vim.lsp.buf.hover";
      options = {
        silent = true;
        desc = "Afficher la documentation";
      };
    }
    {
      mode = [ "n" "x" ];
      key = "<leader>lf";
      action.__raw = "vim.lsp.buf.format";
      options = {
        silent = true;
        desc = "Formater le code";
      };
    }
    {
      mode = "n";
      key = "<leader>lr";
      action.__raw = "vim.lsp.buf.rename";
      options = {
        silent = true;
        desc = "Renommer le symbole";
      };
    }
    {
      mode = [ "n" "x" ];
      key = "<leader>la";
      action.__raw = "vim.lsp.buf.code_action";
      options = {
        silent = true;
        desc = "Actions de code";
      };
    }
    {
      mode = "n";
      key = "gy";
      action.__raw = "vim.lsp.buf.type_definition";
      options = {
        silent = true;
        desc = "Aller à la définition du type";
      };
    }
    {
      mode = "n";
      key = "<leader>ls";
      action = "<cmd>Telescope lsp_document_symbols<cr>";
      options = {
        silent = true;
        desc = "Symboles du fichier";
      };
    }
    {
      mode = "n";
      key = "<leader>lS";
      action = "<cmd>Telescope lsp_dynamic_workspace_symbols<cr>";
      options = {
        silent = true;
        desc = "Symboles du projet";
      };
    }
    {
      mode = "n";
      key = "<leader>lh";
      action.__raw = ''
        function()
          vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled({ bufnr = 0 }), { bufnr = 0 })
        end
      '';
      options = {
        silent = true;
        desc = "Afficher/masquer les indications de type";
      };
    }
    {
      mode = "n";
      key = "<leader>li";
      action = "<cmd>checkhealth vim.lsp<cr>";
      options = {
        silent = true;
        desc = "État des serveurs LSP";
      };
    }
  ];
}
