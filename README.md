# Modules NixOS shincraft

Flake de modules NixOS réutilisables pour mes postes de travail et mes serveurs, exposés sous
l'espace d'options `shincraft.*`. Il ne contient aucune machine : les hosts vivent dans un dépôt
séparé qui importe `nixosModules.general` (postes et serveurs) et, pour les serveurs,
`nixosModules.server` en plus. Pour une machine sans NixOS (Ubuntu…), `homeModules.general` reprend
les options utilisateur avec home-manager seul : voir [docs/home-manager.md](docs/home-manager.md). Versions : NixOS 26.11, home-manager 26.11, nixvim 26.11.

## Les options de config

### Modules généraux (`config.shincraft`)

```
config.shincraft
├──system
│  ├──kanata
│  │  ├──enable  = Activate kanata keyboard remapping (space + jkl; = arrows)
│  │  └──devices = Claviers pris en charge (défaut : tous)
│  ├──vaapi         = Hardware Accelerators (Intel VA-API)
│  ├──ssh
│  │  ├──enable    = Serveur SSH durci : clés uniquement, échange de clés post-quantique (voir docs/ssh.md)
│  │  ├──keyTypes  = Types de clés utilisateur acceptés (défaut : ML-DSA-44 + Ed25519 hybride, Ed25519, FIDO2)
│  │  └──allowFrom = Réseaux autorisés à joindre SSH (défaut : tous)
│  ├──sops
│  │  ├──enable          = Secrets chiffrés avec sops-nix (clé SSH host ou ageKeyFile)
│  │  ├──defaultSopsFile = Fichier sops du host (voir docs/secrets.md)
│  │  ├──ageKeyFile      = Clé age du host (age-keygen -pq, post-quantique) à la place de la clé SSH host
│  │  └──postQuantum     = Refuse les fichiers sops ayant un destinataire non post-quantique
│  ├──backup
│  │  ├──enable    = Sauvegardes restic vers S3, un dépôt + une clé par service
│  │  ├──bucket    = Bucket commun (dépôts <bucket>/<host>/<job>)
│  │  ├──hostname  = Point d'accès S3
│  │  ├──region    = Région S3
│  │  ├──key       = Access key ID (secret sops backup/s3-secret)
│  │  ├──startAt   = Heure des sauvegardes (défaut : 03:00)
│  │  ├──pruneOpts = Rétention (défaut : 7 jours, 4 semaines, 6 mois)
│  │  └──jobs."<job>" = Remplis par les modules (nextcloud, kanidm, romm, collectionnard, monitoring) : paths, postgresDatabases, prepareCommand, pruneOpts, startAt, enable
│  ├──monitoring
│  │  ├──enable   = Agent de supervision : exporters node (+ unités systemd), fail2ban, nginx, PostgreSQL selon les services, lus par le seul serveur ; envoi du journal (voir docs/monitoring.md)
│  │  ├──server   = IP du serveur de monitoring (seule autorisée sur les exporters)
│  │  ├──address  = IP de cette machine vue du serveur
│  │  ├──logs     = Envoyer le journal systemd au serveur (défaut : true)
│  │  ├──logsPort = Port de réception du journal sur le serveur (défaut : 9429)
│  │  └──target   = Lecture seule : cible à reporter dans server.monitoring.targets
│  └──proxmoxGuest
│     ├──enable      = Profil de VM invitée Proxmox (agent QEMU, virtio, SSH durci, bootloader)
│     ├──firmware    = "bios" (grub) ou "uefi" (systemd-boot), obligatoire
│     ├──device      = Disque système (défaut : scsi0)
│     ├──disko       = Partitionne le disque système avec disko (nixos-anywhere)
│     └──rootSshKeys = Clés SSH publiques autorisées pour root
├──tools
│  ├──hack.enable    = Activate hacking tools set (wireshark, nmap, dig, sslscan, testssl, glances)
│  ├──ia.llama       = Activate IA llama tools set (ollama + nextjs-ui)
│  ├──java7
│  │  ├──enable       = Enable OpenJDK 7 for legacy applications
│  │  └──setAsDefault = Set Java 7 as default system Java (not recommended)
│  └──virtualisation
│     ├──docker      = Activate Docker virtualisation (daemon système + mode rootless ; dive pour les utilisateurs)
│     ├──libvirt     = Activate Libvirt virtualisation (qemu_kvm, swtpm ; virt-manager et quickemu si gui.enable)
│     └──virtualbox  = Activate VirtualBox virtualisation (+ vagrant)
├──users
│  └──[MyUser]
│     ├──user-config
│     │  ├──uid         = Set UID (default: 1000 ; à renseigner dès le deuxième utilisateur)
│     │  ├──extraGroups = Set other groups for the user
│     │  ├──hashedPasswordFile     = Fichier du mot de passe haché (mkpasswd -m yescrypt)
│     │  ├──sopsPassword           = Mot de passe haché depuis le secret sops users/<nom>-password
│     │  └──openssh.authorizedKeys = Clés SSH publiques autorisées
│     └──home-config
│        ├──packages      = List of package to install only for this user
│        ├──git
│        │  ├──enable     = Activate user config for git
│        │  └──user
│        │     ├──name    = Git user name
│        │     └──email   = Git email
│        ├──ssh
│        │  ├──enable       = Activate user config for ssh
│        │  └──listAlias    = Add alias for SSH client (see below)
│        ├──vscode.enable   = Install VS Code (pkgs.vscode de nixpkgs unstable) et ses extensions
│        ├──chromium.enable = Enable Chromium Browser
│        ├──kube.enable     = Install tools for managing kube cluster (kubectl, kubectx, helm, helmfile, stern, terraform, azure-cli… ; freelens et jet-pilot si gui.enable)
│        ├──nodejs.enable   = Install yarn and Node tools
│        ├──java.enable     = Install Java tools (programs.java + sbt)
│        └──database.enable = Install database tools (DBeaver, si gui.enable)
├──shell
│  ├──vim.enable    = Activate Vim advanced config (EDITOR=vim)
│  ├──nixvim
│  │  ├──enable = Activate NeoVim advanced config (nixvim ; EDITOR=nvim, alias vim=nvim)
│  │  └──light  = Variante légère pour les serveurs : sans Claude Code ni les LSP de développement (Rust, Java, Go, TypeScript…)
│  ├──tmux.enable   = Activate tmux advanced config (catppuccin, menu, météo ; contexte Kubernetes si un utilisateur a kube.enable)
│  ├──weatherCity   = Ville de la météo tmux et variable CITY de zsh (défaut : détection automatique)
│  └──zsh
│     ├──enable  = Activate ZSH as default shell
│     └──powerlevel10k
│        ├──enable             = Setup powerlevel10k for ZSH
│        └──setupInstantPrompt = Setup instant prompt, might crash zsh
└──gui
   ├──enable = Enable GUI environment (polices, Bluetooth, impression, Firefox, outils de base)
   ├──keyboard
   │  ├──layout  = Disposition XKB (défaut : fr)
   │  └──variant = Variante XKB (défaut : bepo)
   ├──plasma
   │  ├──enable     = Enable Plasma 6 wayland gui
   │  └──kdeconnect = Enable KDE connect
   ├──audio
   │  └──pipewire
   │     └──enable = Serveur audio PipeWire (défaut : true ; false = aucun serveur audio)
   └──pkgs
      ├──game.enable    = Enable gui game packages (Steam, Discord, Wesnoth, appimage-run)
      ├──art.enable     = Enable gui art packages (Krita, GIMP, Darktable, Inkscape, pilote XP-Pen)
      ├──"3d".enable    = Enable gui 3D packages (FreeCAD)
      ├──audio.enable   = Enable gui audio packages (Audacity, Picard)
      ├──video.enable   = Enable gui video packages (OBS, Shotcut, Kodi, MakeMKV, MKVToolNix, Aegisub, FFmpeg, DaVinci Resolve)
      └──android.enable = Enable android packages (adb-sync, Waydroid)
```

