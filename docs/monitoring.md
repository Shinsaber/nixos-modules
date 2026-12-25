# Supervision (`shincraft.server.monitoring` + `shincraft.system.monitoring`)

Métriques et journaux de toutes les machines, conservés un an sur une VM dédiée :

- **VictoriaMetrics** stocke les métriques, que le serveur collecte sur les exporters des machines ;
- **VictoriaLogs** stocke les journaux, que les machines envoient (journal systemd, syslog) ;
- **Grafana** sert à les consulter, derrière le reverse proxy, avec le SSO Kanidm ;
- **vmalert** et **Alertmanager** lèvent les [alertes](#alertes) : ntfy, SMS en secours, e-mail.

Deux modules :

- `shincraft.system.monitoring` est l'**agent**, activé sur chaque VM NixOS (le serveur compris) ;
- `shincraft.server.monitoring` est le **serveur**, sur la VM de supervision.

Les valeurs ci-dessous sont des exemples : serveur `192.168.1.20`, reverse proxy `192.168.1.10`,
VM `web` en `192.168.1.30`, hôte Proxmox `192.168.1.5`, routeur `192.168.1.1`, VPN `10.8.0.0/24`.

## Flux réseau

À autoriser sur le pare-feu du réseau si le serveur est dans une zone isolée :

| De                   | Vers                      | Port                       | Rôle                                                    |
| -------------------- | ------------------------- | -------------------------- | ------------------------------------------------------- |
| reverse proxy        | serveur                   | 80/tcp                     | Grafana                                                 |
| serveur              | machines collectées       | 9100, 9191, 9113, 9187/tcp | collecte : node, fail2ban, nginx, PostgreSQL            |
| agents, hôte Proxmox | serveur                   | 9429/tcp                   | envoi du journal systemd                                |
| routeur              | serveur                   | 5514/udp                   | syslog                                                  |
| serveur              | hôte Proxmox              | 8006/tcp                   | API Proxmox (pve-exporter, jeton en lecture seule)      |
| serveur              | routeur                   | 8729/tcp                   | API-SSL RouterOS (mktxp, utilisateur en lecture seule)  |
| serveur              | Kanidm (adresse publique) | 443/tcp                    | connexion SSO : Grafana échange le code contre un jeton |
| serveur              | S3                        | 443/tcp                    | sauvegardes restic                                      |
| serveur              | ntfy (adresse publique)   | 443/tcp                    | notifications des alertes                               |
| serveur              | `smsapi.free-mobile.fr`   | 443/tcp                    | SMS de secours                                          |
| serveur              | serveur SMTP              | 587 ou 465/tcp             | e-mail des avertissements                               |
| serveur              | service de battement      | 443/tcp                    | battement de cœur (ex. `hc-ping.com`)                   |

Si le sous-domaine de Kanidm a un `allowFrom` sur le proxy, y ajouter le serveur de supervision.

## Agent (`shincraft.system.monitoring`)

```nix
shincraft.system.monitoring = {
  enable  = true;
  server  = "192.168.1.20";   # serveur de supervision
  address = "192.168.1.30";   # cette machine, vue du serveur
};
```

| Option     | Rôle                                                                           |
| ---------- | ------------------------------------------------------------------------------ |
| `enable`   | Active l'agent                                                                 |
| `server`   | IP du serveur : la seule autorisée à lire les exporters                        |
| `address`  | IP de cette machine, reprise dans `target`                                     |
| `logs`     | Envoyer le journal systemd au serveur (défaut : `true`)                        |
| `logsPort` | Port de réception du journal sur le serveur (défaut : `9429`)                  |
| `target`   | Lecture seule : adresse et ports des exporters actifs, à reporter côté serveur |

Ce que fait l'agent :

- **node exporter** (port 9100), avec le collecteur `systemd` (état des unités) ;
- exporters **fail2ban** (9191), **nginx** (9113, page d'état `/nginx_status` lisible depuis
  la machine seulement) et **PostgreSQL** (9187), activés quand le service tourne sur la machine.
  Ils sont posés en `mkDefault` et peuvent être désactivés :
  `services.prometheus.exporters.postgres.enable = false;` ;
- ports des exporters ouverts **au seul serveur** (règles iptables ; nftables n'est pas géré) ;
- **`systemd-journal-upload`** envoie le journal au serveur. Il garde la position du dernier
  envoi et réessaie toutes les 30 s : une coupure du serveur ne fait rien perdre tant que les
  entrées sont encore dans le journal local de la machine.

⚠ Le journal part en **HTTP sans chiffrement** : réserver cet envoi à un réseau local de confiance.

## Serveur (`shincraft.server.monitoring`)

```nix
{ config, self, ... }:
{
  shincraft.system.sops.enable = true;   # secrets Grafana et sauvegarde

  shincraft.system.backup = {
    enable   = true;
    bucket   = "monitoring";             # bucket dédié, voir plus bas
    hostname = "s3.gra.io.cloud.ovh.net";
    region   = "gra";
    key      = "<access key ID>";
  };

  shincraft.server.reverseProxies = [ "192.168.1.10" ];   # port 80 réservé au proxy

  # Le serveur se supervise lui-même
  shincraft.system.monitoring = { enable = true; server = "192.168.1.20"; address = "192.168.1.20"; };

  shincraft.server.monitoring = {
    enable       = true;
    hostName     = "monitoring.mondomaine.fr";
    openFirewall = true;
    targets = {
      monitoring = config.shincraft.system.monitoring.target;
      web        = self.nixosConfigurations.web.config.shincraft.system.monitoring.target;
      proxmox    = { address = "192.168.1.5"; exporters = { node = 9100; fail2ban = 9191; }; };
    };
    logs = {
      allowFrom        = [ "192.168.1.5" ];   # hôte Proxmox (journal)
      syslog.allowFrom = [ "192.168.1.1" ];   # routeur
    };
    grafana.oidc = { enable = true; kanidmUrl = "https://idm.mondomaine.fr"; };
    # API de Proxmox et du routeur, voir « Sources hors NixOS »
    proxmox = { enable = true; address = "192.168.1.5"; caFile = ./pve-root-ca.pem; };
    routers.routeur = { address = "192.168.1.1"; caFile = ./routeur-ca.crt; };
  };
}
```

Ce que fait le module :

- VictoriaMetrics, VictoriaLogs et Grafana **n'écoutent que sur 127.0.0.1**. nginx sert
  Grafana (vhost `hostName`) et la seule adresse d'envoi du journal (port `logs.port`) ;
- conservation de `retention` (1 an par défaut) pour les métriques comme pour les journaux.
  VictoriaLogs supprime aussi les jours les plus anciens si le disque dépasse
  `logs.maxDiskUsagePercent` (90 %) ;
- collecte toutes les `scrapeInterval` (30 s) : un job par exporter (`node`, `fail2ban`…),
  chaque machine étiquetée `instance` et `host` avec son nom dans `targets`. Les métriques des
  trois services eux-mêmes sont collectées aussi ;
- Grafana : sources de données VictoriaMetrics (par défaut) et VictoriaLogs, tableaux de bord
  dans le dossier « Supervision » (voir [Tableaux de bord](#tableaux-de-bord)). Aucune connexion
  sortante : statistiques, recherche de mises à jour, flux d'actualités et snapshots publics sont
  désactivés ;
- une **clé d'administration** générée sur la machine (`/var/lib/shincraft-monitoring/admin.key`)
  protège les API de snapshot, de suppression et de gestion des partitions. Sans elle, un compte
  Grafana pourrait les appeler à travers le proxy des sources de données.

### Cibles depuis `nixosConfigurations`

Une VM avec l'agent expose sa cible dans `shincraft.system.monitoring.target` : adresse et ports
des exporters réellement actifs. Le serveur la reprend depuis la configuration de la VM, ce qui
évite de recopier des ports à la main. Il faut pour cela passer `self` aux modules dans le flake
des hosts :

```nix
nixosConfigurations.monitoring = nixpkgs.lib.nixosSystem {
  specialArgs = { inherit self; };
  modules     = [ ./hosts/monitoring.nix ];
};
```

- **Lister les VM explicitement** plutôt que filtrer tout `nixosConfigurations` : un host qui ne
  s'évalue pas (ou d'une autre architecture) empêcherait sinon l'évaluation du serveur.
- Les cibles sont calculées à l'évaluation. Après l'ajout d'un service supervisé sur une VM
  (nginx, PostgreSQL, fail2ban), **redéployer aussi le serveur**.

## Réception des journaux

nginx ne publie que `/insert/journald/upload` sur le port `logs.port`. Ni lecture ni
administration ne sont possibles par ce port. Les autres règles :

- seules les adresses de `targets` et de `logs.allowFrom` sont acceptées, par nginx et par le
  pare-feu ;
- les en-têtes et paramètres envoyés par la source sont ignorés : elle ne peut choisir ni les
  champs, ni les flux, ni le tenant ;
- chaque entrée reçoit un champ **`remote_ip`**, l'adresse réelle de l'expéditeur imposée par nginx.

Pour une analyse après incident, **se fier à `remote_ip`** : `_HOSTNAME` est déclaré par la
machine elle-même et une machine compromise peut le falsifier. Les entrées gardent aussi leur
curseur de journal (`__CURSOR`), qui permet de renvoyer un trou (voir plus bas).

Le syslog (`logs.syslog.allowFrom` non vide) arrive en UDP directement sur VictoriaLogs.
Il est horodaté à la réception, car le format BSD n'a ni année ni fuseau horaire, et reçoit lui
aussi un champ `remote_ip`. L'UDP n'est ni chiffré ni authentifié : seul le pare-feu filtre les
sources.

Exemples de requêtes LogsQL (Grafana → Explore → VictoriaLogs) :

| Requête                                                   | Résultat                                |
| --------------------------------------------------------- | --------------------------------------- |
| `remote_ip:="192.168.1.30" _SYSTEMD_UNIT:="sshd.service"` | journal SSH de la VM `web`              |
| `_SYSTEMD_UNIT:="fail2ban.service" Ban`                   | bannissements fail2ban, toutes machines |
| `remote_ip:="192.168.1.1" app_name:firewall*`             | journal du pare-feu du routeur          |
| `_time:1d \| stats by (remote_ip) max(_time) as dernier`  | dernière réception par source           |

## Accès à Grafana

### Reverse proxy

Sur le proxy, le sous-domaine n'est ouvert qu'au VPN :

```nix
shincraft.server.nginx.domain."mondomaine.fr".monitoring = {
  host      = "192.168.1.20";
  allowFrom = [ "10.8.0.0/24" ];   # les autres reçoivent une 403
};
```

Sur le serveur, `openFirewall = true` et `shincraft.server.reverseProxies = [ "192.168.1.10" ];`
réservent le port 80 au proxy : le reste du réseau ne peut pas le contourner.

### SSO Kanidm

Sur le host Kanidm (voir [kanidm.md](kanidm.md)) :

```nix
shincraft.server.kanidm.oauth2.grafana = {
  displayName   = "Grafana";
  originUrl     = "https://monitoring.mondomaine.fr/login/generic_oauth";
  originLanding = "https://monitoring.mondomaine.fr";
};
```

Sur le serveur : `grafana.oidc = { enable = true; kanidmUrl = "https://idm.mondomaine.fr"; };`.
Les membres du groupe Kanidm `grafana_users` peuvent se connecter avec le rôle `oidc.role`
(`Admin` par défaut ; `Viewer` ou `Editor` sinon). Avec `oidc.ssoOnly = true`, le formulaire de
mot de passe disparaît et la page de connexion redirige vers Kanidm. Grafana devient alors
inaccessible quand Kanidm l'est.

### Secrets sops

Dans le fichier sops du serveur (générer chaque valeur avec `openssl rand -hex 32`) :

```yaml
grafana:
  admin-password: "…"
  secret-key: "…"
oidc:
  grafana: "…" # même valeur que sur le host Kanidm (voir secrets.md)
backup:
  s3-secret: "…"
  monitoring-password: "…"
pve:
  token: "…" # avec proxmox.enable : valeur affichée à la création du jeton
routeros:
  routeur-password: "…" # un par routeur : routeros/<nom>-password
ntfy:
  monitoring-token: "tk_…" # avec alerting : même valeur que sur le serveur ntfy
alerting:
  free-mobile-key: "…" # avec sms.enable
  smtp-password: "…" # avec email.enable
  heartbeat-url: "https://hc-ping.com/…" # avec heartbeat.enable
```

- `grafana/admin-password` n'est lu qu'à la **création** de la base Grafana : le changer ensuite
  dans sops n'a pas d'effet. Le modifier dans Grafana (profil `admin`) ou avec
  `grafana cli admin reset-admin-password`.
- `grafana/secret-key` chiffre les secrets stockés dans la base : **ne plus la changer**.
- Le secret OIDC est partagé avec le host Kanidm : voir
  [secrets.md](secrets.md#secret-partagé-entre-deux-hosts-oidc).

## Tableaux de bord

Provisionnés dans le dossier « Supervision », en lecture seule (une copie modifiée s'enregistre
sous un autre nom). La **vue d'ensemble** est la page d'accueil de Grafana :

| Panneau                                           | Contenu                                                                         |
| ------------------------------------------------- | ------------------------------------------------------------------------------- |
| Cibles injoignables, Collecte                     | exporters qui ne répondent pas (`up`), et leur historique par machine           |
| Unités systemd en échec                           | services en échec sur toutes les machines (sauvegarde ratée, service planté…)   |
| Sources de journaux muettes, Dernier journal reçu | sources sans journal depuis plus d'une heure (orange à 15 min), sur 7 jours     |
| Disque des bases                                  | occupation du disque de VictoriaLogs, rouge au seuil `logs.maxDiskUsagePercent` |
| Journaux reçus, Taille des bases                  | volume de journaux par source, place des métriques et des journaux              |

Les sources de journaux sont désignées par leur adresse (`remote_ip`), remplacée par le nom de la
machine quand elle fait partie de `targets`, de `routers` ou de `proxmox`. Une adresse donnée par
un nom (`address = "routeur"`) est traduite par `networking.hosts`, avec toutes les adresses qui y
portent ce nom : une source qui envoie depuis une autre adresse (`src-address` du syslog sur un
autre réseau) s'y ajoute sous le même nom.

Tableaux publiés, téléchargés à la construction (version et empreinte figées dans
`modules/server/monitoring/dashboards.nix`) :

| Tableau                       | Source                                  | Installé si              |
| ----------------------------- | --------------------------------------- | ------------------------ |
| Node Exporter Full            | grafana.com 1860                        | une cible a `node`       |
| VictoriaMetrics - single-node | grafana.com 10229 (officiel)            | toujours                 |
| VictoriaLogs - single-node    | grafana.com 22084 (officiel)            | toujours                 |
| NGINX                         | dépôt de nginx-prometheus-exporter      | une cible a `nginx`      |
| PostgreSQL Database           | grafana.com 9628                        | une cible a `postgres`   |
| F2B                           | dépôt de fail2ban-prometheus-exporter   | une cible a `fail2ban`   |
| Proxmox via Prometheus        | grafana.com 10347 (projet pve-exporter) | `proxmox.enable`         |
| Mikrotik MKTXP Exporter       | grafana.com 13679 (projet mktxp)        | `routers` n'est pas vide |

À la construction, leur source de données est fixée sur VictoriaMetrics. Les tableaux
VictoriaMetrics et VictoriaLogs trouvent leur job par son nom : nixpkgs annonce une version courte
(`1.158.0`) là où ils attendent `victoria-metrics-…`. Avec PostgreSQL 17, les panneaux des
checkpoints du tableau PostgreSQL restent vides (compteurs déplacés hors de `pg_stat_bgwriter`).

## Sauvegarde et restauration

### Sauvegarde horaire

Avec `shincraft.system.backup`, le job `monitoring` tourne **toutes les heures**. Il conserve
48 sauvegardes horaires, 30 quotidiennes et 8 hebdomadaires ; chaque sauvegarde contient
toute l'année de données. À chaque passage :

1. snapshot de VictoriaLogs (une partition par jour) et de VictoriaMetrics, copie de la base
   Grafana (`sqlite3 .backup`) ;
2. rassemblement dans `/var/lib/shincraft-monitoring/backup` en **liens physiques**, sans place
   supplémentaire ;
3. envoi par restic, qui ne relit que les nouveaux fichiers (`--ignore-ctime`), puis suppression
   du dossier.

Si une base ne répond pas, la sauvegarde **échoue** au lieu d'en enregistrer une incomplète.

⚠ Bases et dossier de travail doivent être sur **le même système de fichiers** (`/var/lib`) :
sinon les liens physiques sont impossibles et tout est copié à chaque passage. Il en va de même
pour des sous-volumes btrfs séparés : les liens physiques ne les traversent pas. La copie
(reflink) ne prend alors pas de place en plus, mais ce sont de nouveaux fichiers à chaque passage,
que restic relit en entier.

Pour un disque de données, le monter sur `/var/lib` **dès l'initrd** : la clé age de sops
(`/var/lib/sops-nix/`) et les identifiants des utilisateurs (`/var/lib/nixos/`) sont lus pendant
l'activation, avant que systemd monte les autres systèmes de fichiers. Sans cela, les secrets ne
sont pas déchiffrés au démarrage.

```nix
disko.devices.disk.data = {
  type    = "disk";
  device  = "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_drive-scsi1";
  content = {
    type            = "gpt";
    partitions.data = {
      size    = "100%";
      content = {
        type         = "filesystem";
        format       = "ext4";
        mountpoint   = "/var/lib";
        mountOptions = [ "noatime" ];
      };
    };
  };
};
fileSystems."/var/lib".neededForBoot = true;
```

Perte maximale : **une heure** de données sur le serveur. Les entrées de cette heure restent dans
le journal des machines sources et peuvent être renvoyées (voir plus bas).

### Restauration automatique

Au démarrage, `monitoring-restore` s'exécute avant les trois services (`restoreOnEmpty = true`
par défaut) :

| Situation                                         | Résultat                                                                                                               |
| ------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------- |
| bases présentes                                   | rien                                                                                                                   |
| base vide (VM réinstallée) et sauvegarde présente | dernière sauvegarde restaurée dans les bases vides                                                                     |
| pas encore de dépôt (première installation)       | démarrage à vide                                                                                                       |
| dépôt inaccessible (réseau, mot de passe)         | **services non démarrés**, pour ne pas repartir à vide puis écraser la sauvegarde : `journalctl -u monitoring-restore` |

Pour reconstruire le serveur, il suffit de le réinstaller avec la même configuration et les mêmes
secrets sops (`backup/monitoring-password`). Pendant la restauration, les agents gardent leurs
entrées : le serveur leur répond 502 et ils réessaient.

### Renvoyer le trou après une restauration

Les entrées reçues entre la dernière sauvegarde et la perte du serveur manquent, mais elles sont
encore dans le journal de chaque machine. Pour chaque source :

```sh
# Sur le serveur : curseur de la dernière entrée restaurée pour cette source
curl -s 127.0.0.1:9428/select/logsql/query --data-urlencode \
  'query=_time:1d remote_ip:="192.168.1.30" | sort by (_time desc) | limit 1 | fields _time, __CURSOR'

# Sur la source : reprendre l'envoi à partir de ce curseur
systemctl stop systemd-journal-upload
printf 'LAST_CURSOR=%s\n' '<__CURSOR>' > /var/lib/systemd/journal-upload/state
systemctl start systemd-journal-upload
```

Les entrées reçues depuis la restauration sont renvoyées une seconde fois (doublons). Le syslog
UDP ne se renvoie pas.

### Restauration manuelle

Pour repartir de la dernière sauvegarde sur une machine en service :

```sh
systemctl stop restic-backups-monitoring.timer   # pas de sauvegarde d'une base vide entre-temps
systemctl stop grafana victorialogs victoriametrics
mv /var/lib/private/victorialogs    /var/lib/private/victorialogs.old
mv /var/lib/private/victoriametrics /var/lib/private/victoriametrics.old
mv /var/lib/grafana/data/grafana.db /var/lib/grafana/data/grafana.db.old
systemctl restart monitoring-restore
systemctl start victoriametrics victorialogs grafana restic-backups-monitoring.timer
```

Pour une sauvegarde plus ancienne, la choisir dans `restic-monitoring snapshots` et la restaurer
à la main. Elle contient `/var/lib/shincraft-monitoring/backup/` avec `victorialogs/partitions`,
`victoriametrics/{data,metadata}` et `grafana/grafana.db`.

### Bucket dédié et immuabilité

- **Bucket dédié** et **clé S3 limitée à ce bucket** : les autres machines ne peuvent pas toucher
  aux sauvegardes de supervision.
- Choisir une **région multi-zones** (3-AZ chez OVH) : la copie survit à la perte d'un datacenter.
- Un attaquant root sur le serveur peut effacer les bases locales, puis les sauvegardes avec la
  clé S3 de la machine. Contre cela, activer **versioning et Object Lock** à la **création** du
  bucket (impossible après coup chez certains fournisseurs, dont OVH) :
  - mode _Governance_ pour commencer (une erreur reste corrigeable avec un compte autorisé),
    _Compliance_ une fois la configuration éprouvée ;
  - durée de verrouillage d'au moins **13 mois**, plus longue que la conservation d'un an ;
  - les suppressions de restic (`prune`) ne posent que des marqueurs de suppression : les versions
    verrouillées restent, et restent facturées, jusqu'à la fin de leur verrouillage. Une règle de
    cycle de vie peut supprimer les versions non courantes ensuite.
- ⚠ restic n'a pas encore été testé sur un bucket en Object Lock. Avant de s'y fier, vérifier
  une sauvegarde, un `prune` et une restauration.

## Sources hors NixOS

### Hôte Proxmox

Journal (fail2ban compris) :

```sh
apt install systemd-journal-remote          # fournit systemd-journal-upload
mkdir -p /etc/systemd/journal-upload.conf.d
cat > /etc/systemd/journal-upload.conf.d/monitoring.conf <<'EOF'
[Upload]
URL=http://192.168.1.20:9429/insert/journald
EOF
systemctl enable --now systemd-journal-upload

# fail2ban écrit dans le journal plutôt que dans /var/log/fail2ban.log
mkdir -p /etc/fail2ban/fail2ban.d
printf '[Definition]\nlogtarget = SYSTEMD-JOURNAL\n' > /etc/fail2ban/fail2ban.d/journal.local
systemctl restart fail2ban
```

Métriques de l'hôte : node exporter (port 9100) et exporter fail2ban (9191), lisibles par le
seul serveur. Ce filtrage est fait par systemd (`IPAddressDeny` / `IPAddressAllow`) et ne dépend
pas du pare-feu Proxmox ; si celui-ci est actif sur le nœud, y autoriser aussi 9100 et 9191/tcp
depuis le serveur.

```sh
apt install prometheus-node-exporter
mkdir -p /etc/systemd/system/prometheus-node-exporter.service.d
printf '[Service]\nIPAddressDeny=any\nIPAddressAllow=192.168.1.20 localhost\n' \
  > /etc/systemd/system/prometheus-node-exporter.service.d/monitoring.conf
systemctl daemon-reload && systemctl restart prometheus-node-exporter
```

L'exporter fail2ban n'a pas de paquet Debian : prendre le binaire publié par le projet
`fail2ban-prometheus-exporter`, dans la version qu'utilise le module NixOS
(`prometheus-fail2ban-exporter` de nixpkgs : 0.10.3 en NixOS 26.11). Adresse et empreinte des
archives : page _Releases_ du projet sur GitLab (`hctrdev/fail2ban-prometheus-exporter`).

```sh
cd "$(mktemp -d)"
curl -fLO https://gitlab.com/-/project/24199687/uploads/18c602420dfd42bdf718a70823afa657/fail2ban_exporter_0.10.3_linux_amd64.tar.gz
echo "85733a343048090dba169226a8ca0b59b9cfecb9eaa163014a94146f04116e34  fail2ban_exporter_0.10.3_linux_amd64.tar.gz" \
  | sha256sum -c
tar xzf fail2ban_exporter_0.10.3_linux_amd64.tar.gz fail2ban_exporter
install -m 0755 fail2ban_exporter /usr/local/bin/fail2ban_exporter
fail2ban_exporter --dry-run      # attendu : « successfully connected to fail2ban socket! »
```

Le service tourne en root, seul autorisé sur le socket de fail2ban (`srwx------`), mais sans
aucune capacité et avec le système en lecture seule. Le chemin du socket par défaut
(`/var/run/fail2ban/fail2ban.sock`) est celui de Debian.

```sh
cat > /etc/systemd/system/fail2ban-exporter.service <<'EOF'
[Unit]
Description=Exporter Prometheus de fail2ban
Documentation=https://gitlab.com/hctrdev/fail2ban-prometheus-exporter
After=network-online.target fail2ban.service
Wants=network-online.target

[Service]
ExecStart=/usr/local/bin/fail2ban_exporter --web.listen-address=:9191
Restart=on-failure
RestartSec=5s
# Métriques lisibles par le seul serveur de supervision (et en local)
IPAddressDeny=any
IPAddressAllow=192.168.1.20 localhost
# Root sans capacité, système en lecture seule
CapabilityBoundingSet=
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
ProtectKernelTunables=yes
ProtectKernelModules=yes
ProtectKernelLogs=yes
ProtectControlGroups=yes
ProtectClock=yes
ProtectHostname=yes
RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6
RestrictNamespaces=yes
RestrictRealtime=yes
RestrictSUIDSGID=yes
LockPersonality=yes
MemoryDenyWriteExecute=yes
SystemCallArchitectures=native
SystemCallFilter=@system-service
SystemCallFilter=~@privileged
UMask=0077

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload && systemctl enable --now fail2ban-exporter
curl -s localhost:9191/metrics | grep -E '^f2b_(up|jail_count)'   # f2b_up 1
```

Depuis le serveur, `curl -s 192.168.1.5:9191/metrics` répond ; depuis une autre machine, la
connexion n'aboutit pas. Pour mettre à jour : même procédure avec la nouvelle archive, puis
`systemctl restart fail2ban-exporter`.

Côté serveur : `targets.proxmox` et `logs.allowFrom`, comme dans l'exemple ci-dessus.

Métriques des VM, conteneurs et stockages (`proxmox.*`) : `prometheus-pve-exporter` tourne **sur le
serveur**, n'écoute qu'en local et lit l'API avec un jeton en lecture seule. Sur l'hôte :

```sh
pveum user add monitoring@pve --comment "Supervision (lecture seule)"
pveum acl modify / --users monitoring@pve --roles PVEAuditor
pveum user token add monitoring@pve monitoring --privsep 0   # affiche la valeur : secret pve/token
```

Le certificat de l'API doit passer la vérification de Python (voir
[Vérifier un certificat](#vérifier-un-certificat)) :

- **certificat d'origine** : `caFile` = copie de `/etc/pve/pve-root-ca.pem`. Une autorité créée
  avant pve-cluster 9.1.2 n'a pas d'extension `keyUsage` et est refusée ; `pvecm updatecerts`
  ne renouvelle que le certificat du nœud, pas l'autorité ;
- **certificat ACME** (Let's Encrypt, défi DNS) : `caFile = null` (autorités du système) et
  `address` = le nom du certificat, résolu par le serveur.

Le certificat du nœud doit aussi contenir `address`, sinon la vérification échoue avec
`IP address mismatch`. Ses noms : `openssl x509 -in /etc/pve/local/pve-ssl.pem -noout -ext
subjectAltName` (ou `pveproxy-ssl.pem`, servi à sa place s'il existe). Proxmox n'y met qu'une
adresse IP : celle du nœud dans le cluster, sinon celle de son nom dans `/etc/hosts`. Deux
solutions :

- corriger cette adresse, puis `pvecm updatecerts --force && systemctl restart pveproxy` : le
  certificat est refait par la même autorité, `caFile` ne change pas ;
- ou prendre pour `address` le nom du nœud, présent dans le certificat, et le faire résoudre par le
  serveur (`networking.hosts`).

`proxmox.name` donne le label `host` : le même nom que dans `targets` réunit les métriques de
l'hôte et celles de l'API.

### Routeur RouterOS

```
/system logging action add name=monitoring target=remote remote=192.168.1.20 remote-port=5514 \
    remote-log-format=syslog src-address=192.168.1.1
/system logging add topics=info     action=monitoring
/system logging add topics=warning  action=monitoring
/system logging add topics=error    action=monitoring
/system logging add topics=critical action=monitoring
```

`src-address` fixe l'adresse d'envoi : elle doit être celle de `logs.syslog.allowFrom`. Les
règles de pare-feu avec `log=yes` passent par le topic `info`.

Métriques (`routers.<nom>`) : `mktxp` tourne **sur le serveur**, n'écoute qu'en local et lit
l'API de chaque routeur. Il envoie toujours le mot de passe en clair dans la session API : le
module impose donc **API-SSL avec certificat vérifié**. Sur le routeur :

```
# Autorité et certificat de l'API (adresse du routeur dans le certificat)
/certificate add name=monitoring-ca common-name=monitoring-ca key-size=secp384r1 \
    key-usage=key-cert-sign,crl-sign days-valid=3650
/certificate sign monitoring-ca
/certificate add name=api-ssl common-name=192.168.1.1 subject-alt-name=IP:192.168.1.1 \
    key-size=secp384r1 key-usage=digital-signature,tls-server days-valid=825
/certificate sign api-ssl ca=monitoring-ca
/certificate export-certificate monitoring-ca file-name=routeur-ca   # certificat seul, sans clé

# API-SSL pour le seul serveur, API sans chiffrement coupée
/ip service set api-ssl certificate=api-ssl address=192.168.1.20/32 disabled=no
/ip service set api disabled=yes

# Utilisateur en lecture seule, depuis le seul serveur (mot de passe : secret routeros/<nom>-password)
/user group add name=monitoring policy=read,api
/user add name=mktxp group=monitoring address=192.168.1.20/32 password="…"
```

`routeur-ca.crt` (dans les fichiers du routeur) va dans le dépôt des hosts : c'est `caFile`.
Vérifier ensuite la chaîne depuis le serveur (voir ci-dessous) avant de déployer. Le nom de
`routers.<nom>` devient le label `routerboard_name` et le nom de la source syslog dans Grafana.

### Vérifier un certificat

pve-exporter et mktxp vérifient les certificats avec Python, qui depuis 3.13 applique les règles
strictes de la RFC 5280 : une autorité sans extension `keyUsage`, ou dont les `basicConstraints`
ne sont pas critiques, est refusée, même si `curl` l'accepte. La même vérification avec openssl,
depuis le serveur :

```sh
# -verify_hostname <nom> à la place de -verify_ip pour une adresse par nom
openssl s_client -connect 192.168.1.5:8006 -CAfile pve-root-ca.pem \
  -x509_strict -verify_ip 192.168.1.5 -verify_return_error </dev/null 2>&1 | grep Verif
# Attendu : « Verification: OK » ; sinon le motif, par ex. « CA cert does not include key usage extension »
openssl x509 -in pve-root-ca.pem -noout -ext basicConstraints,keyUsage
```

Une erreur de certificat ne se voit que dans le journal de l'exporter
(`journalctl -u prometheus-pve-exporter`, `journalctl -u mktxp`) ; dans Grafana, la collecte
`pve` est en erreur, ou les métriques `mktxp_*` du routeur manquent.

## Alertes

```nix
shincraft.server.monitoring.alerting = {
  enable   = true;
  ntfy.url = "https://ntfy.mondomaine.fr";   # voir « Serveur ntfy » plus bas
  sms      = { enable = true; user = "12345678"; };
  email = {
    enable    = true;
    to        = "moi@mondomaine.fr";
    from      = "supervision@mondomaine.fr";
    smarthost = "smtp.mondomaine.fr:587";
  };
  heartbeat.enable = true;
  # quietHours = { start = "22:00"; end = "08:00"; timeZone = "Europe/Paris"; };   # valeurs par défaut
};
```

Tout tourne sur le serveur de supervision :

```
vmalert ──► Alertmanager ──┬─ critiques ──────► relais ──► ntfy ──(échec)──► SMS Free Mobile
                           ├─ avertissements ─► relais ──► ntfy
                           │                └─────────────► e-mail          (en journée seulement)
                           └─ Watchdog ───────► service externe (battement de cœur)
```

- **vmalert** évalue les [règles](#règles) : une instance sur VictoriaMetrics (toutes les minutes),
  une sur VictoriaLogs (toutes les 5 min). L'état des alertes est gardé dans VictoriaMetrics : un
  redémarrage ne remet pas leur durée à zéro.
- **Alertmanager** regroupe les alertes par nom (30 s d'attente, puis toutes les 5 min pour les
  suivantes), les répète tant qu'elles durent (critiques : 4 h, avertissements : 12 h) et annonce
  leur fin. Il n'écoute que sur 127.0.0.1, sans port de cluster.
- Le **relais** (service local) publie sur ntfy. Pour une alerte critique, si ntfy échoue
  (serveur injoignable, erreur), il envoie un SMS à la place. Si tout échoue, Alertmanager
  réessaie pendant 5 min, puis abandonne et lève `NotificationEnEchec` (avertissement, donc aussi
  envoyé par e-mail).
- Chaque notification renvoie vers Grafana, à la liste des alertes en cours (Alerting → Groupes
  d'alertes, source « Alertmanager »).

| Gravité       | ntfy                  | SMS             | E-mail | Quand                                |
| ------------- | --------------------- | --------------- | ------ | ------------------------------------ |
| critique      | priorité maximale (5) | si ntfy échoue  | non    | à toute heure, répétée toutes les 4 h |
| avertissement | priorité normale (3)  | non             | oui    | hors `quietHours`, répété toutes les 12 h |
| fin d'alerte  | priorité basse (2)    | si ntfy échoue (critique) | oui (avertissement) | comme l'alerte |

**Heures calmes** (`quietHours`, de 22:00 à 08:00 par défaut) : un avertissement levé la nuit
attend le matin. Il part au premier regroupement après la fin (5 min au plus), et seulement s'il
est toujours actif : un avertissement résolu entre-temps n'est jamais envoyé. Avec
`quietHours = null`, les avertissements partent à toute heure.

**Machine injoignable** : `MachineInjoignable` fait taire les autres alertes de la même machine
(même étiquette `host`) : une notification au lieu d'une par exporter.

### Règles

| Alerte                   | Gravité       | Déclenchement                                                                 |
| ------------------------ | ------------- | ----------------------------------------------------------------------------- |
| `MachineInjoignable`     | critique      | exporter node d'une cible injoignable depuis 5 min                            |
| `CollecteEnEchec`        | avertissement | autre collecte (fail2ban, nginx, PostgreSQL, pve, mktxp…) en échec depuis 10 min |
| `RouteurInjoignable`     | avertissement | aucune métrique d'un routeur (`routers.<nom>`) depuis 10 min                  |
| `DisquePlein`            | critique      | système de fichiers rempli à plus de 90 % depuis 5 min                        |
| `DisquePresquePlein`     | avertissement | plus de 80 % depuis 30 min                                                    |
| `SauvegardeEnEchec`      | critique      | unité `restic-backups-*` en échec                                             |
| `SauvegardeAbsente`      | critique      | aucune sauvegarde restic depuis 26 h (minuteur jamais déclenché : ignoré)      |
| `UniteEnEchec`           | avertissement | autre unité systemd en échec depuis 5 min                                     |
| `InviteProxmoxArrete`    | critique      | VM ou conteneur démarré avec l'hôte (`onboot`), arrêté depuis 5 min           |
| `PurgeDesJournauxProche` | critique      | disque de VictoriaLogs à moins de 5 points de `logs.maxDiskUsagePercent`      |
| `SourceMuette`           | critique      | source de journaux (vue sur 7 jours) sans rien envoyer depuis `logSilence` (1 h) |
| `RegleEnErreur`          | avertissement | règle impossible à évaluer                                                    |
| `NotificationEnEchec`    | avertissement | notification abandonnée par Alertmanager                                      |
| `Watchdog`               | —             | toujours active : battement de cœur, voir plus bas                            |

Les systèmes de fichiers en mémoire et les montages FUSE (rclone…) sont ignorés. Seuils et
durées sont dans `modules/server/monitoring/rules.nix`, à ajuster à l'usage. Les alertes sont
déclarées dans Nix : Grafana sert à les consulter et à poser des silences, pas à en créer.

**Silence** (maintenance prévue) : Grafana → Alerting → Silences, source « Alertmanager », ex.
`host = cloud` pour 2 h. Les alertes visées ne sont plus notifiées, sans être perdues.

### Serveur ntfy (`shincraft.server.ntfy`)

Le téléphone doit joindre ntfy depuis Internet, le plus simple est donc de l'installer sur le
reverse proxy :

```nix
shincraft.server.ntfy = {
  enable   = true;
  hostName = "ntfy.mondomaine.fr";
  vhost    = false;   # servi par le sous-domaine du proxy, ci-dessous
  users = {
    moi        = { topics.alertes = "read-only"; };                                    # le téléphone
    monitoring = { password = false; token = true; topics.alertes = "write-only"; };   # le relais
  };
};
shincraft.server.nginx.domain."mondomaine.fr".ntfy = { host = "127.0.0.1"; port = 2586; };
```

- Accès refusé sans compte, inscription fermée. Comptes, droits et jetons sont déclarés dans
  Nix : la configuration complète est écrite au démarrage dans `/run/ntfy-sh`, sans rien de
  secret dans le store.
- Le module désactive le tampon de nginx sur ce sous-domaine (abonnements en flux continu).
- Pas d'`allowFrom` sur ce sous-domaine : le téléphone doit le joindre hors du VPN.
- Sur une autre machine que le proxy : `vhost = true` (défaut) et `openFirewall = true`, le
  sous-domaine du proxy pointant vers cette machine (port 80).

Secrets, sur le proxy (voir [secrets.md](secrets.md#générer-une-valeur)) :

```yaml
ntfy:
  moi-password-hash: "$2a$10$…" # ntfy user hash
  monitoring-token: "tk_…"      # ntfy token generate ; même valeur sur le serveur de supervision
```

Sur le serveur de supervision, le même jeton sous le même nom (`ntfy/monitoring-token`).

**Téléphone** : appli ntfy (F-Droid, Play Store ou App Store), Réglages → Utilisateurs : ajouter
`https://ntfy.mondomaine.fr` avec le compte `moi` ; puis s'abonner au sujet `alertes` de ce
serveur. Sur Android, l'appli garde sa propre connexion ouverte, sans passer par Google ; dans les
réglages des notifications de l'appli, autoriser la priorité maximale à passer outre « Ne pas
déranger ». Sur iOS, les notifications passent obligatoirement par Apple : `iosPush = true`
(ntfy.sh relaie un simple identifiant de message, le contenu reste sur votre serveur).

### SMS Free Mobile

Dans l'espace abonné Free Mobile, activer l'option « Notifications par SMS » : elle donne
l'identifiant (`sms.user`) et la clé (secret `alerting/free-mobile-key`). Les SMS arrivent sur la
ligne elle-même, gratuitement, et seulement quand ntfy échoue pour une alerte critique.

### E-mail

Compte SMTP existant : `smarthost` en `hôte:587` (STARTTLS) ou `hôte:465` (TLS direct), TLS
obligatoire ; mot de passe dans le secret `alerting/smtp-password`. Message en texte : liste
des alertes, puis le lien vers Grafana.

### Battement de cœur

L'alerte `Watchdog` est toujours active : Alertmanager appelle l'adresse du secret
`alerting/heartbeat-url` toutes les `heartbeat.interval` (5 min). Quand les appels cessent
(serveur, vmalert, Alertmanager ou accès Internet en panne, routeur compris), c'est le service
externe qui prévient. Avec [healthchecks.io](https://healthchecks.io) : contrôle « Simple »,
période 5 min, délai de grâce 10 min ; l'adresse de ping (`https://hc-ping.com/<uuid>`) va dans
le secret. Comme ntfy peut tomber en même temps (même réseau), y choisir l'e-mail, et
éventuellement une intégration « Webhook » vers l'API SMS de Free Mobile.

### Tester

```sh
# Sur le serveur : alerte de test, résolue d'elle-même au bout de 5 min
curl -XPOST -H 'Content-Type: application/json' 127.0.0.1:9093/api/v2/alerts -d '[{
  "labels": { "alertname": "Essai", "severity": "critical", "host": "essai" },
  "annotations": { "summary": "essai : alerte de test" } }]'
journalctl -u monitoring-alert-relay   # « ntfy : envoyé (…) », ou « SMS : envoyé en secours (…) »
```

Pour tester le SMS : arrêter ntfy (`systemctl stop ntfy-sh` sur le proxy) avant d'envoyer
l'alerte. Avec `"severity": "warning"`, l'alerte part sur ntfy et par e-mail (en journée).

## Commandes utiles

```sh
curl -s 127.0.0.1:8428/targets                  # état de la collecte, par cible
systemctl start restic-backups-monitoring       # sauvegarde immédiate
restic-monitoring snapshots                     # sauvegardes disponibles
journalctl -u monitoring-restore                # restauration au démarrage
journalctl -u systemd-journal-upload            # sur un agent : envoi du journal
journalctl -u prometheus-pve-exporter           # API Proxmox (erreurs de jeton ou de certificat)
journalctl -u mktxp                             # API des routeurs
curl -s 127.0.0.1:9093/api/v2/alerts            # alertes reçues par Alertmanager
journalctl -u monitoring-alert-relay            # envois ntfy et SMS
journalctl -u alertmanager                      # e-mails, battement de cœur
```

## Limites connues

- Un **routeur en panne** coupe aussi le réseau de la supervision : seul le
  [battement de cœur](#battement-de-cœur) externe le signale. Routeur en marche, `RouteurInjoignable`
  signale une API qui ne répond plus (mot de passe, certificat, service `api-ssl`).
- Alertmanager seul, sans cluster : s'il tombe avec le serveur, seul le battement de cœur prévient.
- Journal en HTTP et syslog en UDP, sans chiffrement : réseau local de confiance uniquement.
- Pare-feu iptables uniquement (`networking.nftables.enable = false`), sur l'agent comme sur le
  serveur.
- Un seul Proxmox (`proxmox` n'est pas une liste) : pour un cluster, son API donne aussi l'état
  des autres nœuds, mais pas leurs métriques détaillées.
