# Chargé avant l'intégration fournie par fzf, qui ne définit cette fonction que si elle n'existe pas.
# Machines proposées par `ssh **<Tab>` : seulement les alias de la configuration SSH, sans
# known_hosts, /etc/hosts ni les HostName.
__fzf_list_hosts() {
  command cat ~/.ssh/config /etc/ssh/ssh_config 2> /dev/null |
    command awk 'tolower($1) == "host" { for (i = 2; i <= NF; i++) if ($i !~ /[*?%]/) print $i }' |
    command sort -u
}
