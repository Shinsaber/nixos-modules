# Réglages de fzf-tab. Variables disponibles dans les aperçus : $word (choix), $realpath (si
# c'est un fichier), $group (titre du groupe), $words (ligne de commande).

# Groupes nommés, et couleurs des fichiers comme dans ls
zstyle ':completion:*:descriptions' format '[%d]'
zstyle ':completion:*' list-colors ${(s.:.)LS_COLORS}
# Menu de zsh désactivé : fzf-tab le remplace
zstyle ':completion:*' menu no
# Branches et commits par date, et non par ordre alphabétique
zstyle ':completion:*:git-(checkout|switch|log|show|rebase|merge|diff):*' sort false
# Passer d'un groupe à l'autre
zstyle ':fzf-tab:*' switch-group '<' '>'

() {
  local ctx file='
    if [[ -d $realpath ]]; then eza -1 --color=always --icons=always --group-directories-first -- $realpath
    elif [[ -f $realpath ]]; then bat --color=always --style=numbers --line-range=:200 -- $realpath
    fi'
  local -A preview=(
    # Dossiers et fichiers (les alias sont développés : cat -> bat, v -> nvim)
    '(cd|pushd|ls|eza|cp|mv|rm|cat|bat|less|vi|vim|nvim)' $file
    'systemctl-*' '
      local -a user; (( $words[(I)--user] )) && user=(--user)
      SYSTEMD_COLORS=1 systemctl $user status --no-pager --lines=10 -- $word 2>/dev/null'
    '(kill|ps)' '[[ $word == <-> ]] && ps -o user,pcpu,pmem,etime,args -ww -p $word'
    'git-(checkout|switch|log|show|rebase|merge)' '
      git log --oneline --graph --color=always --max-count=30 $word -- 2>/dev/null'
    # Fichier non suivi : comparé à un fichier vide
    'git-(add|diff|restore)' '
      if [[ $group == *untracked* ]]; then git --no-pager diff --color=always --no-index -- /dev/null $realpath
      elif [[ -n $realpath ]]; then git --no-pager diff --color=always -- $realpath
      fi'
  )
  for ctx in ${(k)preview}; do
    zstyle ":fzf-tab:complete:$ctx:*" fzf-preview $preview[$ctx]
    # Sans cela, la hauteur suit le nombre de choix et l'aperçu est illisible
    zstyle ":fzf-tab:complete:$ctx:*" fzf-min-height 18
  done
}
