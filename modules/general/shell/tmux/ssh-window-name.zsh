# Note la machine visée par `ssh` dans une option du panneau tmux (@ssh_host), que
# automatic-rename-format affiche comme nom de fenêtre tant que ssh est au premier plan.
# Le nom est celui qui est tapé (alias SSH compris), sans l'utilisateur ni le port.

_tmux_ssh_host() {
  emulate -L zsh -o extended_glob
  [[ -n $TMUX && -n $TMUX_PANE ]] || return 0
  # $3 : alias développés. Mots à partir de `ssh`, où qu'il soit (`cd x && ssh srv`)
  local -a words=(${(z)3})
  local -i i=${words[(i)(ssh|*/ssh)]}
  (( i < $#words )) || return 0
  shift $i words

  while [[ $words[1] == -* ]]; do
    # Option dont la valeur est le mot suivant (`-p 22`, `-vp 22`, mais pas `-p22`)
    [[ $words[1] == -[^BbcDEeFIiJLlmOoPpQRSWw]#[BbcDEeFIiJLlmOoPpQRSWw] ]] && shift words
    (( $#words )) && shift words
  done

  local host=${${(Q)words[1]}#ssh://}
  host=${host##*@}
  # Port d'une URL ssh:// ; une adresse IPv6 contient plusieurs « : »
  [[ $host == [^:]##:<-> ]] && host=${host%:*}
  host=${host//[^A-Za-z0-9._:-]/}
  [[ -n $host ]] && tmux set-option -p -t "$TMUX_PANE" @ssh_host "$host" 2>/dev/null
  return 0
}
autoload -Uz add-zsh-hook
add-zsh-hook preexec _tmux_ssh_host
