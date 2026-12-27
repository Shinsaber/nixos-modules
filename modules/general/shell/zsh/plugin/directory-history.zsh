# Ctrl+G : basculer entre l'historique global (au départ) et celui du dossier courant.
#
# Même idée que per-directory-history, qui n'est pas compatible avec SHARE_HISTORY : l'historique
# du dossier reste incomplet et le global reçoit des doublons. Ici, zsh gère seul l'historique
# affiché, et chaque commande est en plus ajoutée au fichier de l'autre.
#
# DIRECTORY_HISTORY_BASE : dossier des historiques (défaut : ~/.local/state/zsh/directory-history)

: ${DIRECTORY_HISTORY_BASE:=${XDG_STATE_HOME:-$HOME/.local/state}/zsh/directory-history}
autoload -Uz add-zsh-hook

typeset -g _dirhist_active=   # fichier du dossier affiché, vide en mode global
typeset -g _dirhist_global=   # fichier global, pendant qu'un dossier est affiché

_dirhist_file() {
  REPLY=$DIRECTORY_HISTORY_BASE${${PWD:A}%/}/.zsh_history
}

# Ajoute la commande au fichier que zsh n'alimente pas lui-même
_dirhist_add() {
  local cmd=${1%%$'\n'} REPLY
  [[ -n ${cmd//[[:space:]]/} ]] || return 0
  [[ -o hist_ignore_space && $cmd == ' '* ]] && return 0
  if [[ -n $_dirhist_active ]]; then
    REPLY=$_dirhist_global
  else
    _dirhist_file
    [[ -d ${REPLY:h} ]] || ( umask 077; command mkdir -p -- ${REPLY:h} ) || return 0
  fi
  [[ -n $REPLY ]] || return 0
  # Historique temporaire d'une seule ligne : zsh se charge du format du fichier
  fc -p
  HISTSIZE=10 SAVEHIST=10   # remis à zéro par `fc -p`, rétablis par `fc -P`
  print -Sr -- "$cmd"
  # Pendant zshaddhistory, zsh croit la dernière entrée en cours de saisie et ne l'écrit pas :
  # cette entrée factice prend sa place
  print -Sr -- :
  fc -A -- $REPLY
  fc -P
  return 0
}

_dirhist_show() {
  local REPLY
  _dirhist_file
  [[ -d ${REPLY:h} ]] || ( umask 077; command mkdir -p -- ${REPLY:h} ) || return
  if [[ -n $_dirhist_active ]]; then
    fc -P
  else
    _dirhist_global=$HISTFILE
  fi
  _dirhist_active=$REPLY
  fc -p -- $REPLY
}

# En mode dossier, suit les changements de dossier
_dirhist_precmd() {
  local REPLY
  [[ -n $_dirhist_active ]] || return 0
  _dirhist_file
  [[ $REPLY == $_dirhist_active ]] || _dirhist_show
}

directory-history-toggle() {
  if [[ -n $_dirhist_active ]]; then
    fc -P
    _dirhist_active=
    zle -M 'Historique global'
  else
    _dirhist_show && zle -M "Historique du dossier ${(D)PWD}"
  fi
}
zle -N directory-history-toggle
bindkey '^G' directory-history-toggle

add-zsh-hook zshaddhistory _dirhist_add
add-zsh-hook precmd _dirhist_precmd