### Modules serveur (`config.shincraft.server`)

`nixosModules.server` s'importe toujours avec `nixosModules.general` : les modules serveur
s'appuient sur `shincraft.system.sops` (secrets) et `shincraft.system.backup` (sauvegardes).
Tout nginx d'une machine serveur journalise chemin et Referer sans leur query string (jetons).

```
config.shincraft.server
├──nginx
│  ├──enable = Install nginx with SSL/TLS configuration (certificats Let's Encrypt ECDSA P-384)
│  ├──mail   = Email for ACME/Let's Encrypt certificates
│  ├──domain."<domaine>"."<sous-domaine>"
│  │  ├──host        = Backend host (default: www)
│  │  ├──port        = Backend port (default: 80)
│  │  ├──protocol    = Backend protocol: http (default) or https
│  │  ├──maxBodySize = client_max_body_size (ex. "16G")
│  │  ├──readTimeout = proxy_read_timeout (ex. "300s", défaut : 60s)
│  │  └──allowFrom   = Allowed networks, others get 403 (ex. VPN)
│  ├──rejectUnknownHosts = Host inconnu : connexion fermée (444) et TLS refusé (défaut : true)
│  ├──hstsMaxAge         = HSTS des sous-domaines sauf si le backend envoie le sien (défaut : 1 an, null : aucun)
│  ├──jsonLog = Journal d'accès JSON en plus (/var/log/nginx/access.json.log, défaut : true)
│  └──fail2ban
│     ├──enable      = Bannir les clients qui scannent nginx (4xx en rafale, chemins sensibles .env/.git/wp-…) + prison sshd
│     ├──ignoreIP    = Réseaux jamais bannis (ex. LAN, VPN)
│     ├──maxRetry    = Réponses 4xx tolérées par client en 10 min (défaut : 20)
│     ├──ignorePaths = Chemins ignorés par nginx-scan et nginx-sensitive (défaut : WebDAV Nextcloud)
│     └──bantime     = Premier bannissement (défaut : "1h", double à chaque récidive)
├──reverseProxies = Reverse proxies d'une autre machine, seuls à joindre le port 80 ouvert par openFirewall (iptables)
├──jellyfin
│  ├──enable       = Install Jellyfin media server (+ Seerr), active system.vaapi par défaut
│  └──openFirewall = Ouvrir les ports de Jellyfin et Seerr (défaut : false, passer par nginx)
├──transmission
│  ├──enable       = Install transmission 4 (RPC sur 0.0.0.0) + interface web Flood
│  ├──openFirewall = Ouvrir les ports RPC, pairs et Flood (défaut : false)
│  └──whitelist    = IP autorisées sur le RPC de transmission (rpc-whitelist)
├──nextcloud
│  ├──enable         = Install Nextcloud (PostgreSQL + Redis)
│  ├──hostName       = Domain name used to reach Nextcloud
│  ├──package        = Nextcloud package (default: nextcloud35)
│  ├──https          = Enable HTTPS (default: true)
│  ├──dataDir        = Data directory (default: /var/lib/nextcloud)
│  ├──maxUploadSize  = Max upload size (default: 16G)
│  ├──openFirewall   = Open port 80 for the reverse proxy
│  ├──trustedProxies = Reverse proxy addresses (trusted_proxies)
│  ├──apps           = Apps packaged in nixpkgs, by name (App Store disabled)
│  ├──extraApps      = Other apps (fetchNextcloudApp)
│  ├──s3
│  │  ├──enable       = S3 primary storage (choose at install time)
│  │  ├──bucket       = Bucket name
│  │  ├──hostname     = S3 endpoint (ex. s3.gra.io.cloud.ovh.net)
│  │  ├──region       = Region (ex. gra)
│  │  ├──key          = Access key ID
│  │  ├──secretFile   = Secret key file (default: sops nextcloud/s3-secret)
│  │  └──usePathStyle = Path-style bucket addressing (default: false)
│  ├──oidc
│  │  ├──enable           = SSO login with user_oidc (ex. Kanidm)
│  │  ├──name             = Provider name on the login button (default: Kanidm)
│  │  ├──clientId         = OIDC client ID (default: nextcloud)
│  │  ├──discoveryUri     = OpenID discovery URL
│  │  ├──clientSecretFile = Client secret file (default: sops oidc/<clientId>)
│  │  ├──mappingUid       = Claim used as user ID (default: preferred_username)
│  │  └──ssoOnly          = SSO login only, password form hidden (default: false)
│  ├──onlyoffice
│  │  ├──enable            = Edit documents with ONLYOFFICE (sops onlyoffice/jwt-secret)
│  │  └──documentServerUrl = Public URL of the Document Server
│  ├──eurooffice           (instead of onlyoffice)
│  │  ├──enable            = Edit documents with Euro-Office (sops eurooffice/jwt-secret)
│  │  └──documentServerUrl = Public URL of the Document Server
│  └──extraSettings  = Extra Nextcloud settings
├──kanidm
│  ├──enable               = Install Kanidm identity provider (OIDC, TOTP, passkeys)
│  ├──domain               = Public domain (also the account identity, do not change)
│  ├──package              = Kanidm package (default: kanidmWithSecretProvisioning_1_12)
│  ├──port                 = HTTPS port (default: 8443)
│  ├──openFirewall         = Open the port for the reverse proxy
│  ├──tls.chainFile/keyFile = TLS certificate (default: generated self-signed)
│  ├──adminPasswordFile    = admin password (default: sops kanidm/admin-password)
│  ├──idmAdminPasswordFile = idm_admin password (default: sops kanidm/idm-admin-password)
│  └──oauth2."<client>"
│     ├──displayName   = Name in the Kanidm portal
│     ├──originUrl     = Exact OAuth2 redirect URL(s)
│     ├──originLanding = Service home page
│     ├──group         = Access group (default: <client>_users)
│     ├──scopes        = Granted scopes (default: openid email profile)
│     └──secretFile    = Client secret file (default: sops oidc/<client>)
├──onlyoffice
│  ├──enable                = Install ONLYOFFICE Document Server (PostgreSQL + RabbitMQ)
│  ├──hostName              = Public domain of the Document Server
│  ├──openFirewall          = Open port 80 for the reverse proxy
│  ├──jwtSecretFile         = JWT secret shared with Nextcloud (default: sops onlyoffice/jwt-secret)
│  └──allowLocalConnections = Allow downloads from private IPs (internal DNS, VPN)
├──eurooffice
│  ├──enable                = Install Euro-Office Document Server (Podman container)
│  ├──hostName              = Public domain of the Document Server
│  ├──image                 = Container image, fixed version (default: Nextcloud Office build)
│  ├──port                  = Local port, 127.0.0.1 only (default: 8086)
│  ├──openFirewall          = Open port 80 for the reverse proxy
│  ├──environmentFile       = File with JWT_SECRET=… (default: sops eurooffice/jwt-secret)
│  └──allowLocalConnections = Allow downloads from private IPs (internal DNS, VPN)
├──romm
│  ├──enable        = Install RomM (ROM Manager) with MariaDB (Podman containers)
│  ├──port          = Listening port (default: 8095)
│  ├──openFirewall  = Declare the port in networking.firewall, for traceability only: podman bypasses the firewall (default: true)
│  ├──rommDataPath  = Path of the ROM library (resources/, library/, assets/)
│  ├──db
│  │  ├──name = MariaDB database name (default: romm)
│  │  └──user = MariaDB user (default: romm-user)
│  ├──screenscraper
│  │  ├──enable = Enable ScreenScraper (sops romm/screenscraper-password)
│  │  └──user   = ScreenScraper user
│  ├──retroachievements.enable = Enable RetroAchievements (sops romm/retroachievements-api-key)
│  ├──steamgriddb.enable       = Enable SteamGridDB (sops romm/steamgriddb-api-key)
│  ├──hasheous.enable          = Enable Hasheous metadata provider (default: true)
│  └──configFile               = RomM config.yml (default: ./modules/server/romm/config.yml)
├──collectionnard
│  ├──enable         = Install Collectionnard, built from a release (hardened systemd service + PostgreSQL)
│  ├──hostName       = Domain of the local nginx vhost (HTTP, TLS on the reverse proxy)
│  ├──package        = Server package (default: ./modules/server/collectionnard/package.nix)
│  ├──webPackage     = Front-end package (same file)
│  ├──port           = Local API port, never opened (default: 8085)
│  ├──openFirewall   = Open port 80 for the reverse proxy
│  ├──trustedProxies = Reverse proxies trusted for X-Real-IP
│  ├──jwtSecretFile  = JWT signing key file (default: sops collectionnard/jwt-secret)
│  └──settings       = Extra server environment (MEMBER_INVITES, EXTERNAL_USER_AGENT…)
├──ntfy
│  ├──enable       = Serveur de notifications push, accès refusé sans compte (voir docs/monitoring.md)
│  ├──hostName     = Domaine public de ntfy (HTTPS sur le reverse proxy), celui des applis
│  ├──port         = Port local (défaut : 2586)
│  ├──vhost        = vhost nginx local pour un proxy distant ; false si ntfy est sur la machine du proxy (défaut : true)
│  ├──openFirewall = Ouvrir le port 80 au reverse proxy
│  ├──iosPush      = Notifications iOS (relève relayée par ntfy.sh, sans le contenu)
│  └──users."<nom>" = Comptes ntfy
│     ├──topics           = Droits par sujet : read-only, write-only, read-write
│     ├──password         = Connexion par mot de passe (défaut : true ; false = jeton seul)
│     ├──passwordHashFile = Empreinte bcrypt (défaut : sops ntfy/<nom>-password-hash)
│     ├──token            = Jeton d'accès, pour un service
│     └──tokenFile        = Jeton (défaut : sops ntfy/<nom>-token)
├──cloudcli
│  ├──enable          = CloudCLI (sessions Claude Code à distance), une instance isolée par projet : prototype
│  ├──package         = Paquet de CloudCLI (défaut : ./modules/server/cloudcli/package.nix)
│  ├──claudeCodePackage = Claude Code lancé par CloudCLI (défaut : unstable.claude-code)
│  ├──port            = Port dans l'espace réseau de chaque projet (défaut : 3001)
│  ├──openFirewall    = Ouvrir le port 80 au reverse proxy
│  ├──networkPrefix   = Réseaux internes, le projet <id> est en <préfixe>.<id>.2 (défaut : 10.100)
│  ├──dns             = Serveurs DNS IPv4 des projets
│  ├──blockedNetworks = Réseaux injoignables depuis les projets (défaut : réseaux privés)
│  ├──allowedEndpoints = Exceptions à blockedNetworks : liste de { address, port } (TCP), ex. un serveur ntfy
│  ├──plugins         = Plugins de tous les projets, construits par Nix : terminal, project-stats, claude-usage, scheduled-prompts (non libre) ou un paquet
│  ├──voice           = Dictée vocale, à activer aussi dans les paramètres de CloudCLI (URL laissée vide)
│  │  ├──enable      = Transcription sur la machine par whisper.cpp, un serveur pour tous les projets
│  │  ├──package     = Paquet de whisper.cpp
│  │  ├──model       = Modèle ggml (défaut : large-v3-turbo-q5_0)
│  │  ├──language    = Langue dictée ou "auto" (défaut : "fr")
│  │  ├──threads     = Fils d'exécution (défaut : 4)
│  │  ├──port        = Port sur le localhost de chaque projet (défaut : 8178)
│  │  ├──idleTimeout = Modèle déchargé après ce délai sans dictée (défaut : "10min")
│  │  ├──memoryMax   = Mémoire maximale, en plus de celle des projets (défaut : "2G")
│  │  └──timeout     = Durée maximale d'une transcription en secondes (défaut : 300 ; readTimeout sur le reverse proxy)
│  └──projects."<nom>" = Utilisateur Unix, localhost, Docker rootless et dossier propres au projet
│     ├──id        = Numéro unique et définitif (UID 2000 + id)
│     ├──hostName  = Domaine du projet (vhost nginx local, TLS sur le reverse proxy ; à réserver au VPN)
│     ├──previews  = Domaines menant à un port du projet : { "<domaine>" = port; }, adresses connues des sessions (à réserver au VPN)
│     ├──appName   = Nom de l'application dans le manifeste du vhost, raccourci sur téléphone (défaut : nom du projet)
│     ├──packages  = Outils disponibles dans les sessions
│     ├──plugins   = Plugins du projet (défaut : la liste commune)
│     ├──memoryMax = Mémoire maximale, Docker compris (défaut : 8G)
│     └──cpuQuota  = Processeur maximal, Docker compris (défaut : 400%)
└──monitoring
   ├──enable         = VictoriaMetrics + VictoriaLogs + Grafana, bases en local seulement (voir docs/monitoring.md)
   ├──hostName       = Domaine de Grafana (vhost nginx local, TLS sur le reverse proxy)
   ├──openFirewall   = Ouvrir le port 80 au reverse proxy
   ├──retention      = Conservation des métriques et des journaux (défaut : "1y")
   ├──scrapeInterval = Intervalle de collecte (défaut : "30s")
   ├──targets."<nom>" = Machines collectées : address, exporters (ports par nom) ; target de l'agent
   ├──logs
   │  ├──port                = Réception du journal via nginx : envoi seul, IP de l'expéditeur imposée (défaut : 9429)
   │  ├──allowFrom           = Autres sources du journal (ex. hôte Proxmox), en plus des targets
   │  ├──maxDiskUsagePercent = Suppression des jours les plus anciens au-delà de ce taux (défaut : 90)
   │  └──syslog
   │     ├──port      = Port UDP syslog (défaut : 5514)
   │     └──allowFrom = Sources syslog (ex. RouterOS) ; vide : pas de réception
   ├──grafana
   │  ├──adminPasswordFile = Compte admin local (défaut : sops grafana/admin-password)
   │  ├──secretKeyFile     = Clé de chiffrement de la base (défaut : sops grafana/secret-key)
   │  └──oidc
   │     ├──enable           = SSO Kanidm (OAuth2 + PKCE)
   │     ├──kanidmUrl        = Adresse de Kanidm
   │     ├──clientId         = Client OAuth2 (défaut : grafana)
   │     ├──clientSecretFile = Secret du client (défaut : sops oidc/<clientId>)
   │     ├──role             = Rôle des utilisateurs Kanidm : Viewer, Editor ou Admin (défaut)
   │     └──ssoOnly          = Formulaire de mot de passe masqué, redirection vers Kanidm
   ├──proxmox
   │  ├──enable    = Métriques de l'API Proxmox VE (pve-exporter local, jeton en lecture seule)
   │  ├──name      = Nom de l'hôte dans les métriques, le même que dans targets (défaut : proxmox)
   │  ├──address   = Adresse de l'API, telle que dans son certificat
   │  ├──port      = Port de l'API (défaut : 8006)
   │  ├──user      = Utilisateur du jeton, rôle PVEAuditor (défaut : monitoring@pve)
   │  ├──tokenName = Nom du jeton (défaut : monitoring)
   │  ├──tokenFile = Valeur du jeton (défaut : sops pve/token)
   │  └──caFile    = Autorité du certificat de l'API (défaut : autorités du système)
   ├──routers."<nom>" = Routeurs RouterOS lus par mktxp en API-SSL vérifiée
   │  ├──address       = Adresse de l'API, telle que dans son certificat
   │  ├──port          = Port api-ssl (défaut : 8729)
   │  ├──user          = Utilisateur RouterOS, droits read + api (défaut : mktxp)
   │  ├──passwordFile  = Mot de passe (défaut : sops routeros/<nom>-password)
   │  ├──caFile        = Autorité du certificat api-ssl (défaut : autorités du système)
   │  └──checkHostname = Vérifier que le certificat porte address (défaut : true)
   ├──alerting
   │  ├──enable     = vmalert + Alertmanager : critiques sur ntfy (SMS en secours), avertissements ntfy + e-mail en journée
   │  ├──ntfy
   │  │  ├──url       = Serveur ntfy, adresse publique
   │  │  ├──topic     = Sujet (défaut : alertes)
   │  │  └──tokenFile = Jeton de publication (défaut : sops ntfy/monitoring-token)
   │  ├──sms
   │  │  ├──enable  = SMS Free Mobile quand ntfy échoue (critiques seulement)
   │  │  ├──user    = Identifiant Free Mobile
   │  │  └──keyFile = Clé de l'API (défaut : sops alerting/free-mobile-key)
   │  ├──email
   │  │  ├──enable       = E-mail des avertissements
   │  │  ├──to, from     = Destinataire, expéditeur
   │  │  ├──smarthost    = Serveur SMTP:port, TLS obligatoire
   │  │  ├──username     = Compte SMTP (défaut : from)
   │  │  └──passwordFile = Mot de passe (défaut : sops alerting/smtp-password)
   │  ├──heartbeat
   │  │  ├──enable   = Battement de cœur vers un service externe (healthchecks.io…)
   │  │  ├──urlFile  = Adresse à appeler (défaut : sops alerting/heartbeat-url)
   │  │  └──interval = Période (défaut : "5m")
   │  ├──quietHours = Heures calmes des avertissements : start, end, timeZone (défaut : 22:00-08:00 Europe/Paris ; null : aucune)
   │  └──logSilence = Source de journaux muette au-delà de ce silence, en secondes (défaut : 3600)
   └──restoreOnEmpty = Avec system.backup : restaurer les bases vides au démarrage (défaut : true)
```

