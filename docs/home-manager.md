# Poste sans NixOS (Ubuntu…) : home-manager seul

`homeModules.general` reprend, sur une distribution classique, la partie de `shincraft.*` qui ne
demande pas les droits root. Le contenu (paquets, zsh, tmux, vim, SSH, git…) est le même fichier que
pour NixOS : une modification profite aux deux.

> État : évalué par `nix flake check` (`tests/home.nix`), pas encore essayé sur une vraie machine.

## Qui fait quoi

| Géré par la distribution (`apt`)                                    | Géré par `homeModules.general`                    |
|---------------------------------------------------------------------|---------------------------------------------------|
| Noyau, démarrage, chiffrement du disque, pare-feu, antivirus        | Outils en ligne de commande                       |
| Plasma, SDDM, PipeWire, Bluetooth, impression, disposition clavier  | Applications graphiques (`gui.*`), polices        |
| NetworkManager et ses VPN, `/etc/hosts`, certificats                | git, alias SSH, VS Code, Chromium (`home-config.*`) |
| Démon Docker, libvirt, Wireshark, sshfs, Steam, Waydroid            | zsh, tmux, vim, nixvim (`shell.*`)                |

Un programme qui a besoin d'un binaire setuid (`fusermount`, `dumpcap`…) doit venir de la
distribution : celui de Nix ne peut pas l'être. `sshfs` est installé par Nix avec les autres outils,
mais il ne pourra pas monter sans root.

## Configuration

```nix
# flake.nix du dépôt des machines
homeConfigurations."moi@poste" = shinsaber.home-manager.lib.homeManagerConfiguration {
  pkgs    = shinsaber.nixos.legacyPackages.x86_64-linux;
  modules = [ shinsaber.homeModules.general ./homes/poste.nix ];
};
```

```nix
# homes/poste.nix
{ lib, ... }:
{
  home.username     = "moi";
  home.stateVersion = "26.11"; # version à la première installation, ne plus la changer
  nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) [ "terraform" ];

  shincraft = {
    home-config = { git.enable = true; kube.enable = true; };   # = users.<nom>.home-config sous NixOS
    shell       = { zsh.enable = true; tmux.enable = true; nixvim.enable = true; };
    gui.enable  = true;
    tools.virtualisation.docker = true;   # outils seulement, le démon vient d'apt
  };
}
```

Options disponibles : `home-config.*`, `shell.*`, `gui.enable`, `gui.pkgs.*`, `tools.hack.enable` et
`tools.virtualisation.docker`. Les autres (`system.*`, `gui.plasma`, `gui.keyboard`, `gui.audio`,
`tools.java7`…) n'existent que sous NixOS.

## Installation

1. Installer la distribution, le bureau et zsh : `sudo apt install kde-plasma-desktop zsh`.
2. Installer Nix en mode multi-utilisateur, puis activer les flakes dans `/etc/nix/nix.conf` :
   `experimental-features = nix-command flakes`.
3. Derrière un proxy d'entreprise qui déchiffre le TLS : installer son certificat dans le système
   (`update-ca-certificates`), puis ajouter
   `ssl-cert-file = /etc/ssl/certs/ca-certificates.crt` dans `/etc/nix/nix.conf` et redémarrer
   `nix-daemon`.
4. Première activation (`-b` garde une copie des fichiers existants, `.zshrc` par exemple) :
   ```sh
   nix run home-manager/release-26.11 -- switch -b avant-hm --flake .#moi@poste
   ```
   Ensuite : `home-manager switch --flake .#moi@poste`. Retour arrière : `home-manager generations`.
5. Pilotes graphiques : lancer la commande `sudo …/non-nixos-gpu-setup` affichée par l'activation,
   et la relancer quand elle le redemande après une mise à jour.
6. Shell : `chsh -s /usr/bin/zsh`. Garder le zsh de la distribution comme shell de connexion : si
   Nix est indisponible, la connexion reste possible.

## Chromium, VS Code et applications Electron

Ubuntu interdit par AppArmor les espaces de noms utilisateur aux programmes sans profil, ce qui
empêche la sandbox de Chromium installé par Nix de démarrer. Deux solutions :

- laisser `chromium.enable` et `vscode.enable` à `false` et installer ces logiciels par les paquets
  de leurs éditeurs, livrés avec un profil (le plus simple sur un poste géré) ;
- ajouter un profil AppArmor qui autorise `userns` pour ces binaires de `/nix/store`. C'est un
  assouplissement de la sécurité du système : à faire valider sur un poste d'entreprise.

Ne pas utiliser `--no-sandbox`, ni désactiver la restriction pour tout le système.
