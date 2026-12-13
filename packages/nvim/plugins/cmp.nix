{
  # Complétion : blink.cmp (sources LSP, chemins, snippets, mots du buffer, emojis)
  plugins = {
    blink-cmp = {
      enable   = true;
      settings = {
        keymap = {
          # Entrée valide l'élément choisi, <C-Space> ouvre le menu ou la documentation,
          # <C-e> ferme, <C-k> affiche la signature
          preset     = "enter";
          "<Tab>"    = [ "select_next" "snippet_forward" "fallback" ];
          "<S-Tab>"  = [ "select_prev" "snippet_backward" "fallback" ];
          "<C-Up>"   = [ "scroll_documentation_up" "fallback" ];
          "<C-Down>" = [ "scroll_documentation_down" "fallback" ];
        };
        completion = {
          # Rien n'est présélectionné : Entrée sans choix insère un retour à la ligne
          list.selection = { preselect = false; auto_insert = true; };
          documentation  = { auto_show = true; auto_show_delay_ms = 300; };
        };
        sources = {
          default   = [ "lsp" "path" "snippets" "buffer" "emoji" ];
          providers = {
            emoji = {
              module       = "blink-emoji";
              name         = "Emoji";
              score_offset = 15;
            };
          };
        };
        # La complétion de la ligne de commande reste celle de noice
        cmdline.enabled = false;
      };
    };
    blink-emoji.enable       = true;
    # Snippets des langages courants, chargés automatiquement par blink.cmp
    friendly-snippets.enable = true;
  };
}