Collectionnard : version et hashes dans `package.nix` ; administration avec la commande
`colec-server` (lancée sous l'utilisateur du service), ex. `colec-server create-user <nom> <email> --admin`
puis `colec-server install-domain --all`. La version 1.0 part d'une base vide : celle d'une version 0.x est refusée
au démarrage (`journalctl -u collectionnard-migrate`).

> Les secrets (RomM, Kanidm, S3 et OIDC de Nextcloud) passent par sops-nix
> (`shincraft.system.sops`) : noms attendus et mise en place dans [docs/secrets.md](docs/secrets.md).

### Plymouth (`config.boot.plymouth`)

Options ajoutées par `nixosModules.general` pour le thème de démarrage :

```
config.boot.plymouth
├──name        = Name displayed on the splash (default: NixOS)
├──colorNormal = Color(r, g, b) (default: Color(0.2400, 0.3500, 0.5900))
└──colorTinted = Color(r, g, b) (default: Color(0.3600, 0.5200, 0.6700))
```

Le module ajoute à l'overlay le paquet `pkgs.splash-boot` (thème `vortex` avec le logo et les
couleurs ci-dessus) mais ne l'active pas : c'est le host qui le branche.

```nix
boot.plymouth = {
  enable        = true;
  theme         = "vortex";
  themePackages = lib.mkForce [ pkgs.splash-boot ];
};
```

