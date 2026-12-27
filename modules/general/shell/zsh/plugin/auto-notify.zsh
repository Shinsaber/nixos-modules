# Notification de bureau à la fin des commandes longues, en local comme à travers SSH.
# Même principe et mêmes variables que le plugin zsh-auto-notify (plus maintenu), réécrit ici.
#
# - Session graphique locale : notify-send.
# - Session SSH, ou sans affichage (ex. après `sudo -i`) : séquence d'échappement que SSH transporte
#   comme n'importe quel texte, et que le terminal du poste client transforme en notification. Rien
#   n'est à installer ni à ouvrir sur le poste client :
#     * OSC 777 : Konsole, Ghostty, WezTerm, foot ;
#     * OSC 99  : kitty (Konsole aussi, mais son $TERM ne permet pas de le reconnaître).
#   tmux doit laisser passer ces séquences : `allow-passthrough all` (voir tmux.conf). `on` ne
#   suffirait pas : il bloque les panneaux qui ne sont pas à l'écran.
#
# Variables :
#   AUTO_NOTIFY_THRESHOLD      durée minimale en secondes (défaut : 10)
#   AUTO_NOTIFY_EXPIRE_TIME    durée d'affichage de notify-send en millisecondes (défaut : 8000)
#   AUTO_NOTIFY_IGNORE         commandes ignorées (tableau) ; `git log` ignore aussi `git log -p`
#   AUTO_NOTIFY_WHITELIST      si non vide, seules ces commandes notifient (tableau)
#   AUTO_NOTIFY_TERMINAL_BELL  1 : ajoute la cloche, pour un terminal sans OSC 777 (défaut : 0)
#
# `disable_auto_notify` et `enable_auto_notify` : couper et rétablir dans le shell courant.

zmodload zsh/datetime
autoload -Uz add-zsh-hook

: ${AUTO_NOTIFY_THRESHOLD:=10}
: ${AUTO_NOTIFY_EXPIRE_TIME:=8000}
: ${AUTO_NOTIFY_TERMINAL_BELL:=0}

