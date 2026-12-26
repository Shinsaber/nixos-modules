# Test d'isolation de shincraft.server.cloudcli : deux projets (alice et bob) sur une vraie VM, et une machine
# `dehors` joignable à la fois par une adresse « Internet » (203.0.113.10) et par le réseau local (192.168.1.1).
# Hors de `nix flake check` : il démarre des VM (KVM nécessaire).
{ pkgs }:

let
  image = pkgs.dockerTools.buildImage {
    name = "outils"; tag = "test";
    copyToRoot = pkgs.buildEnv { name = "racine"; paths = [ pkgs.busybox ]; pathsToLink = [ "/bin" ]; };
  };

  # Fausse API Anthropic : enregistre les requêtes, pour vérifier que Claude part bien et avec quel contexte
  fausseApi = pkgs.writeText "api.py" ''
    import http.server
    class H(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            self.send_response(200); self.end_headers(); self.wfile.write(b"dehors")
        def do_POST(self):
            corps = self.rfile.read(int(self.headers.get("content-length", 0)))
            open("/tmp/requetes", "ab").write(corps + b"\n")
            self.send_response(400); self.send_header("content-type", "application/json"); self.end_headers()
            self.wfile.write(b'{"type":"error","error":{"type":"invalid_request_error","message":"reponse-de-la-fausse-api"}}')
        def log_message(self, *a): pass
    http.server.ThreadingHTTPServer(("0.0.0.0", 80), H).serve_forever()
  '';

  # Deux VM indépendantes, à lancer en parallèle : `fichiers` (dossiers, Docker, redémarrage) et `reseau`
  test = { nom, reseau, script }: pkgs.testers.runNixOSTest {
  name = "cloudcli-${nom}";
  globalTimeout = 300;

  nodes = { serveur = { pkgs, ... }: {
    imports = [ ../../modules/server/cloudcli ];
    virtualisation = { memorySize = 2048; cores = 2; diskSize = 4096; vlans = [ 1 ]; };
    networking.interfaces.eth1.ipv4.routes = [{ address = "203.0.113.0"; prefixLength = 24; via = "192.168.1.1"; }];
    environment.systemPackages = [ pkgs.python3 pkgs.curl.bin ];
    shincraft.server.cloudcli = {
      enable = true;
      openFirewall = true;
      dns = [ "192.168.1.1" ];   # dans un réseau bloqué : seul le port 53 doit passer
      projects = {
        alice = { id = 1; hostName = "alice.test"; packages = [ pkgs.python3 pkgs.curl ]; };
        bob   = { id = 2; packages = [ pkgs.python3 pkgs.curl ]; };
      };
    };
  };

  } // pkgs.lib.optionalAttrs reseau { dehors = { pkgs, ... }: {
    virtualisation = { memorySize = 512; vlans = [ 1 ]; };
    networking.firewall.enable = false;
    networking.interfaces.eth1.ipv4.addresses = [{ address = "203.0.113.10"; prefixLength = 24; }];
    services.dnsmasq = { enable = true; resolveLocalQueries = false; settings = { no-resolv = true; address = "/nom.test/203.0.113.10"; }; };
    systemd.services.api = {
      wantedBy = [ "multi-user.target" ];
      after    = [ "network.target" ];
      script   = "exec ${pkgs.python3}/bin/python3 ${fausseApi}";
    };
  }; };

  testScript = ''
    import shlex

    start_all()

    def dans(projet, cmd):
        "Commande lancée exactement comme une session : espaces, environnement et utilisateur du service CloudCLI"
        uid = {"alice": 2001, "bob": 2002}[projet]
        return (f"pid=$(systemctl show -P MainPID cloudcli-{projet}); "
                f"nsenter -t $pid -m -n -S {uid} -G {uid} env -i bash -c "
                + shlex.quote('while IFS= read -r -d "" v; do export "$v"; done < /proc/self/fd/9; cd ~; ' + cmd)
                + " 9</proc/$pid/environ")

    def ok(projet, cmd): return serveur.succeed(dans(projet, cmd))
    def refuse(projet, cmd): return serveur.fail(dans(projet, cmd))

    def pret():
        for p in ("alice", "bob"):
            serveur.wait_for_unit(f"cloudcli-{p}.service")
            serveur.wait_until_succeeds(dans(p, "curl -sf http://localhost:3001/health"), timeout=40)
            serveur.wait_until_succeeds(dans(p, "docker info"), timeout=40)

    pret()
    ${script}
  '';
  };