### Alias SSH (`home-config.ssh.listAlias`)

Les alias sont écrits dans `programs.ssh.settings` de home-manager. Les deux formats sont
acceptés : directives OpenSSH (recommandé) ou ancien format `matchBlocks`, converti
automatiquement.

```nix
ssh = {
  enable = true;
  listAlias = {
    "mon-serveur" = {
      HostName     = "192.168.1.10";
      User         = "root";
      LocalForward = [ { bind.port = 3306; host.address = "localhost"; host.port = 3306; } ];
    };
    # Ancien format, toujours accepté
    "autre" = { hostname = "192.168.1.11"; user = "root"; port = 22; };
  };
};
```

## Tests

```sh
nix flake check
```

Trois configurations synthétiques dans [tests/](tests/) (poste de travail, serveur, machine de
services derrière un reverse proxy) activent les
options et vérifient le résultat de l'évaluation : firewall fermé par défaut, secrets sops déclarés,
jobs de sauvegarde, reverse proxy… Rien n'est construit. Toute option ajoutée ou modifiée doit y
être couverte.

## Packages personnalisés

Ce flake inclut également des packages personnalisés :

- **`nixvim`** : Configuration Neovim avancée avec LSP, Telescope, et plugins
- **`openjdk7`** : OpenJDK 7 pour applications legacy (avec `maven-3-8-4` et `java7-helper`)
- **`jellyfin-web`** : Version modifiée avec skip-intro-button intégré
- **`freelens`** : Client graphique Kubernetes

