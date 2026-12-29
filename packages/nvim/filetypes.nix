{
  # Types de fichiers que Neovim ne distingue pas du YAML : sans eux, helm_ls et le serveur
  # Compose ne démarrent jamais. Un template Helm n'est plus du `yaml` : yamlls l'ignore.
  filetype =
    let
      # Seulement dans un chart (Chart.yaml dans un dossier parent), sinon détection habituelle
      dansUnChart = type: {
        __raw = ''
          function(chemin)
            if vim.fs.root(chemin, "Chart.yaml") then return "${type}" end
          end
        '';
      };
    in
    {
      filename = {
        "docker-compose.yml"  = "yaml.docker-compose";
        "docker-compose.yaml" = "yaml.docker-compose";
        "compose.yml"         = "yaml.docker-compose";
        "compose.yaml"        = "yaml.docker-compose";
      };
      pattern = {
        # Variantes : compose.override.yml, docker-compose-dev.yaml…
        "docker%-compose[.-].*%.ya?ml" = "yaml.docker-compose";
        "compose[.-].*%.ya?ml"         = "yaml.docker-compose";
        ".*/templates/.*%.ya?ml"       = dansUnChart "helm";
        ".*/templates/.*%.tpl"         = dansUnChart "helm";
        ".*/values[^/]*%.ya?ml"        = dansUnChart "yaml.helm-values";
      };
    };

  # Neovim n'a pas de réglages pour `helm` : nécessaire pour commenter avec gc
  autoCmd = [
    {
      event   = "FileType";
      pattern = "helm";
      command = "setlocal commentstring={{/*\\ %s\\ */}}";
    }
  ];
}
