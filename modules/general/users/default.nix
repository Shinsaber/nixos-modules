{ config, lib, unstable, ... }:
with lib;
with types;  
{
  config =
  let
    mapUsers = f: attrsets.mapAttrs f config.shincraft.users;
  in
  {
    users.users = mapUsers ( name: cfg:
      let
        uc = cfg.user-config;
        passwordFile =
          if uc.hashedPasswordFile != null then uc.hashedPasswordFile
          else if uc.sopsPassword then config.sops.secrets."users/${name}-password".path
          else null;
      in {
        hashedPasswordFile          = mkIf (passwordFile != null) passwordFile;
        openssh.authorizedKeys.keys = uc.openssh.authorizedKeys;
      } // optionalAttrs (name != "root") {
        isNormalUser = true;
        uid          = uc.uid;
        group        = "users";
        extraGroups  = uc.extraGroups;
        useDefaultShell = true;
      });

    # Mots de passe depuis sops : déchiffrés avant la création des utilisateurs
    sops.secrets = mapAttrs' (name: _: nameValuePair "users/${name}-password" { neededForUsers = true; })
      (filterAttrs (_: cfg: cfg.user-config.sopsPassword && cfg.user-config.hashedPasswordFile == null)
        config.shincraft.users);

    assertions = [{
      assertion = all (cfg: cfg.user-config.sopsPassword -> config.shincraft.system.sops.enable)
        (attrValues config.shincraft.users);
      message   = "shincraft.users.<nom>.user-config.sopsPassword : activer shincraft.system.sops.";
    }];
    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
    };
    home-manager.users = mapUsers ( name: cfg: {
      imports = [ ./home.nix ];

      _module.args.unstable = unstable;

      shincraft = {
        home-config = cfg.home-config;
        gui.enable  = config.shincraft.gui.enable;
        tools.virtualisation.docker = config.shincraft.tools.virtualisation.docker;
      };

      home.username = name;

      # This value determines the Home Manager release that your
      # configuration is compatible with. This helps avoid breakage
      # when a new Home Manager release introduces backwards
      # incompatible changes.
      #
      # You can update Home Manager without changing this value. See
      # the Home Manager release notes for a list of state version
      # changes in each release.
      home.stateVersion = "21.03";
    });
  };
}
