{pkgs, ... }:
let
  # Claude Code 2.1.354 apporte Opus 5.6, nixos-unstable n'a encore que la 2.1.347 (version et
  # empreintes reprises de nixpkgs master). La surcharge s'efface quand unstable a au moins cette version.
  claudeCodeVersion = "2.1.354";
  claudeCodeSources = {
    x86_64-linux  = { arch = "linux-x64";   hash = "sha256-royc4+IMTHh2Elqo89dQpfTM7KpUHiIHFMVSKj+qDWQ="; };
    aarch64-linux = { arch = "linux-arm64"; hash = "sha256-jAyl9te1T0G9bGfxWvHTZOvMlEhDGY+gQeBdLtEylBo="; };
  };
  claudeCodeUnstable = pkgs.vscode-extensions.anthropic.claude-code;
  claudeCode =
    if pkgs.lib.versionAtLeast claudeCodeUnstable.version claudeCodeVersion then claudeCodeUnstable
    else claudeCodeUnstable.overrideAttrs {
      version = claudeCodeVersion;
      src     = pkgs.vscode-utils.fetchVsixFromVscodeMarketplace ({
        name      = "claude-code";
        publisher = "anthropic";
        version   = claudeCodeVersion;
      } // claudeCodeSources.${pkgs.stdenv.hostPlatform.system});
    };
in
{
  enable = true;
  package = pkgs.vscode;
  mutableExtensionsDir = false;
  profiles.default.enableUpdateCheck = false;
  profiles.default.enableExtensionUpdateCheck = false;
  profiles.default.extensions = with pkgs.vscode-extensions; [
    # Nix file code
    bbenoist.nix
    jnoortheen.nix-ide
    # Go
    #golang.Go
    # Vue
    #Vue.volar
    # Java
    redhat.java
    mathiasfrohlich.kotlin
    vscjava.vscode-gradle
    vscjava.vscode-java-test
    vscjava.vscode-java-debug
    vscjava.vscode-maven
    vscjava.vscode-java-dependency
    # The Remote - SSH extension lets you use any remote machine with a SSH server as your development environment. This can greatly simplify development and troubleshooting in a wide variety of situations.
    ms-vscode-remote.remote-ssh
    ms-azuretools.vscode-containers
    # It helps you to easily access your projects, no matter where they are located. Don't miss those important projects anymore.
    alefragnani.project-manager
    # LanguageTool integration for VS Code
    davidlday.languagetool-linter

    #ms-toolsai.jupyter
    #johnpapa.vscode-peacock

    claudeCode

    # All you need for Markdown (keyboard shortcuts, table of contents, auto preview and more).
    yzhang.markdown-all-in-one
    # Rich PlantUML support for Visual Studio Code.
    jebbs.plantuml
    # Prettier is an opinionated code formatter. It enforces a consistent style by parsing your code and re-printing it with its own rules that take the maximum line length into account, wrapping code when necessary.
    esbenp.prettier-vscode
    # This extension integrates GitLab into Visual Studio Code.
    gitlab.gitlab-workflow
    hediet.vscode-drawio
    #continue.continue
    
    ms-kubernetes-tools.vscode-kubernetes-tools
    redhat.vscode-yaml
    tim-koehler.helm-intellisense

    #vscodevim.vim
    redhat.vscode-yaml

  ] ++ pkgs.vscode-utils.extensionsFromVscodeMarketplace [
      # Dendron is an open-source, local-first, markdown-based, note-taking tool.
      {
        name = "dendron";
        publisher = "dendron";
        version = "0.124.0";
        sha256 = "sha256-/hxgmmiMUfBtPt5BcuNvtXs3LzDmPwDuUOyDf2udHws=";
      }
      #{
      #  name = "dendron-paste-image";
      #  publisher = "dendron";
      #  version = "1.1.1";
      #  sha256 = "sha256-SlW8MEWBgf8cJsdSzeegqPiAlEvlnrxuvrJJdhHwq2E=";
      #}
  ];
  profiles.default.userSettings = {
    terminal.integrated.defaultProfile.linux = "bash";
    files.autoSave = "off";
    files.exclude = {
      "**/.git"      = true;
      "**/.svn"      = true;
      "**/.hg"       = true;
      "**/.mvn"      = true;
      "**/CVS"       = true;
      "**/.DS_Store" = true;
      "**/Thumbs.db" = true;
      "/target"      = true;
    };
    nix = {
      enableLanguageServer = true;
      serverPath = "nil";
      formatterPath = "nixpkgs-fmt";
    };
    editor = {
      formatOnSave = true;
      tabSize = 2;
      fontFamily = "'FiraCode Nerd Font', 'Droid Sans Mono', 'monospace', monospace";
      defaultFormatter = "esbenp.prettier-vscode";
      bracketPairColorization = {
        enabled = true;
        independentColorPoolPerBracketType = false;
      }; 
    };
    languageToolLinter.languageTool.ignoredWordsGlobal = [
      "opnsense"
    ];
    gitlab.showPipelineUpdateNotifications = true;
    extensions.autoCheckUpdates = false;
    update.mode = "none";
    hediet.vscode-drawio = {
      offline = true;
      theme = "dark"; # automatic, min, atlas, dark, Kennedy, sketch
      resizeImages = null;
    };
    vscode-pets = {
      petSize = "large";
      position = "explorer";
      petColor = "black";
    };
    chat.viewSessions.orientation = "stacked";
    projectManager.tags = [
      "Personal"
      "Professional"
      "OpenSource"
    ];
    continue.telemetryEnabled = false;
    redhat.telemetry.enabled = false;
    "[json]" = {
      "editor.defaultFormatter" = "esbenp.prettier-vscode";
    };
  };
  profiles.default.userTasks = {
    #version = "2.0.0";
    #tasks = [
    #    {
    #    type = "shell";
    #    label = "Hello task";
    #    command = "hello";
    #    }
    #];
  };
}