in
{
  fichiers = test { nom = "fichiers"; reseau = false; script = ''

    with subtest("Dossiers étanches, même après chmod 777"):
        ok("alice", "echo secret-alice > ~/projets/secret; chmod -R 777 ~")
        refuse("bob", "cat /srv/cloudcli/alice/home/projets/secret")
        refuse("bob", "ls /srv/cloudcli/alice")
        # Sans l'espace de montage du service : les droits Unix suffisent
        serveur.fail("setpriv --reuid 2002 --regid 2002 --clear-groups cat /srv/cloudcli/alice/home/projets/secret")
        serveur.succeed("setpriv --reuid 2001 --regid 2001 --clear-groups cat /srv/cloudcli/alice/home/projets/secret")
        refuse("alice", "chmod 777 /srv/cloudcli/alice")
        refuse("bob", "sudo -n true")

    with subtest("Docker propre à chaque projet"):
        for p in ("alice", "bob"):
            ok(p, "docker load < ${image}")
        ok("alice", "docker run -d --name c-alice outils:test sleep 1000")
        assert "c-alice" in ok("alice", "docker ps")
        assert "c-alice" not in ok("bob", "docker ps -a")
        refuse("bob", "docker -H unix:///run/user/2001/docker.sock ps")
        ok("bob", "docker run --rm -v ~/projets:/p outils:test sh -c 'echo x > /p/par-docker'")
        ok("bob", "test $(stat -c %U ~/projets/par-docker) = bob")
        ok("bob", "echo tmp > /tmp/partage; docker run --rm -v /tmp:/t outils:test grep tmp /t/partage")

    with subtest("Un conteneur de bob qui monte /srv ne voit pas alice"):
        refuse("bob", "docker run --rm --privileged -v /srv:/srv outils:test cat /srv/cloudcli/alice/home/projets/secret")

    with subtest("Tout revient après un redémarrage"):
        serveur.shutdown(); serveur.start(); pret()
        assert "c-alice" in ok("alice", "docker ps -a")
        refuse("bob", "ls /srv/cloudcli/alice")
        refuse("bob", "curl -sf -m 4 http://10.100.1.2:3001/health")
        print(serveur.succeed("systemd-analyze security cloudcli-bob --no-pager | tail -1; free -m; systemctl --failed --no-pager"))
  ''; };

  reseau = test { nom = "reseau"; reseau = true; script = ''

    dehors.wait_for_unit("api.service")
    for p in ("alice", "bob"):
        ok(p, "docker load < ${image}")

    with subtest("CloudCLI joignable depuis la machine (futur proxy), une instance par projet"):
        for i in (1, 2):
            serveur.succeed(f"curl -sf http://10.100.{i}.2:3001/health")

    with subtest("Vhost du projet joignable du réseau, WebSocket compris (401 : le jeton manque), pas les ports internes"):
        serveur.wait_for_unit("nginx.service")
        dehors.succeed("${pkgs.curl.bin}/bin/curl -sf -H 'Host: alice.test' http://192.168.1.2/health")
        code = dehors.succeed("${pkgs.curl.bin}/bin/curl -s -m 5 -o /dev/null -w '%{http_code}' -H 'Host: alice.test' -H 'Connection: Upgrade' "
                              "-H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' http://192.168.1.2/ws")
        assert code == "401", code
        # Comme un reverse proxy : avec « Connection: close », la fin de la réponse part d'une socket déjà fermée
        # (visible seulement avec un peu de latence : sans elle, tout est parti avant la fermeture)
        serveur.succeed("${pkgs.iproute2}/bin/tc qdisc add dev eth1 root netem delay 5ms")
        for _ in range(5):
            dehors.succeed("${pkgs.curl.bin}/bin/curl -sf -m 5 -o /dev/null -H 'Connection: close' -H 'Host: alice.test' "
                           "http://192.168.1.2$(${pkgs.curl.bin}/bin/curl -sf -H 'Host: alice.test' http://192.168.1.2/ | grep -oE '/assets/index-[^\"]+[.]css')")
        dehors.succeed("ping -c 1 -W 2 192.168.1.2")
        serveur.succeed("${pkgs.iproute2}/bin/tc qdisc del dev eth1 root")
        dehors.succeed("ip route add 10.100.0.0/16 via 192.168.1.2")
        dehors.fail("${pkgs.curl.bin}/bin/curl -sf -m 4 http://10.100.1.2:3001/health")

    with subtest("Recharger le pare-feu ne coupe pas les sessions"):
        avant = serveur.succeed("systemctl show -P MainPID cloudcli-alice cloudcli-bob")
        serveur.succeed("systemctl reload cloudcli-firewall; systemctl restart firewall")
        assert avant == serveur.succeed("systemctl show -P MainPID cloudcli-alice cloudcli-bob")

    with subtest("Même port dans deux projets, sans se voir"):
        for p in ("alice", "bob"):
            ok(p, f"mkdir -p ~/www && echo page-{p} > ~/www/index.html")
            ok(p, "(cd ~/www; setsid python3 -m http.server 8000 >/dev/null 2>&1 </dev/null &)")
            ok(p, "docker run -d --name web -p 8080:80 -v ~/www:/www outils:test httpd -f -p 80 -h /www")
            for port in (8000, 8080):
                serveur.wait_until_succeeds(dans(p, f"curl -sf http://localhost:{port} | grep page-{p}"), timeout=30)
        refuse("bob", "curl -sf -m 4 http://10.100.1.2:8000")
        refuse("bob", "curl -sf -m 4 http://10.100.1.2:3001/health")
        refuse("bob", "docker run --rm outils:test wget -T 4 -qO- http://10.100.1.2:8000")

    with subtest("Internet joignable, réseau local et machine hôte bloqués"):
        serveur.succeed("curl -sf -m 5 http://192.168.1.1")
        serveur.succeed("setsid python3 -m http.server 9000 >/dev/null 2>&1 </dev/null &")
        serveur.wait_until_succeeds("curl -sf http://127.0.0.1:9000", timeout=15)
        ok("bob", "curl -sf -m 5 http://203.0.113.10")
        ok("bob", "docker run --rm outils:test wget -T 5 -qO- http://203.0.113.10")
        for cible in ("192.168.1.1", "10.100.2.1:9000", "192.168.1.2:9000", "127.0.0.1:9000"):
            refuse("bob", f"curl -sf -m 4 http://{cible}")
        refuse("bob", "docker run --rm outils:test wget -T 4 -qO- http://192.168.1.1")

    with subtest("Noms résolus dans la session et dans ses conteneurs"):
        dehors.wait_for_unit("dnsmasq.service")
        ok("bob", "curl -sf -m 5 http://nom.test")
        ok("bob", "docker run --rm outils:test wget -T 5 -qO- http://nom.test")

    with subtest("Claude part depuis le projet, avec les instructions de la machine"):
        print(serveur.execute(dans("bob", "cd projets; ANTHROPIC_API_KEY=sk-test ANTHROPIC_BASE_URL=http://203.0.113.10 timeout 60 claude -p bonjour 2>&1"))[1])
        dehors.succeed("grep -q 'Réseau isolé, propre à ce projet\\|R.u00e9seau isol' /tmp/requetes")

    with subtest("Sandbox bubblewrap utilisable dans le service"):
        ok("bob", "bwrap --ro-bind / / --dev /dev --proc /proc --unshare-net true")

    with subtest("Évaluation Nix possible"):
        ok("bob", "nix-instantiate --eval -E '1 + 1'")

    with subtest("Un téléchargement lancé par le démon Nix ne contourne pas le blocage"):
        import hashlib
        somme = hashlib.sha256(b"dehors").hexdigest()
        def telecharge(nom, url):
            return ("nix-build --no-out-link -E 'derivation { name = \"%s\"; system = \"x86_64-linux\"; builder = \"/bin/sh\"; "
                    "args = [ \"-c\" \"''${builtins.storePath \"${pkgs.curl.bin}\"}/bin/curl -sf -m 4 %s > $out\" ]; "
                    "outputHashMode = \"flat\"; outputHashAlgo = \"sha256\"; outputHash = \"%s\"; }' 2>&1" % (nom, url, somme))
        serveur.succeed("mkdir -p /tmp/w; printf dehors > /tmp/w/index.html; cd /tmp/w; setsid python3 -m http.server 9001 >/dev/null 2>&1 </dev/null &")
        serveur.wait_until_succeeds("curl -sf http://127.0.0.1:9001 | grep dehors", timeout=15)
        ok("bob", telecharge("internet", "http://203.0.113.10"))
        for nom, url in (("lan", "http://192.168.1.1"), ("hote", "http://127.0.0.1:9001"), ("hote-lan", "http://192.168.1.2:9001")):
            refuse("bob", telecharge(nom, url))

  ''; };
}
