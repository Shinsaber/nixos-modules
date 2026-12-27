# Gestion des secrets — sops-nix

[sops-nix](https://github.com/Mic92/sops-nix).

Plusieurs secrets par fichier, **templates** (fichiers
d'environnement composés, ex. RomM), redémarrage automatique des services quand un secret
change (`restartUnits`), noms des secrets lisibles dans les diffs.

## Principe

- Les fichiers de secrets sont **chiffrés** (YAML) et vivent dans le dépôt **privé** des hosts.
  Ce dépôt-ci ne contient que les noms des secrets attendus.
- Au build, seul le fichier chiffré entre dans `/nix/store`. Les services reçoivent un
  **chemin** (`/run/secrets/<nom>`).
- À l'activation, sops-nix déchiffre vers un ramfs (rien en clair sur disque ni dans le
  store) avec la **clé SSH host** de la machine (`/etc/ssh/ssh_host_ed25519_key`, convertie en
  clé age) ou, avec `ageKeyFile`, une **clé age post-quantique** propre au host (voir
  [plus bas](#post-quantique)).
- Ne **jamais** lire un secret à l'évaluation (`builtins.readFile`, interpolation dans une
  chaîne) : il serait recopié en clair dans le store. Toujours passer le chemin, ou
  `sops.placeholder` dans un `sops.templates`.

## Activation dans un host

```nix
shincraft.system.sops = {
  enable          = true;
  defaultSopsFile = ../secrets/mavm.yaml;
  # Recommandé : clé age hybride du host et refus des destinataires classiques
  ageKeyFile      = "/var/lib/sops-nix/key.txt";
  postQuantum     = true;
};
```

Les modules serveur déclarent eux-mêmes leurs secrets dans ce fichier, sous des noms fixes.
Chaque option `…File` reste prioritaire : si elle est renseignée, le module utilise ce fichier
au lieu de sops.

## Noms des secrets attendus

| Module                  | Secret sops                      | Quand                                            |
| ----------------------- | -------------------------------- | ------------------------------------------------ |
| `server.nextcloud.s3`   | `nextcloud/s3-secret`            | `s3.enable`, sans `s3.secretFile`                |
| `server.nextcloud.oidc` | `oidc/<clientId>`                | `oidc.enable`, sans `clientSecretFile`           |
| `server.kanidm`         | `kanidm/admin-password`          | sans `adminPasswordFile`                         |
|                         | `kanidm/idm-admin-password`      | sans `idmAdminPasswordFile`                      |
|                         | `oidc/<client>`                  | pour chaque `oauth2.<client>`, sans `secretFile` |
| `server.onlyoffice`     | `onlyoffice/jwt-secret`          | sans `jwtSecretFile` (même valeur côté Nextcloud) |
| `server.nextcloud.onlyoffice` | `onlyoffice/jwt-secret`  | `onlyoffice.enable`                              |
| `server.eurooffice`     | `eurooffice/jwt-secret`          | sans `environmentFile` (même valeur côté Nextcloud) |
| `server.nextcloud.eurooffice` | `eurooffice/jwt-secret`  | `eurooffice.enable`                              |
| `system.backup`         | `backup/s3-secret`               | `backup.enable`, s'il y a au moins un job       |
|                         | `backup/<job>-password`          | pour chaque job (`nextcloud`, `kanidm`, `romm`, `collectionnard`, `monitoring`…) |
| `users.<nom>`           | `users/<nom>-password`           | `user-config.sopsPassword` (hash `mkpasswd -m yescrypt`) |
| `server.romm`           | `romm/db-password`               | toujours                                         |
|                         | `romm/db-root-password`          | toujours                                         |
|                         | `romm/auth-secret-key`           | toujours (`openssl rand -hex 32`)                |
|                         | `romm/screenscraper-password`    | `screenscraper.enable`                           |
|                         | `romm/retroachievements-api-key` | `retroachievements.enable`                       |
|                         | `romm/steamgriddb-api-key`       | `steamgriddb.enable`                             |
| `server.collectionnard` | `collectionnard/jwt-secret`      | sans `jwtSecretFile` (`openssl rand -base64 48`) |
| `server.monitoring`     | `grafana/admin-password`         | sans `grafana.adminPasswordFile` (lu à la création de la base) |
|                         | `grafana/secret-key`             | sans `grafana.secretKeyFile` (ne plus la changer) |
|                         | `oidc/<clientId>`                | `grafana.oidc.enable`, sans `clientSecretFile` (même valeur côté Kanidm) |
|                         | `pve/token`                      | `proxmox.enable`, sans `proxmox.tokenFile` (valeur affichée par `pveum user token add`) |
|                         | `routeros/<nom>-password`        | pour chaque `routers.<nom>`, sans `passwordFile` |
| `server.monitoring.alerting` | `ntfy/monitoring-token`    | sans `ntfy.tokenFile` (même valeur que sur le serveur ntfy) |
|                         | `alerting/free-mobile-key`       | `sms.enable`, sans `sms.keyFile` (clé de l'espace abonné Free Mobile) |
|                         | `alerting/smtp-password`         | `email.enable`, sans `email.passwordFile`        |
|                         | `alerting/heartbeat-url`         | `heartbeat.enable`, sans `heartbeat.urlFile` (adresse de ping, ex. healthchecks.io) |
| `server.ntfy`           | `ntfy/<nom>-password-hash`       | pour chaque `users.<nom>` avec `password` (défaut), sans `passwordHashFile` (`ntfy user hash`) |
|                         | `ntfy/<nom>-token`               | `users.<nom>.token`, sans `tokenFile` (`ntfy token generate`) |

Un fichier de secrets prend la forme d'un YAML imbriqué (la clé `nextcloud/s3-secret`
correspond à `nextcloud:` → `s3-secret:`) :

```yaml
nextcloud:
  s3-secret: "…"
oidc:
  nextcloud: "…"
```

## Générer une valeur

Outils absents du système : préfixer par `nix shell nixpkgs#<paquet> -c` (`openssl`, `pwgen`,
`xkcdpass`, `mkpasswd`, `jq`, `ntfy-sh` pour `ntfy`). Du plus simple au plus complexe :

```sh
# Secret lu seulement par des machines (JWT, OIDC, clé de session, mot de passe restic ou de
# base de données) : le choix par défaut
openssl rand -hex 32                     # 64 caractères 0-9a-f, 256 bits
openssl rand -base64 48                  # 64 caractères A-Za-z0-9+/, 384 bits

# Mot de passe sans symboles (champ de longueur limitée, service qui refuse les symboles)
LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 32; echo                  # 32 caractères, 190 bits
pwgen -s 32 1                                                                 # équivalent

# Mot de passe avec symboles (service qui en exige)
LC_ALL=C tr -dc 'A-Za-z0-9!%*+,.:=?@^_~-' </dev/urandom | head -c 24; echo    # 24 caractères, 150 bits

# Phrase de passe à taper ou à retenir (admin Grafana ou Kanidm, mot de passe de session)
xkcdpass -n 6 -d -                             # 6 mots anglais, ~76 bits
xkcdpass -w fr-freelang -v '[a-z]' -n 6 -d -   # 6 mots français sans accents, ~79 bits

# Mot de passe d'un utilisateur (secret users/<nom>-password) : c'est le hash qui va dans sops
mkpasswd -m yescrypt                     # demande le mot de passe, affiche $y$…

# Compte ntfy : empreinte du mot de passe (secret ntfy/<nom>-password-hash) et jeton (ntfy/<nom>-token)
ntfy user hash                           # demande le mot de passe deux fois, affiche $2a$…
ntfy token generate                      # tk_…
```

- **Symboles** : éviter `"`, `'`, `\`, `$`, `` ` ``, `#` et l'espace. Les secrets finissent dans
  des fichiers d'environnement (`sops.templates`, ex. RomM) ou de configuration qui les
  interpréteraient (c'est pourquoi la commande `tr` donne la liste des symboles au lieu de
  `pwgen -y`). Pour un mot de passe placé dans une URL (`utilisateur:motdepasse@hôte`), rester
  en alphanumérique.
- **Dans le YAML**, mettre la valeur entre guillemets (`"…"`) : sans eux, une valeur qui commence
  par `*`, `!`, `@`, `%`… ou qui ressemble à un nombre est mal lue.
- Les **clés d'API** (ScreenScraper, RetroAchievements, SteamGridDB) et les **identifiants S3**
  sont fournis par le service, ils ne se génèrent pas.

Pour écrire la valeur directement dans le fichier, sans qu'elle s'affiche ni passe dans
l'historique du shell (`sops set` attend une chaîne JSON, d'où `jq -R .` ; le fichier doit
déjà exister) :

```sh
openssl rand -hex 32 | jq -R . | sops set --value-stdin secrets/mavm.yaml '["romm"]["auth-secret-key"]'
```

## Mise en place (dépôt des hosts)

1. **Clé personnelle** (pour éditer les secrets) : au choix.

   - **Une clé age post-quantique** (recommandé, obligatoire avec `postQuantum`) :

     ```sh
     mkdir -p ~/.config/sops/age
     nix shell nixpkgs#age -c age-keygen -pq -o ~/.config/sops/age/keys.txt   # → Public key: age1pq1…
     ```

     sops lit ce fichier tout seul. Il déchiffre **tous** les secrets : en garder une copie hors
     ligne (gestionnaire de mots de passe, clé USB chiffrée).

     Pour le protéger par une **phrase de passe** (chiffrement symétrique scrypt, non menacé par
     le quantique) :

     ```sh
     cd ~/.config/sops/age
     nix shell nixpkgs#age -c age -p -o keys.txt.age keys.txt       # demande la phrase deux fois
     SOPS_AGE_KEY_FILE=keys.txt.age sops -d …/secrets/mavm.yaml      # vérifier
     mv keys.txt.age keys.txt
     ```

     sops demande alors la phrase à **chaque** commande (il n'y a pas d'agent pour age). Pour la
     lire dans un gestionnaire de mots de passe : `SOPS_AGE_KEY_CMD="pass show sops/age"`
     (commande qui affiche la clé en clair). La clé d'un **host** reste en clair : sops-nix la lit
     au démarrage, sans personne pour taper la phrase.
   - **Sa clé SSH ed25519** (rien à générer, mais X25519 seul) : mettre **directement** la clé
     publique SSH dans `.sops.yaml` (`ssh-ed25519 AAAA…`, contenu de `~/.ssh/id_ed25519.pub`).
     sops lit tout seul `~/.ssh/id_ed25519` pour déchiffrer (autre chemin :
     `SOPS_AGE_SSH_PRIVATE_KEY_FILE`). Si la clé a une passphrase, sops la demande à chaque
     commande : il ne passe pas par `ssh-agent`. Une clé SSH hybride `ssh-mldsa44-ed25519` ne
     convient pas : sops la refuse (`unknown key algorithm`), age ne connaît que les clés SSH
     ed25519 et RSA.
   ⚠ Pour sa clé SSH personnelle, utiliser la forme `ssh-ed25519 AAAA…` et **pas** sa
   conversion `ssh-to-age` : sops déchiffre avec la clé SSH telle quelle, qui ne correspond
   qu'à un destinataire `ssh-ed25519`. Pour les **hosts**, c'est l'inverse (étape 2) :
   sops-nix convertit la clé SSH host en clé age, donc le destinataire doit être le `age1…`
   donné par `ssh-to-age`.

2. **Clé d'un host** existant :

   - **clé age post-quantique**, générée sur le host (elle n'en sort jamais) :

     ```sh
     ssh root@mavm.mondomaine.fr 'install -d -m 700 /var/lib/sops-nix &&
       nix shell nixpkgs#age -c age-keygen -pq -o /var/lib/sops-nix/key.txt'   # → Public key: age1pq1…
     ```

     puis `ageKeyFile = "/var/lib/sops-nix/key.txt";` dans le host ;
   - ou clé publique age dérivée de sa clé SSH host (X25519 seul) :

     ```sh
     ssh-keyscan -t ed25519 mavm.mondomaine.fr | nix shell nixpkgs#ssh-to-age -c ssh-to-age
     ```

   Pour une **nouvelle VM**, générer la clé host à l'avance et la déposer à l'installation :
   voir [proxmox.md](proxmox.md#secrets-sops).

3. **`.sops.yaml`** à la racine du dépôt des hosts : qui peut déchiffrer quel fichier.

   ```yaml
   keys:
     - &moi age1pq1aaaa… # clé personnelle (ou ssh-ed25519 AAAA…, sans le commentaire)
     - &mavm age1pq1bbbb… # clé du host mavm (ou age1… dérivée de sa clé SSH host)
     - &idm age1pq1cccc… # clé du host idm
   creation_rules:
     - path_regex: secrets/mavm\.yaml$
       key_groups: [{ age: [*moi, *mavm] }]
     - path_regex: secrets/idm\.yaml$
       key_groups: [{ age: [*moi, *idm] }]
   ```

4. **Créer ou éditer** un fichier : `nix shell nixpkgs#sops -c sops secrets/mavm.yaml`.
5. **Après un ajout de destinataire** dans `.sops.yaml` : `sops updatekeys secrets/mavm.yaml`.
6. **Déployer** : `nixos-rebuild switch --target-host …`. Les services concernés redémarrent
   automatiquement.

## Post-quantique

Les fichiers chiffrés vivent dans un dépôt git hébergé : quiconque en obtient une copie
aujourd'hui pourra les déchiffrer le jour où un ordinateur quantique cassera X25519 (« stocker
maintenant, déchiffrer plus tard »). Les valeurs sont chiffrées en AES-256, qui n'est pas
menacé ; c'est la clé de données, chiffrée pour chaque destinataire, qui est exposée.

Une clé `age-keygen -pq` (destinataire `age1pq1…`) est **hybride** : ML-KEM-768 + X25519, il
faut casser les deux. age 1.3 et sops 3.13 (nixpkgs 26.11) la gèrent, sops-nix aussi.

⚠ sops accepte **sans avertir** un fichier qui mélange destinataires hybrides et classiques, et
un seul destinataire classique suffit à tout déchiffrer. Avec `postQuantum = true`, l'évaluation
du host échoue si l'un de ses fichiers (celui par défaut et les `sopsFile` des secrets) a un
destinataire autre que `age1pq1…` :

```
- shincraft.system.sops.postQuantum : fichiers sops avec des destinataires non post-quantiques :
  - mavm.yaml : age1uym4dgp5s79z…, ssh-ed25519
```

### Migrer un host

1. **Clé personnelle** post-quantique (étape 1 de la mise en place).
2. **Clé du host** générée sur le host, dans `/var/lib/sops-nix/key.txt` (étape 2). Elle doit
   exister **avant** le déploiement suivant : sans elle, sops-nix ne déchiffre plus rien.
3. **Ajouter** les nouvelles clés `age1pq1…` dans `.sops.yaml`, à côté des anciennes, puis
   `sops updatekeys secrets/mavm.yaml`.
4. Dans le host, `ageKeyFile = "/var/lib/sops-nix/key.txt";`, puis déployer. Vérifier que les
   secrets sont là (`ls /run/secrets/`) et que les services ont démarré.
5. **Retirer** les anciennes clés (`age1…` des hosts, `ssh-ed25519` personnelle) de
   `.sops.yaml`, `sops updatekeys`, ajouter `postQuantum = true;` dans le host et déployer.
6. **Faire tourner les secrets** : l'historique git (et les anciennes générations dans le
   `/nix/store` du host) garde les versions chiffrées pour les clés classiques. Seule une
   nouvelle valeur les rend inutiles. Points d'attention :
   - **restic** : le mot de passe ne protège que la clé maîtresse du dépôt, qui ne change
     jamais (`restic key add`/`key remove` ne changent que le mot de passe). Pour une vraie
     rotation, créer un nouveau dépôt (`restic init --from-repo <ancien> --copy-chunker-params`)
     et y recopier l'historique (`restic copy`), qui est alors rechiffré ;
   - **MariaDB (RomM)** : changer aussi le mot de passe dans la base (`ALTER USER`), lue
     seulement à la création ;
   - **clés S3** : créer de nouveaux identifiants chez le fournisseur, puis supprimer les anciens ;
   - **OIDC, JWT** : nouvelle valeur des deux côtés ; les sessions en cours sont fermées.

   Puis, sur le host, `nix-collect-garbage -d` supprime les anciennes copies du store.

## Secret partagé entre deux hosts (OIDC)

Le secret d'un client OIDC est connu à la fois du fournisseur (Kanidm) et du service
(Nextcloud), sous le même nom `oidc/<client>`. Deux possibilités :

- mettre **la même valeur** dans le fichier de chaque host ;
- ou un fichier commun `secrets/oidc.yaml` chiffré pour les deux hosts, référencé dans chacun :
  `sops.secrets."oidc/nextcloud".sopsFile = ../secrets/oidc.yaml;`.

Générer la valeur avec `openssl rand -hex 32`.

## À savoir

- **MariaDB (RomM)** ne lit ses mots de passe qu'à la création de la base : en migrant une
  installation existante, reprendre les **mêmes** valeurs dans sops.
- **Rotation** : éditer le fichier avec `sops`, puis déployer.
- La clé SSH host d'une machine (ou son `ageKeyFile`) **est** sa clé de déchiffrement : la
  régénérer (réinstallation sans la conserver) oblige à mettre à jour `.sops.yaml` puis à
  lancer `sops updatekeys`.
