{ config, lib, ... }:
with lib;
{
  imports = [
    ./clipboard.nix
    ./filetypes.nix
    ./plugins/ui.nix
    ./plugins/lsp.nix
    ./plugins/cmp.nix
    ./plugins/telescope.nix
    ./plugins/treesitter.nix
    ./plugins/claude.nix
  ];

  config = mkMerge [
    # Global config
    {
      extraConfigVim = ''
        let mapleader=" "
        nnoremap <SPACE> <Nop>
        set timeoutlen=300

        " Show line number
        set number
        " Relative number
        set relativenumber

        " show existing tab with 2 spaces width
        set tabstop=2
        set shiftround                  "Round spaces to nearest shiftwidth multiple
        set nojoinspaces                "Don't convert spaces to tabs
        " when indenting with '>', use 2 spaces width
        set shiftwidth=2
        " On pressing tab, insert 2 spaces
        set expandtab
        " Be smart when using tabs ;)
        set smarttab
      '';

      opts = {
        # Recherche insensible à la casse, sauf si elle contient une majuscule
        ignorecase = true;
        smartcase  = true;
        # Annulations conservées après la fermeture du fichier
        undofile   = true;
        # Marge toujours visible : le texte ne se décale pas quand un signe apparaît
        signcolumn = "yes";
      };

      # Fichiers temporaires (dont les secrets déchiffrés par `sops`, `sudoedit`…) : ni
      # historique des annulations ni fichier d'échange, qui en garderaient une copie en clair
      autoCmd = [
        {
          event = [ "BufNewFile" "BufReadPre" ];
          callback.__raw = ''
            function(args)
              local dossiers = { "/tmp", "/var/tmp", "/dev/shm", "/run", vim.env.TMPDIR }
              local chemin   = vim.uv.fs_realpath(args.match) or args.match
              for _, dossier in pairs(dossiers) do
                dossier = vim.uv.fs_realpath(dossier)
                if dossier and vim.startswith(chemin, dossier .. "/") then
                  vim.bo[args.buf].undofile = false
                  vim.bo[args.buf].swapfile = false
                  return
                end
              end
            end
          '';
        }
      ];

      keymaps = [
        {
          # <C-r> sert à la navigation tmux (voir plugins/ui.nix)
          mode   = "n";
          key    = "U";
          action = "<C-r>";
          options.desc = "Rétablir";
        }
      ];

      colorschemes.onedark = {
        enable   = true;
        settings = {
          style       = "warmer";
          transparent = true;
        };
      };

      highlight = {
        RainbowRedD    = { fg = "#8c444a"; bold = true; };
        RainbowYellowD = { fg = "#8c754b"; bold = true; };
        RainbowBlueD   = { fg = "#39668c"; bold = true; };
        RainbowOrangeD = { fg = "#8c6744"; bold = true; };
        RainbowGreenD  = { fg = "#6e8c57"; bold = true; };
        RainbowVioletD = { fg = "#7d4c8c"; bold = true; };
        RainbowCyanD   = { fg = "#3e848c"; bold = true; };
        RainbowRed     = { fg = "#E06C75"; bold = true; };
        RainbowYellow  = { fg = "#E5C07B"; bold = true; };
        RainbowBlue    = { fg = "#61AFEF"; bold = true; };
        RainbowOrange  = { fg = "#D19A66"; bold = true; };
        RainbowGreen   = { fg = "#98C379"; bold = true; };
        RainbowViolet  = { fg = "#C678DD"; bold = true; };
        RainbowCyan    = { fg = "#56B6C2"; bold = true; };
      };

      plugins = {
        # Indent-O-matic
        indent-o-matic.enable = true;
        nvim-autopairs.enable = true;
      };

      dependencies = {
        chafa.enable = true;
        fzf.enable   = true;
      };
    }
  ];
}