## Exemples d'utilisation

### Configuration basique pour poste de travail

```nix
{
  imports = [ inputs.nixos-modules.nixosModules.general ];

  shincraft = {
    gui.enable = true;
    gui.plasma.enable = true;
    gui.audio.pipewire.enable = true;

    shell.zsh.enable = true;
    shell.zsh.powerlevel10k.enable = true;

    users.myuser = {
      user-config = {
        uid = 1000;
        extraGroups = [ "wheel" "networkmanager" ];
      };
      home-config = {
        git = {
          enable = true;
          user = {
            name  = "Mon Nom";
            email = "mon@email.com";
          };
        };
        vscode.enable = true;
        nodejs.enable = true;
      };
    };
  };
}
```

### VM Proxmox

Création de la VM, installation avec nixos-anywhere et mises à jour à distance :
voir [docs/proxmox.md](docs/proxmox.md).

### SSH

Serveur SSH durci (activé par `proxmoxGuest`) et exigences pour les clés des utilisateurs :
voir [docs/ssh.md](docs/ssh.md).

### Nextcloud

Compte admin en CLI, apps gérées par Nix, reverse proxy et stockage S3 :
voir [docs/nextcloud.md](docs/nextcloud.md).

### Sauvegardes

restic vers S3, un dépôt et une clé de chiffrement par service :
voir [docs/backup.md](docs/backup.md).

