# Alt+J : construire une expression jq en voyant son résultat en direct (fzf).
# Même principe que https://github.com/reegnz/jq-zsh-plugin, réécrit ici.
#
#   curl -s https://… <Alt+J>   ->   curl -s https://… | jq '.items[].name'
#
# ⚠ La commande à gauche du curseur est exécutée (une fois) pour obtenir le JSON.
#
# Dans fzf : Tab reprend le chemin sélectionné, Entrée valide l'expression tapée, Échap annule,
# Maj+↑/↓ fait défiler le résultat. Une expression invalide affiche l'erreur puis le dernier
# résultat valide.

# Chemins présents dans le JSON, écrits en jq : .items[].metadata["mon-label"]
_jq_repl_paths='
  [ inputs | paths
    | map(if type == "number" then "[]"
          elif test("^[A-Za-z_][A-Za-z0-9_]*$") then "." + .
          else "[" + tojson + "]" end)
    | join("") | if startswith(".") then . else "." + . end
  ] | unique[]'

# $1 : expression, $2 : dossier temporaire
_jq_repl_preview='
  if jq -C -- "$1" "$2/in" > "$2/new" 2> "$2/err"; then
    mv "$2/new" "$2/last"
  else
    printf "\033[31m%s\033[0m\n\n" "$(head -n 3 "$2/err")"
  fi
  cat "$2/last" 2> /dev/null'

jq-repl-widget() {
  setopt localoptions localtraps extendedglob pipefail no_monitor
  # Sans le « | » final éventuel
  local cmd=${LBUFFER%%[[:space:]|]#} dir query
  if [[ -z $cmd ]]; then
    zle -M "Alt+J : taper d'abord une commande qui affiche du JSON"
    return 1
  fi

  dir=$(command mktemp -d) || return
  {
    zle -R "jq : exécution de la commande…"
    # Sous-shell du shell courant : alias et fonctions utilisables
    ( eval "$cmd" ) < /dev/null > $dir/in 2> $dir/err
    if [[ ! -s $dir/in ]] || ! command jq -rn "$_jq_repl_paths" $dir/in > $dir/paths 2>> $dir/err; then
      zle -M "Pas de JSON lisible : $(command tail -n 1 $dir/err)"
      return 1
    fi

    query=$(_JQ_REPL_PREVIEW=$_jq_repl_preview _JQ_REPL_DIR=$dir FZF_DEFAULT_OPTS= command fzf \
      --height=99% --layout=reverse --query=. --prompt='jq> ' \
      --with-shell='sh -c' \
      --preview='sh -c "$_JQ_REPL_PREVIEW" sh {q} "$_JQ_REPL_DIR"' --preview-window=down:75% \
      --bind='tab:replace-query,enter:print-query' \
      --bind='shift-up:preview-up,shift-down:preview-down' < $dir/paths) &&
      [[ -n $query ]] && LBUFFER="$cmd | jq ${(qq)query}"
    zle reset-prompt
  } always {
    command rm -rf -- $dir
  }
}
zle -N jq-repl-widget
bindkey '\ej' jq-repl-widget