typeset -ga AUTO_NOTIFY_IGNORE AUTO_NOTIFY_WHITELIST
# Programmes interactifs : leur durée ne dit rien d'un travail terminé
(( $#AUTO_NOTIFY_IGNORE )) || AUTO_NOTIFY_IGNORE=(
  vi vim nvim nano
  less more man bat tig watch
  top htop btop ncdu
  ssh mosh tmux su bash zsh nix-shell
  fzf claude
  docker
  kubectl kubecolor k9s
  ga glo
  'git commit' 'git log' 'git diff' 'git show'
  'nix develop' 'nix shell'
  'journalctl -f' 'tail -f'
)

# Vrai si la commande (alias déjà développés) ne doit pas notifier
_auto_notify_ignored() {
  emulate -L zsh
  # Dans un tube, c'est la dernière commande qui occupe le terminal (`… | less`)
  local -a words=(${(z)${1##*\|}})
  local entry

  while (( $#words )); do
    case $words[1] in
      sudo|doas)
        shift words
        while [[ $words[1] == -* ]]; do
          case $words[1] in
            -i|-s|--login|--shell) return 0 ;;           # shell root interactif
            -u|-g|-h|-p)           shift words ;;        # option suivie d'une valeur
          esac
          (( $#words )) && shift words
        done ;;
      [A-Za-z_]*=*|command|noglob|nocorrect|time|env) shift words ;;
      *) break ;;
    esac
  done
  (( $#words )) || return 0

  words[1]=${words[1]:t}
  local cmd="${(j: :)words}"
  for entry in $AUTO_NOTIFY_WHITELIST; do
    [[ $cmd == $entry || $cmd == "$entry "* ]] && return 1
  done
  (( $#AUTO_NOTIFY_WHITELIST )) && return 0
  for entry in $AUTO_NOTIFY_IGNORE; do
    [[ $cmd == $entry || $cmd == "$entry "* ]] && return 0
  done
  return 1
}

# Encapsule une séquence pour qu'un tmux la transmette au terminal qui l'affiche
_auto_notify_tmux_wrap() {
  # Variable nécessaire : entre guillemets, $'\e' n'est pas interprété dans ${…//…}
  local esc=$'\e'
  REPLY="${esc}Ptmux;${1//$esc/$esc$esc}${esc}\\"
}

# Envoie une séquence au terminal, à travers chaque tmux traversé
_auto_notify_emit() {
  local REPLY=$1 outer=$TERM
  if [[ -n $TMUX ]]; then
    _auto_notify_tmux_wrap "$REPLY"
    outer=$2   # terminal dans lequel ce tmux est lui-même affiché
  fi
  # tmux du poste client, vu depuis la machine distante (ou après `sudo -i`) : $TMUX n'est pas
  # transmis, seul $TERM le trahit
  [[ $outer == (tmux|screen)* ]] && _auto_notify_tmux_wrap "$REPLY"
  printf '%s' "$REPLY"
}

_auto_notify_terminal() {
  emulate -L zsh
  local title=$1 body=$2 urgency=$3 client=$TERM
  [[ -n $TMUX ]] && client=$(tmux display-message -p '#{client_termname}' 2>/dev/null)

  if [[ $client == xterm-kitty ]]; then
    # Titre puis corps, regroupés par l'identifiant i ; u=2 : critique
    local id="auto-notify-$$-$RANDOM"
    _auto_notify_emit $'\e]99;'"i=$id:d=0:u=$urgency:p=title;$title"$'\e\\' "$client"
    _auto_notify_emit $'\e]99;'"i=$id:d=1:p=body;$body"$'\e\\' "$client"
  else
    # Le « ; » sépare les champs
    _auto_notify_emit $'\e]777;notify;'"${title//;/,};${body//;/,}"$'\e\\' "$client"
  fi
  [[ $AUTO_NOTIFY_TERMINAL_BELL == 1 ]] && printf '\a'
  return 0
}

_auto_notify_send() {
  emulate -L zsh
  local cmd=$1 mark='✔' result='Terminé en' level=normal duration
  local -i elapsed=$2 code=$3 urgency=1

  if (( code )); then
    mark='✘' result="Échec (code $code) après" level=critical urgency=2
  fi
  (( elapsed >= 3600 )) && duration+="$(( elapsed / 3600 )) h "
  (( elapsed >= 60 ))   && duration+="$(( elapsed % 3600 / 60 )) min "
  duration+="$(( elapsed % 60 )) s"

  # Une seule ligne, sans caractère de contrôle qui couperait la séquence
  cmd=${cmd//[[:cntrl:]]/ }
  (( $#cmd > 80 )) && cmd="${cmd[1,79]}…"
  local title="$mark $cmd" body="$result $duration"

  if [[ -z $SSH_CONNECTION$SSH_CLIENT$SSH_TTY && -n $WAYLAND_DISPLAY$DISPLAY ]]; then
    # Sans démon de notification joignable : repli sur le terminal
    notify-send --app-name=zsh --urgency=$level --expire-time=$AUTO_NOTIFY_EXPIRE_TIME \
      --hint=int:transient:1 -- "$title" "$body" 2>/dev/null && return
  fi
  _auto_notify_terminal "$title" "$body — ${(%):-%n@%m}" $urgency
}

_auto_notify_preexec() {
  # $1 : commande tapée, vide si l'historique est désactivé ; $3 : alias développés
  _auto_notify_cmd=${1:-$2} _auto_notify_full=$3 _auto_notify_start=$EPOCHSECONDS
}

_auto_notify_precmd() {
  local -i code=$? elapsed
  [[ -n $_auto_notify_start ]] || return 0
  (( elapsed = EPOCHSECONDS - _auto_notify_start ))
  # Vidé tout de suite : une ligne vide ne doit pas notifier à nouveau
  _auto_notify_start=
  (( elapsed >= AUTO_NOTIFY_THRESHOLD )) || return 0
  # 130 : Ctrl+C, 148 : Ctrl+Z ; l'utilisateur est devant son terminal
  (( code == 130 || code == 148 )) && return 0
  _auto_notify_ignored "$_auto_notify_full" && return 0
  _auto_notify_send "$_auto_notify_cmd" $elapsed $code
}

enable_auto_notify() {
  typeset -g _auto_notify_cmd= _auto_notify_full= _auto_notify_start=
  add-zsh-hook preexec _auto_notify_preexec
  add-zsh-hook precmd _auto_notify_precmd
}

disable_auto_notify() {
  add-zsh-hook -d preexec _auto_notify_preexec
  add-zsh-hook -d precmd _auto_notify_precmd
}

enable_auto_notify