### Supervision

Voir [docs/monitoring.md](docs/monitoring.md) : serveur VictoriaMetrics + VictoriaLogs + Grafana,
agent sur chaque VM, sources hors NixOS (Proxmox, RouterOS), sauvegarde horaire et restauration,
alertes (ntfy auto-hébergé, SMS Free Mobile en secours, e-mail, battement de cœur externe).

### Kanidm (SSO)

Fournisseur d'identité OIDC avec TOTP et passkeys, comptes et branchement de Nextcloud :
voir [docs/kanidm.md](docs/kanidm.md). Secrets : [docs/secrets.md](docs/secrets.md).

### Configuration serveur media

```nix
{
  imports = [
    inputs.nixos-modules.nixosModules.general
    inputs.nixos-modules.nixosModules.server
  ];

  shincraft = {
    system.vaapi = true; # Hardware acceleration

    server = {
      jellyfin.enable = true;
      nginx = {
        enable = true;
        mail = "admin@mondomaine.fr";
        domain."mondomaine.fr"."jellyfin" = {
          host = "127.0.0.1";
          port = 8096;
        };
      };
    };
  };
}
```

### Configuration développeur avec virtualisation

```nix
{
  imports = [ inputs.nixos-modules.nixosModules.general ];

  shincraft = {
    tools.virtualisation.docker = true;
    tools.virtualisation.libvirt = true;

    shell.nixvim.enable = true; # NeoVim configuré

    users.dev = {
      user-config.extraGroups = [ "wheel" "docker" "libvirtd" ];
      home-config = {
        kube.enable = true;
        database.enable = true;
        nodejs.enable = true;
        java.enable = true;
      };
    };
  };
}
```

