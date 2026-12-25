# Serveur ntfy (notifications push) : accès refusé par défaut, utilisateurs, droits par sujet et
# jetons déclarés ici. Les empreintes de mot de passe et les jetons arrivent en credentials
# systemd : la configuration complète est écrite au démarrage dans /run (rien de secret dans le store).
{ config, lib, pkgs, ... }:

let
  cfg  = config.shincraft.server.ntfy;
  sops = config.shincraft.system.sops.enable;
  ntfy = config.services.ntfy-sh;

  # Fichier fourni par le host, sinon secret sops du même nom
  secretPath = file: name: if file != null then file
    else if sops then config.sops.secrets.${name}.path
    else "/run/secrets/${name}";

  hashSecretName  = name: "ntfy/${name}-password-hash";
  tokenSecretName = name: "ntfy/${name}-token";

  runDir = "/run/ntfy-sh";
  ntfyBin = "${ntfy.package}/bin/ntfy";

  withPassword = lib.filterAttrs (_: u: u.password) cfg.users;
  withToken    = lib.filterAttrs (_: u: u.token) cfg.users;

  # Configuration du store complétée par les utilisateurs, droits et jetons. Un utilisateur sans
  # mot de passe (jeton seul) reçoit l'empreinte d'un mot de passe aléatoire, jamais conservé.
  ntfyConfig = pkgs.writeShellScript "ntfy-config" ''
    set -euo pipefail
    umask 077
    out=${runDir}/server.yml
    cat ${config.environment.etc."ntfy/server.yml".source} > $out.new
    printf '\n' >> $out.new
    user_hash() {
      if [ -s "$CREDENTIALS_DIRECTORY/$1-password" ]; then
        tr -d '\n' < "$CREDENTIALS_DIRECTORY/$1-password"
      else
        pw=$(${pkgs.coreutils}/bin/od -An -tx1 -N24 /dev/urandom | tr -d ' \n')
        printf '%s\n%s\n' "$pw" "$pw" | ${ntfyBin} user hash 2>/dev/null \
          | grep -oE '[$]2[aby][$][0-9]{2}[$][./A-Za-z0-9]{53}'
      fi
    }
    echo 'auth-users:' >> $out.new
    ${lib.concatStrings (lib.mapAttrsToList (name: _: ''
      printf '  - "%s:%s:user"\n' ${name} "$(user_hash ${name})" >> $out.new
    '') cfg.users)}
    echo 'auth-access:' >> $out.new
    ${lib.concatStrings (lib.concatLists (lib.mapAttrsToList (name: u: lib.mapAttrsToList (topic: perm: ''
      printf '  - "%s:%s:%s"\n' ${name} ${lib.escapeShellArg topic} ${perm} >> $out.new
    '') u.topics) cfg.users))}
    echo 'auth-tokens:' >> $out.new
    ${lib.concatStrings (lib.mapAttrsToList (name: _: ''
      printf '  - "%s:%s:declare"\n' ${name} "$(tr -d '\n' < "$CREDENTIALS_DIRECTORY/${name}-token")" >> $out.new
    '') withToken)}
    mv $out.new $out
  '';

  # Abonnements en flux continu (JSON, SSE) : réponse transmise sans tampon
  streaming = ''
    proxy_buffering off;
    proxy_request_buffering off;
    proxy_read_timeout 3m;
  '';

  # ntfy servi par un sous-domaine du reverse proxy de cette machine (`vhost = false`)
  proxyDomains = config.shincraft.server.nginx.domain;
  proxied = lib.any (domain: lib.any (sub: "${sub}.${domain}" == cfg.hostName) (lib.attrNames proxyDomains.${domain}))
    (lib.attrNames proxyDomains);

  userModule = { name, ... }: with lib.types; {
    options = {
      topics = lib.mkOption {
        type        = attrsOf (enum [ "read-only" "write-only" "read-write" ]);
        default     = {};
        example     = { alertes = "read-only"; };
        description = "Droits par sujet (`*` permis dans le nom : `alertes*`)";
      };
      password = lib.mkOption {
        type        = bool;
        default     = true;
        description = ''
          Connexion par mot de passe (applis, interface web) : empreinte bcrypt dans `passwordHashFile`.
          false : jeton seulement (compte d'un service).
        '';
      };
      passwordHashFile = lib.mkOption {
        type        = nullOr str;
        default     = null;
        description = "Empreinte bcrypt du mot de passe, `ntfy user hash` (défaut : secret sops `ntfy/${name}-password-hash`)";
      };
      token = lib.mkEnableOption "jeton d'accès (`tk_…`, `ntfy token generate`), pour publier depuis un service";
      tokenFile = lib.mkOption {
        type        = nullOr str;
        default     = null;
        description = "Jeton d'accès (défaut : secret sops `ntfy/${name}-token`)";
      };
    };
  };
in
with lib;
with types;
{
  options.shincraft.server.ntfy = {
    enable = mkEnableOption "ntfy : notifications push, accès refusé sans compte";
    hostName = mkOption {
      type        = str;
      example     = "ntfy.mondomaine.fr";
      description = "Domaine public de ntfy (HTTPS sur le reverse proxy), celui des applis";
    };
    port = mkOption {
      type        = port;
      default     = 2586;
      description = "Port de ntfy, en écoute sur 127.0.0.1";
    };
    vhost = mkOption {
      type        = bool;
      default     = true;
      description = ''
        vhost nginx local (port 80) pour un reverse proxy sur une autre machine, avec `openFirewall`.
        false si ntfy tourne sur la machine du reverse proxy : son sous-domaine pointe alors
        directement sur 127.0.0.1:`port`.
      '';
    };
    openFirewall = mkOption {
      type        = bool;
      default     = false;
      description = "Ouvrir le port 80 au reverse proxy (voir `shincraft.server.reverseProxies`)";
    };
    users = mkOption {
      type        = attrsOf (submodule userModule);
      default     = {};
      example     = literalExpression ''
        {
          moi        = { topics.alertes = "read-only"; };
          monitoring = { password = false; token = true; topics.alertes = "write-only"; };
        }
      '';
      description = "Comptes ntfy, seuls à pouvoir lire ou publier (le reste est refusé)";
    };
    iosPush = mkEnableOption ''
      notifications sur iOS : demandes de relève relayées par ntfy.sh (`upstream-base-url`). Seul un
      identifiant de message part chez ntfy.sh, pas son contenu'';
  };

  config = mkIf cfg.enable {
    services.ntfy-sh = {
      enable   = true;
      settings = {
        base-url            = "https://${cfg.hostName}";
        listen-http         = "127.0.0.1:${toString cfg.port}";
        behind-proxy        = true;
        auth-default-access = "deny-all";
        enable-login        = true;
        enable-signup       = false;
        require-login       = true;
        upstream-base-url   = mkIf cfg.iosPush "https://ntfy.sh";
      };
    };

    systemd.services.ntfy-sh.serviceConfig = {
      LoadCredential =
        mapAttrsToList (name: u: "${name}-password:${secretPath u.passwordHashFile (hashSecretName name)}") withPassword
        ++ mapAttrsToList (name: u: "${name}-token:${secretPath u.tokenFile (tokenSecretName name)}") withToken;
      ExecStartPre = ntfyConfig;
      ExecStart    = mkForce "${ntfyBin} serve -c ${runDir}/server.yml";
      UMask        = "0077";
    };

    sops.secrets = mkIf sops (mkMerge [
      (mapAttrs' (name: _: nameValuePair (hashSecretName name) { restartUnits = [ "ntfy-sh.service" ]; })
        (filterAttrs (_: u: u.passwordHashFile == null) withPassword))
      (mapAttrs' (name: _: nameValuePair (tokenSecretName name) { restartUnits = [ "ntfy-sh.service" ]; })
        (filterAttrs (_: u: u.tokenFile == null) withToken))
    ]);

    services.nginx = mkMerge [
      (mkIf cfg.vhost {
        enable = true;
        virtualHosts.${cfg.hostName}.locations."/" = {
          proxyPass                = "http://127.0.0.1:${toString cfg.port}";
          proxyWebsockets          = true;
          recommendedProxySettings = true;
          extraConfig              = streaming + "client_max_body_size 1m;\n";
        };
      })
      # Sur le reverse proxy : même réglage ajouté à son sous-domaine
      (mkIf (!cfg.vhost && proxied) {
        virtualHosts.${cfg.hostName}.locations."/".extraConfig = streaming;
      })
    ];
    networking.firewall.allowedTCPPorts = mkIf (cfg.vhost && cfg.openFirewall) [ 80 ];

    assertions = [
      {
        assertion = all (name: builtins.match "[A-Za-z0-9_-]+" name != null) (attrNames cfg.users)
          && all (u: all (t: builtins.match "[A-Za-z0-9_*-]+" t != null) (attrNames u.topics)) (attrValues cfg.users);
        message   = "shincraft.server.ntfy.users : noms et sujets limités à lettres, chiffres, `_` et `-` (`*` permis dans un sujet).";
      }
      {
        assertion = all (u: u.password || u.token) (attrValues cfg.users);
        message   = "shincraft.server.ntfy.users : un compte sans mot de passe doit avoir un jeton (`token = true`).";
      }
      {
        assertion = (any (u: (u.password && u.passwordHashFile == null) || (u.token && u.tokenFile == null))
                      (attrValues cfg.users)) -> sops;
        message   = "shincraft.server.ntfy.users : fournir les fichiers de secrets ou activer shincraft.system.sops.";
      }
    ];
  };
}
