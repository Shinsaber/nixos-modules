# Tableaux de bord Grafana du serveur de supervision : tableaux publiés (figés par version et
# empreinte, mis à jour en changeant la version) et vue d'ensemble écrite ici.
{ lib, pkgs, cfg, exporterNames, hostNames }:

let
  vm = { type = "prometheus";                      uid = "victoriametrics"; };
  vl = { type = "victoriametrics-logs-datasource"; uid = "victorialogs"; };

  grafanaCom = name: id: rev: hash: pkgs.fetchurl {
    name = "${name}-${toString rev}.json";
    url  = "https://grafana.com/api/dashboards/${toString id}/revisions/${toString rev}/download";
    inherit hash;
  };

  has = exporter: lib.elem exporter exporterNames;

  # `when` : condition d'installation (par défaut toujours), selon les exporters des cibles.
  # `replace` : textes remplacés dans le tableau (la construction échoue s'ils ont disparu).
  # VictoriaMetrics et VictoriaLogs de nixpkgs annoncent une version courte (`1.158.0`), pas
  # `victoria-metrics-…` : leurs tableaux trouvent le job par son nom.
  published = {
    node-exporter-full = {
      when     = has "node";
      src      = grafanaCom "node-exporter-full" 1860 46 "sha256-5Y3cXcU11MkB+U2pZIvD49Wue2946Y4YW86LKJlhzqM=";
    };
    victoriametrics = {
      src     = grafanaCom "victoriametrics" 10229 65 "sha256-l5kyg/uobHQiEWoDnqaCVsd/ofjFEGKkOUQgL5iB15A=";
      replace = [ { from = ''version=~\"victoria-metrics-.*\"''; to = ''job=\"victoriametrics\"''; } ];
    };
    victorialogs = {
      src     = grafanaCom "victorialogs" 22084 13 "sha256-9gWbPfD9klvxQLt0u1/pJnYaqTV/ZcfugIGq2Cb/KvQ=";
      replace = [ { from = ''version=~\"victoria-logs-.*\"''; to = ''job=\"victorialogs\"''; } ];
    };
    nginx = {
      when     = has "nginx";
      src      = pkgs.fetchurl {
        name = "nginx-exporter-1.5.5.json";
        url  = "https://raw.githubusercontent.com/nginx/nginx-prometheus-exporter/v1.5.5/grafana/dashboard.json";
        hash = "sha256-MguBjmf977MP9aPieLulHM1Vwp06YoWJYtVffsfSWCg=";
      };
    };
    # Avec PostgreSQL 17, les panneaux des checkpoints restent vides (compteurs déplacés hors de
    # pg_stat_bgwriter)
    postgresql = {
      when     = has "postgres";
      src      = grafanaCom "postgresql" 9628 8 "sha256-UhusNAZbyt7fJV/DhFUK4FKOmnTpG0R15YO2r+nDnMc=";
    };
    fail2ban = {
      when     = has "fail2ban";
      src      = pkgs.fetchurl {
        name = "fail2ban-exporter-0.10.3.json";
        url  = "https://gitlab.com/hctrdev/fail2ban-prometheus-exporter/-/raw/v0.10.3/_examples/grafana/dashboard.json";
        hash = "sha256-Dyo10Y368ubwcGPlfLW2shSQbKmyr52d3Tt0uiBT9Gs=";
      };
    };
    proxmox = {
      when = cfg.proxmox.enable;
      src  = grafanaCom "proxmox" 10347 5 "sha256-rHtSUxuvD9ZWO4QZdC2AtzhDmtXbaBmqLLt7EcaFjv8=";
    };
    # Tableau de l'auteur de mktxp
    mikrotik = {
      when = cfg.routers != {};
      src  = grafanaCom "mikrotik-mktxp" 13679 32 "sha256-P3L5/tD7VEY/7g9FvXn8uWNqKkEW2cnMvhbiELTpvSU=";
    };
  };
  installed = lib.filterAttrs (_: d: d.when or true) published;

  # Exports grafana.com : la variable de source de données des tableaux pointe sur VictoriaMetrics, et
  # les `${DS_PROMETHEUS}`, que rien ne remplace au provisionnement, reprennent cette variable ou, à
  # défaut de variable, désignent directement VictoriaMetrics
  sanitize = pkgs.writeText "shincraft-dashboard.jq" ''
    del(.__inputs, .__requires, .__elements)
    | ([.templating.list[]? | select(.type == "datasource" and .query == "prometheus") | .name][0]) as $ds
    | if $ds == null then
        walk(if type == "string" then gsub("\\$\\{DS_PROMETHEUS\\}"; "${vm.uid}") else . end)
      else
        walk(if type == "string" then gsub("\\$\\{DS_PROMETHEUS\\}"; "''${" + $ds + "}") else . end)
        | .templating.list |= map(if .type == "datasource" and .query == "prometheus"
                                  then .current = { text: "VictoriaMetrics", value: "${vm.uid}" }
                                  else . end)
      end
  '';

  # Vue d'ensemble : santé de la collecte, des services et du stockage

  maxPct    = if cfg.logs.maxDiskUsagePercent == null then 90 else cfg.logs.maxDiskUsagePercent;
  # Une ligne par exporter collecté, plus VictoriaMetrics, VictoriaLogs, Grafana, Proxmox, mktxp,
  # et la chaîne d'alerte (deux vmalert, Alertmanager)
  collected = lib.length (lib.concatMap (t: lib.attrNames t.exporters) (lib.attrValues cfg.targets)) + 3
    + (if cfg.proxmox.enable then 1 else 0) + (if cfg.routers != {} then 1 else 0)
    + (if cfg.alerting.enable then 3 else 0);

  thresholds = steps: {
    mode  = "absolute";
    steps = lib.imap0 (i: s: { color = s.color; value = if i == 0 then null else s.value; }) steps;
  };
  # Le dernier journal reçu date de plus de 15 min (orange) ou d'une heure (rouge)
  ageSteps = [ { color = "green"; } { color = "orange"; value = 900; } { color = "red"; value = 3600; } ];
  sourceAges = "_time:7d | stats by (remote_ip) max(_time) as dernier"
             + " | math (now() - dernier) / 1e9 as age | fields remote_ip, age";

  stat = title: description: datasource: target: steps: {
    type        = "stat";
    inherit title description datasource;
    targets     = [ (target // { refId = "A"; inherit datasource; }) ];
    fieldConfig = { defaults = { color.mode = "thresholds"; thresholds = thresholds steps; }; overrides = []; };
    options     = {
      colorMode     = "background";
      graphMode     = "none";
      textMode      = "value";
      reduceOptions = { calcs = [ "lastNotNull" ]; fields = ""; values = false; };
    };
  };
  okRed = [ { color = "green"; } { color = "red"; value = 1; } ];

  timelineHeight = 3 + (collected * 2 + 2) / 3;

  panels = [
    (stat "Cibles injoignables" "Exporters et services qui ne répondent pas à la collecte (métrique `up`)"
      vm { expr = "count(up == 0) or vector(0)"; instant = true; } okRed
      // { gridPos = { x = 0; y = 0; w = 6; h = 4; }; })

    (stat "Unités systemd en échec" "Services en échec sur les machines collectées (sauvegarde ratée, service planté…)"
      vm { expr = ''count(node_systemd_unit_state{state="failed"} == 1) or vector(0)''; instant = true; } okRed
      // { gridPos = { x = 6; y = 0; w = 6; h = 4; }; })

    (stat "Sources de journaux muettes" "Sources sans journal reçu depuis plus d'une heure (sur les 7 derniers jours)"
      vl { expr = "${sourceAges} | filter age:>3600 | stats count() as muettes"; queryType = "stats"; } okRed
      // { gridPos = { x = 12; y = 0; w = 6; h = 4; }; timeFrom = "7d"; hideTimeOverride = true; })

    {
      type        = "gauge";
      title       = "Disque des bases";
      description = "Occupation du disque de VictoriaLogs : au-delà de ${toString maxPct} %, il supprime les jours les plus anciens";
      datasource  = vm;
      gridPos     = { x = 18; y = 0; w = 6; h = 4; };
      targets     = [{
        refId = "A"; datasource = vm; instant = true;
        expr  = ''100 * (1 - max(vl_free_disk_space_bytes{job="victorialogs"}) / max(vl_total_disk_space_bytes{job="victorialogs"}))'';
      }];
      fieldConfig = {
        defaults  = {
          unit       = "percent"; min = 0; max = 100; decimals = 0;
          thresholds = thresholds [ { color = "green"; } { color = "orange"; value = maxPct - 10; } { color = "red"; value = maxPct; } ];
        };
        overrides = [];
      };
      options = { reduceOptions = { calcs = [ "lastNotNull" ]; fields = ""; values = false; }; showThresholdMarkers = true; };
    }

    {
      type        = "state-timeline";
      title       = "Collecte";
      description = "Réponse de chaque exporter à la collecte (métrique `up`)";
      datasource  = vm;
      gridPos     = { x = 0; y = 4; w = 24; h = timelineHeight; };
      targets     = [{ refId = "A"; datasource = vm; expr = "up"; legendFormat = "{{host}} · {{job}}"; }];
      fieldConfig = {
        defaults  = {
          color.mode = "thresholds";
          # Couleur par seuil (prioritaire sur celle des correspondances) : rouge sauf à 1
          thresholds = thresholds [ { color = "red"; } { color = "green"; value = 1; } ];
          mappings   = [{
            type    = "value";
            options = {
              "0" = { text = "injoignable"; color = "red";   index = 0; };
              "1" = { text = "OK";          color = "green"; index = 1; };
            };
          }];
        };
        overrides = [];
      };
      options = { mergeValues = true; showValue = "never"; rowHeight = 0.8; legend.showLegend = false; };
    }

    {
      type        = "table";
      title       = "Unités systemd en échec";
      datasource  = vm;
      gridPos     = { x = 0; y = 4 + timelineHeight; w = 12; h = 8; };
      targets     = [{
        refId = "A"; datasource = vm; instant = true; format = "table";
        expr  = ''node_systemd_unit_state{state="failed"} == 1'';
      }];
      transformations = [
        { id = "filterFieldsByName"; options.include.names = [ "host" "name" ]; }
        { id = "organize";           options.renameByName  = { host = "Machine"; name = "Unité"; }; }
      ];
      fieldConfig = { defaults = {}; overrides = []; };
      options.sortBy = [ { displayName = "Machine"; desc = false; } ];
    }

    {
      type        = "table";
      title       = "Dernier journal reçu";
      description = "Par adresse d'envoi (`remote_ip`), sur les 7 derniers jours";
      datasource  = vl;
      gridPos     = { x = 12; y = 4 + timelineHeight; w = 12; h = 8; };
      timeFrom    = "7d";
      hideTimeOverride = true;
      targets     = [{ refId = "A"; datasource = vl; expr = sourceAges; queryType = "stats"; }];
      transformations = [
        { id = "labelsToFields"; options = {}; }
        { id = "merge";          options = {}; }
        { id = "filterFieldsByName"; options.include.names = [ "remote_ip" "Value" ]; }
        {
          id      = "organize";
          options = { renameByName = { remote_ip = "Source"; Value = "Dernier journal (âge)"; }; indexByName = { remote_ip = 0; Value = 1; }; };
        }
      ];
      fieldConfig = {
        defaults  = {};
        overrides = [
          {
            matcher    = { id = "byName"; options = "Source"; };
            properties = [{
              id    = "mappings";
              value = [{ type = "value"; options = lib.mapAttrs (addr: host: { text = host; }) hostNames; }];
            }];
          }
          {
            matcher    = { id = "byName"; options = "Dernier journal (âge)"; };
            properties = [
              { id = "unit";       value = "s"; }
              { id = "decimals";   value = 0; }
              { id = "thresholds"; value = thresholds ageSteps; }
              { id = "custom.cellOptions"; value = { type = "color-background"; }; }
            ];
          }
        ];
      };
      options.sortBy = [ { displayName = "Dernier journal (âge)"; desc = true; } ];
    }

    {
      type        = "timeseries";
      title       = "Journaux reçus";
      description = "Entrées reçues par source, par adresse d'envoi (`remote_ip`)";
      datasource  = vl;
      gridPos     = { x = 0; y = 12 + timelineHeight; w = 12; h = 8; };
      targets     = [{
        refId = "A"; datasource = vl; queryType = "statsRange";
        expr  = "* | stats by (remote_ip) count() as entrees"; legendFormat = "{{remote_ip}}";
      }];
      transformations = lib.mapAttrsToList (addr: host: {
        id      = "renameByRegex";
        options = { regex = "^${lib.escapeRegex addr}$"; renamePattern = host; };
      }) hostNames;
      fieldConfig = { defaults = { unit = "short"; custom.drawStyle = "bars"; custom.stacking.mode = "normal"; }; overrides = []; };
      options.legend = { displayMode = "list"; placement = "bottom"; showLegend = true; };
    }

    {
      type        = "timeseries";
      title       = "Taille des bases";
      description = "Place occupée sur le disque par les métriques et les journaux";
      datasource  = vm;
      gridPos     = { x = 12; y = 12 + timelineHeight; w = 12; h = 8; };
      targets     = [
        { refId = "A"; datasource = vm; expr = ''sum(vm_data_size_bytes{job="victoriametrics"})''; legendFormat = "VictoriaMetrics"; }
        { refId = "B"; datasource = vm; expr = ''sum(vl_data_size_bytes{job="victorialogs"})'';    legendFormat = "VictoriaLogs"; }
      ];
      fieldConfig = { defaults = { unit = "bytes"; min = 0; }; overrides = []; };
      options.legend = { displayMode = "list"; placement = "bottom"; showLegend = true; };
    }
  ];

  overview = pkgs.writeText "vue-d-ensemble.json" (builtins.toJSON {
    uid           = "shincraft-overview";
    title         = "Vue d'ensemble";
    tags          = [ "shincraft" ];
    schemaVersion = 41;
    refresh       = "1m";
    time          = { from = "now-6h"; to = "now"; };
    templating    = { list = []; };
    panels        = lib.imap1 (id: p: p // { inherit id; }) panels;
  });
in
pkgs.runCommand "shincraft-grafana-dashboards" {
  nativeBuildInputs = [ pkgs.jq ];
  # Fichiers installés et noms des sources de journaux, vérifiés par les tests sans construire
  passthru.files = map (name: "${name}.json") (lib.attrNames installed) ++ [ "vue-d-ensemble.json" ];
  passthru.hostNames = hostNames;
} ''
  mkdir $out
  ${lib.concatStrings (lib.mapAttrsToList (name: d: ''
    substitute ${d.src} ${name}.json ${lib.concatMapStringsSep " " (r:
      "--replace-fail ${lib.escapeShellArg r.from} ${lib.escapeShellArg r.to}") (d.replace or [])}
    jq -f ${sanitize} ${name}.json > $out/${name}.json
  '') installed)}
  cp ${overview} $out/vue-d-ensemble.json
''