## Extensions et plugins inclus

### Shell (ZSH)

- **powerlevel10k** : Thème moderne avec prompt rapide (instant prompt en option)
- **forgit** : Interface fzf pour git
- **auto-notify** : Notification à la fin des commandes de plus de 10 s (notify-send en local ; à travers
  SSH et tmux, séquences OSC 777 ou 99 affichées par le terminal du poste client). Variables : en-tête de
  [auto-notify.zsh](modules/general/shell/zsh/plugin/auto-notify.zsh)
- **autopair** : Auto-fermeture des guillemets/parenthèses
- **you-should-use** : Suggestions d'alias
- **fzf-tab** : Complétion via fzf, avec aperçu (dossiers, fichiers, services systemd, processus, git)
- **jq-repl** (`Alt+J`) : Construit une expression jq avec résultat en direct, à partir de la commande tapée
  (qui est exécutée)
- **directory-history** (`Ctrl+G`) : Bascule entre l'historique global et celui du dossier courant
- **any-nix-shell** : Prompt conservé dans `nix shell`
- Plugins oh-my-zsh : git, sudo, colored-man-pages,
  history-substring-search, zsh-interactive-cd, command-not-found ; helm, kubectl et terraform (avec les
  alias `kctx`, `kns`, `kubectl` → kubecolor) si un utilisateur a `home-config.kube.enable`,
  docker si Docker est activé

