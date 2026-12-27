{ config, lib, pkgs, ... }:

# Dictée vocale de CloudCLI, transcrite sur la machine par whisper.cpp (API compatible OpenAI).
# Un seul serveur pour tous les projets : le modèle n'est chargé qu'une fois. Il n'a aucun réseau ; chaque projet
# le joint par son propre localhost, où systemd écoute et relaie. Démarré à la première dictée, arrêté ensuite.
#
# Unités nommées `voice-cloudcli…` et non `cloudcli-voice…`, qui serait le nom du service d'un projet `voice`.
let
  root     = config.shincraft.server.cloudcli;
  cfg      = root.voice;
  projects = lib.attrValues root.projects;
  server   = "voice-cloudcli.service";
  address  = "127.0.0.1:${toString cfg.port}";
  apiPath  = "/v1";

  hardening = {
    DynamicUser             = true;
    PrivateNetwork          = true;
    CapabilityBoundingSet   = "";
    ProtectSystem           = "strict";
    ProtectHome             = true;
    PrivateDevices          = true;
    ProtectClock            = true;
    ProtectHostname         = true;
    ProtectKernelTunables   = true;
    ProtectKernelModules    = true;
    ProtectKernelLogs       = true;
    ProtectControlGroups    = true;
    RestrictAddressFamilies = [ "AF_INET" "AF_UNIX" ];
    RestrictNamespaces      = true;
    RestrictRealtime        = true;
    LockPersonality         = true;
    SystemCallArchitectures = "native";
    SystemCallFilter        = [ "@system-service" ];
    UMask                   = "0077";
  };
in
with lib;
with types;
{
  options.shincraft.server.cloudcli.voice = {
    enable = mkEnableOption "la dictée vocale (micro de CloudCLI) transcrite sur la machine par whisper.cpp";

    package = mkPackageOption pkgs "whisper-cpp" {};

    model = mkOption {
      type        = path;
      default     = pkgs.fetchurl {
        url  = "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo-q5_0.bin";
        hash = "sha256-OUIhcJzVrR9AxG5gMcphvOiJMebgiMGIKUxtWlX/p+I=";
      };
      defaultText = literalMD "`ggml-large-v3-turbo-q5_0.bin` (548 Mo)";
      description = "Modèle Whisper au format ggml (https://huggingface.co/ggerganov/whisper.cpp)";
    };

    language = mkOption {
      type        = str;
      default     = "fr";
      example     = "auto";
      description = "Langue dictée (code ISO 639-1), ou `auto` pour la détecter à chaque enregistrement";
    };

    threads = mkOption {
      type        = ints.positive;
      default     = 4;
      description = "Fils d'exécution d'une transcription (au plus le nombre de cœurs)";
    };

    port = mkOption {
      type        = port;
      default     = 8178;
      description = "Port du service vocal sur le localhost de chaque projet";
    };

    idleTimeout = mkOption {
      type        = str;
      default     = "10min";
      example     = "1h";
      description = "Durée sans dictée avant de décharger le modèle ; il est rechargé à la dictée suivante";
    };

    memoryMax = mkOption {
      type        = str;
      default     = "2G";
      description = "Mémoire maximale du service vocal, en plus de celle des projets";
    };

    timeout = mkOption {
      type        = ints.positive;
      default     = 300;
      description = ''
        Durée maximale d'une transcription, en secondes (CloudCLI et vhosts locaux). Un reverse proxy placé devant
        doit attendre aussi longtemps : `readTimeout` de `shincraft.server.nginx.domain`.
      '';
    };
  };

  config = mkIf (root.enable && cfg.enable) {
    services.nginx.virtualHosts = listToAttrs (map (p: nameValuePair p.hostName {
      locations."/".extraConfig = "proxy_read_timeout ${toString cfg.timeout}s;";
    }) (filter (p: p.hostName != null) projects));

    systemd.services = mkMerge ([ {
      voice-cloudcli = {
        description   = "Transcription vocale de CloudCLI (whisper.cpp)";
        # Démarré et retenu par les relais des projets
        unitConfig.StopWhenUnneeded = true;
        serviceConfig = hardening // {
          ExecStart = escapeShellArgs [
            (getExe' cfg.package "whisper-server")
            "--host" "127.0.0.1" "--port" (toString cfg.port)
            "--inference-path" "${apiPath}/audio/transcriptions"
            "--model" "${cfg.model}"
            "--language" cfg.language
            "--threads" (toString cfg.threads)
            "--convert"        # les navigateurs enregistrent en WebM ou MP4
            "--tmp-dir" "/tmp"
            "--suppress-nst"   # pas de « [Musique] » ni autres annotations de bruits
          ];
          # Actif seulement une fois le modèle chargé : la première dictée attend au lieu d'échouer
          ExecStartPost   = "${getExe pkgs.curl} -sf -o /dev/null --retry 60 --retry-delay 1 --retry-connrefused http://${address}/health";
          TimeoutStartSec = "90s";
          PrivateTmp      = true;
          MemoryMax       = cfg.memoryMax;
        };
      };
    } ] ++ map (p: {
      # Relais : la socket reçue est dans l'espace réseau du projet, la connexion sortante dans celui de whisper
      "voice-cloudcli-${p.name}" = {
        description   = "Relais vocal du projet ${p.name}";
        bindsTo       = [ server ];
        after         = [ server ];
        unitConfig.JoinsNamespaceOf = server;
        serviceConfig = hardening // {
          ExecStart = "${config.systemd.package}/lib/systemd/systemd-socket-proxyd --exit-idle-time=${escapeShellArg cfg.idleTimeout} ${address}";
        };
      };

      "cloudcli-${p.name}".environment = {
        VOICE_API_BASE_URL = "http://${address}${apiPath}";
        VOICE_TIMEOUT_MS   = toString (cfg.timeout * 1000);
      };
    }) projects);

    systemd.sockets = listToAttrs (map (p: nameValuePair "voice-cloudcli-${p.name}" {
      description = "Service vocal sur le localhost du projet ${p.name}";
      wantedBy    = [ "multi-user.target" ];
      requires    = [ "cloudcli-netns-${p.name}.service" ];
      after       = [ "cloudcli-netns-${p.name}.service" ];
      # Par défaut une socket précède sockets.target, donc l'espace réseau du projet : cycle
      unitConfig.DefaultDependencies = false;
      conflicts   = [ "shutdown.target" ];
      before      = [ "shutdown.target" ];
      listenStreams = [ address ];
      socketConfig.NetworkNamespacePath = "/run/netns/cc-${p.name}";
    }) projects);
  };
}
