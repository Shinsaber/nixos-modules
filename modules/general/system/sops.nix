{ config, lib, ... }:

with lib;
let
  cfg = config.shincraft.system.sops;

  # Fichiers sops du host : celui par défaut et ceux de secrets particuliers (`sopsFile`)
  sopsFiles = unique (optional (cfg.defaultSopsFile != null) cfg.defaultSopsFile
    ++ map (s: s.sopsFile) (attrValues config.sops.secrets));

  # Un chemin hors du store (fichier non suivi par Nix) n'est pas lisible en évaluation pure
  readable = file: builtins.isPath file || hasPrefix builtins.storeDir (toString file);

  # Destinataires lus dans les métadonnées du fichier chiffré (`recipient: …` en YAML,
  # `"recipient": "…"` en JSON) ; une clé PGP (`fp: …`) compte comme destinataire classique
  recipients = file: concatMap (line:
    let
      age = builtins.match ''[[:space:]-]*"?recipient"?:[[:space:]]*"?([^"[:space:]]+).*'' line;
      pgp = builtins.match ''[[:space:]-]*"?fp"?:.*'' line;
    in if age != null then age else if pgp != null then [ "pgp" ] else []
  ) (splitString "\n" (builtins.readFile file));

  short = r: if hasPrefix "age1" r then "${substring 0 16 r}…" else r;

  notPostQuantum = concatMap (file:
    let name = baseNameOf (toString file); in
    if !readable file then [ "  - ${name} : illisible à l'évaluation" ]
    else
      let
        all = recipients file;
        bad = filter (r: !hasPrefix "age1pq1" r) all;
      in
      if all == [] then [ "  - ${name} : aucun destinataire trouvé" ]
      else optional (bad != []) "  - ${name} : ${concatMapStringsSep ", " short bad}"
  ) sopsFiles;
in
{
  config = mkIf cfg.enable {
    sops = {
      defaultSopsFile = mkIf (cfg.defaultSopsFile != null) cfg.defaultSopsFile;
      # Déchiffrement par la clé age du host si elle est fournie (post-quantique), sinon par la
      # clé SSH host convertie en clé age (X25519 seul) ; jamais par GPG.
      # Priorité 900 : sops-nix définit déjà ces listes en mkDefault (clés host d'OpenSSH) ; à
      # priorité égale elles s'ajouteraient au lieu de se remplacer. Un host peut les redéfinir.
      age.keyFile        = mkIf (cfg.ageKeyFile != null) cfg.ageKeyFile;
      age.sshKeyPaths    = mkOverride 900 (optional (cfg.ageKeyFile == null) "/etc/ssh/ssh_host_ed25519_key");
      gnupg.sshKeyPaths  = mkOverride 900 [];
    };

    assertions = optionals cfg.postQuantum [
      {
        assertion = cfg.ageKeyFile != null && config.sops.age.sshKeyPaths == [];
        message   = ''
          shincraft.system.sops.postQuantum : définir ageKeyFile (clé `age-keygen -pq`) et ne plus
          déchiffrer avec la clé SSH host (sops.age.sshKeyPaths = [ ]), qui ne peut pas être post-quantique.'';
      }
      {
        assertion = notPostQuantum == [];
        message   = ''
          shincraft.system.sops.postQuantum : fichiers sops avec des destinataires non post-quantiques :
          ${concatStringsSep "\n" notPostQuantum}
          Un seul destinataire classique (age X25519, ssh-ed25519, PGP) suffit pour tout déchiffrer
          avec un futur ordinateur quantique. Le remplacer dans .sops.yaml par une clé hybride
          (`age-keygen -pq`, destinataire age1pq1…), lancer `sops updatekeys <fichier>`, puis faire
          tourner les secrets (voir docs/secrets.md).'';
      }
    ];
  };
}