### NeoVim (`shell.nixvim.enable`)

Sur un serveur, `shell.nixvim.light = true` garde le même éditeur avec les seuls LSP Nix, YAML, JSON, Bash,
Dockerfile, Compose et nginx, sans Claude Code.

- **LSP** : Nix (nil), YAML, JSON, Bash, Terraform, Docker et Compose, Helm, nginx, Java,
  Kotlin, TypeScript/ESLint, Vue, Go, Elm, Rust. Diagnostics affichés dans le texte,
  formatage à la demande uniquement (`<leader>lf`, jamais à la sauvegarde)
- **blink.cmp** : Complétion (LSP, chemins, snippets friendly-snippets, buffer, emojis)
- **Claude Code** (claudecode.nvim, `<leader>a…`) : même intégration que l'extension VS Code
  (sélection, diagnostics, diffs à accepter ou refuser), le CLI `claude` est fourni
- **Rétablir** : `U` (`<C-r>` sert à la navigation tmux) ; historique des annulations conservé
  après fermeture (`<leader>fu`), sauf pour les fichiers temporaires (secrets ouverts par `sops`)
- **Presse-papier système** (`<leader>y…`) : `<leader>yb` copie tout le buffer
- **Telescope** : Recherche fuzzy de fichiers, de raccourcis (`<leader>fk`) et de commandes (`<leader>fc`) ;
  pickers git (`<leader>g…`) avec aperçu des diffs en couleur par difftastic
- **Treesitter** : Coloration syntaxique avancée
- **Replis** par treesitter (`za`, `zc`, `zM`, `zR`) : blocs, listes, fonctions ; fichiers ouverts dépliés
- **Which-key** : Aide pour les raccourcis clavier (`<leader>?` pour ceux du buffer)
- Interface : barbar, barbecue, noice, gitsigns, indent-blankline, rainbow-delimiters, thème onedark

### VS Code (`home-config.vscode.enable`)

Paquet `vscode` de nixpkgs unstable (et non VSCodium), extensions gérées par Nix
(`mutableExtensionsDir = false`) :

- Nix (nix-ide + nil), YAML, Kubernetes, Helm, containers, GitLab Workflow
- Java, Kotlin, Gradle, Maven
- Remote SSH, Project Manager, Claude Code
- Markdown All in One, PlantUML, Draw.io, Dendron, LanguageTool
- Prettier (`formatOnSave` activé)
