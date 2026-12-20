# Supervision (`shincraft.server.monitoring` + `shincraft.system.monitoring`)

Métriques et journaux de toutes les machines, conservés un an sur une VM dédiée :

- **VictoriaMetrics** stocke les métriques, que le serveur collecte sur les exporters des machines ;
- **VictoriaLogs** stocke les journaux, que les machines envoient (journal systemd, syslog) ;
- **Grafana** sert à les consulter, derrière le reverse proxy, avec le SSO Kanidm.

Deux modules :
- `shincraft.system.monitoring` est l'**agent**, activé sur chaque VM NixOS (le serveur compris) ;
- `shincraft.server.monitoring` est le **serveur**, sur la VM de supervision.

Les valeurs ci-dessous sont des exemples : serveur `192.168.1.20`, reverse proxy `192.168.1.10`,
VM `web` en `192.168.1.30`, hôte Proxmox `192.168.1.5`, routeur `192.168.1.1`, VPN `10.8.0.0/24`.

## Flux réseau

À autoriser sur le pare-feu du réseau si le serveur est dans une zone isolée :

| De                     | Vers                     | Port                  | Rôle                                                        |
|------------------------|--------------------------|-----------------------|-------------------------------------------------------------|
| reverse proxy          | serveur                  | 80/tcp                | Grafana                                                     |
| serveur                | machines collectées      | 9100, 9191, 9113, 9187/tcp | collecte : node, fail2ban, nginx, PostgreSQL           |
| agents, hôte Proxmox   | serveur                  | 9429/tcp              | envoi du journal systemd                                    |
| routeur                | serveur                  | 5514/udp              | syslog                                                      |
| serveur                | Kanidm (adresse publique) | 443/tcp              | connexion SSO : Grafana échange le code contre un jeton     |
| serveur                | S3                       | 443/tcp               | sauvegardes restic                                          |

Si le sous-domaine de Kanidm a un `allowFrom` sur le proxy, y ajouter le serveur de supervision.

## Agent (`shincraft.system.monitoring`)

```nix
shincraft.system.monitoring = {
  enable  = true;
  server  = "192.168.1.20";   # serveur de supervision
  address = "192.168.1.30";   # cette machine, vue du serveur
};
```

| Option     | Rôle                                                                               |
|------------|------------------------------------------------------------------------------------|
| `enable`   | Active l'agent                                                                     |
| `server`   | IP du serveur : la seule autorisée à lire les exporters                            |
| `address`  | IP de cette machine, reprise dans `target`                                         |
| `logs`     | Envoyer le journal systemd au serveur (défaut : `true`)                            |
| `logsPort` | Port de réception du journal sur le serveur (défaut : `9429`)                      |
| `target`   | Lecture seule : adresse et ports des exporters actifs, à reporter côté serveur     |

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

| Requête                                                     | Résultat                                   |
|-------------------------------------------------------------|--------------------------------------------|
| `remote_ip:="192.168.1.30" _SYSTEMD_UNIT:="sshd.service"`    | journal SSH de la VM `web`                 |
| `_SYSTEMD_UNIT:="fail2ban.service" Ban`                     | bannissements fail2ban, toutes machines    |
| `remote_ip:="192.168.1.1" app_name:firewall*`               | journal du pare-feu du routeur             |
| `_time:1d \| stats by (remote_ip) max(_time) as dernier`    | dernière réception par source              |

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
  grafana: "…"            # même valeur que sur le host Kanidm (voir secrets.md)
backup:
  s3-secret: "…"
  monitoring-password: "…"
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

| Panneau                      | Contenu                                                                      |
|------------------------------|------------------------------------------------------------------------------|
| Cibles injoignables, Collecte | exporters qui ne répondent pas (`up`), et leur historique par machine        |
| Unités systemd en échec      | services en échec sur toutes les machines (sauvegarde ratée, service planté…) |
| Sources de journaux muettes, Dernier journal reçu | sources sans journal depuis plus d'une heure (orange à 15 min), sur 7 jours |
| Disque des bases             | occupation du disque de VictoriaLogs, rouge au seuil `logs.maxDiskUsagePercent` |
| Journaux reçus, Taille des bases | volume de journaux par source, place des métriques et des journaux       |

Les sources de journaux sont désignées par leur adresse (`remote_ip`), remplacée par le nom de la
machine quand elle fait partie de `targets`.

Tableaux publiés, téléchargés à la construction (version et empreinte figées dans
`modules/server/monitoring/dashboards.nix`) :

| Tableau                         | Source                                    | Installé si une cible a |
|---------------------------------|-------------------------------------------|-------------------------|
| Node Exporter Full              | grafana.com 1860                          | `node`                  |
| VictoriaMetrics - single-node   | grafana.com 10229 (officiel)              | toujours                |
| VictoriaLogs - single-node      | grafana.com 22084 (officiel)              | toujours                |
| NGINX                           | dépôt de nginx-prometheus-exporter        | `nginx`                 |
| PostgreSQL Database             | grafana.com 9628                          | `postgres`              |
| F2B                             | dépôt de fail2ban-prometheus-exporter     | `fail2ban`              |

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

| Situation                                        | Résultat                                                   |
|--------------------------------------------------|------------------------------------------------------------|
| bases présentes                                  | rien                                                       |
| base vide (VM réinstallée) et sauvegarde présente | dernière sauvegarde restaurée dans les bases vides        |
| pas encore de dépôt (première installation)      | démarrage à vide                                           |
| dépôt inaccessible (réseau, mot de passe)        | **services non démarrés**, pour ne pas repartir à vide puis écraser la sauvegarde : `journalctl -u monitoring-restore` |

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
  - mode *Governance* pour commencer (une erreur reste corrigeable avec un compte autorisé),
    *Compliance* une fois la configuration éprouvée ;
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

Métriques :
- node exporter : `apt install prometheus-node-exporter` (port 9100) ;
- exporter fail2ban : binaire publié par le projet `fail2ban-prometheus-exporter`, le même que le
  module NixOS (port 9191) ;
- n'ouvrir 9100 et 9191 qu'au serveur (pare-feu Proxmox du nœud).

Côté serveur : `targets.proxmox` et `logs.allowFrom`, comme dans l'exemple ci-dessus. Les
métriques des VM et conteneurs via l'API Proxmox (pve-exporter) viendront plus tard.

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
règles de pare-feu avec `log=yes` passent par le topic `info`. Les métriques du routeur (mktxp,
API en lecture seule) viendront plus tard.

## Commandes utiles

```sh
curl -s 127.0.0.1:8428/targets                  # état de la collecte, par cible
systemctl start restic-backups-monitoring       # sauvegarde immédiate
restic-monitoring snapshots                     # sauvegardes disponibles
journalctl -u monitoring-restore                # restauration au démarrage
journalctl -u systemd-journal-upload            # sur un agent : envoi du journal
```

## Limites connues

- **Pas encore d'alertes** : une machine qui n'envoie plus rien ne se remarque qu'en ouvrant la
  [vue d'ensemble](#tableaux-de-bord) de Grafana. De même, un disque qui atteint
  `logs.maxDiskUsagePercent` fait supprimer les jours les plus anciens sans prévenir : les journaux
  sont alors conservés moins longtemps que `retention`.
- Journal en HTTP et syslog en UDP, sans chiffrement : réseau local de confiance uniquement.
- Pare-feu iptables uniquement (`networking.nftables.enable = false`), sur l'agent comme sur le
  serveur.
