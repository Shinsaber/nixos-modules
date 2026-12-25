"""Relais des alertes : Alertmanager vers ntfy, SMS Free Mobile en secours des alertes critiques.

Alertmanager envoie chaque groupe d'alertes en JSON (webhook) sur /critique ou /avertissement.
Le relais publie une notification ntfy. Pour /critique, si ntfy refuse ou ne répond pas, il
envoie un SMS par l'API Free Mobile. Il répond 502 si rien n'est parti : Alertmanager réessaie,
et l'échec se voit dans ses métriques.

Variables d'environnement :
  RELAY_LISTEN      adresse:port d'écoute
  NTFY_URL          serveur ntfy, NTFY_TOPIC son sujet
  CLICK_URL         lien ouvert depuis la notification (facultatif)
  FREE_MOBILE_USER  identifiant Free Mobile ; absent : pas de SMS
  FREE_MOBILE_URL   adresse de l'API (celle de Free par défaut)
Secrets en credentials systemd : ntfy-token, free-mobile-key.
"""

import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TIMEOUT = 15
SMS_MAX = 900  # l'API refuse les messages trop longs (environ 1 000 caractères)

LEVELS = {
    "critique": {"one": "Alerte critique", "many": "alertes critiques",
                 "priority": 5, "tag": "rotating_light", "sms": True},
    "avertissement": {"one": "Avertissement", "many": "avertissements",
                      "priority": 3, "tag": "warning", "sms": False},
}


def credential(name):
    path = os.path.join(os.environ.get("CREDENTIALS_DIRECTORY", "/nonexistent"), name)
    try:
        with open(path, encoding="utf-8") as f:
            return f.read().strip()
    except OSError:
        return None


NTFY_URL = os.environ["NTFY_URL"].rstrip("/")
NTFY_TOPIC = os.environ["NTFY_TOPIC"]
NTFY_TOKEN = credential("ntfy-token")
CLICK_URL = os.environ.get("CLICK_URL")
FREE_USER = os.environ.get("FREE_MOBILE_USER")
FREE_URL = os.environ.get("FREE_MOBILE_URL", "https://smsapi.free-mobile.fr/sendmsg")
FREE_KEY = credential("free-mobile-key") if FREE_USER else None


def log(message):
    print(message, flush=True)


def summary(alert):
    labels = alert.get("labels", {})
    return alert.get("annotations", {}).get("summary") or "{} ({})".format(
        labels.get("alertname", "alerte"), labels.get("host", labels.get("instance", "?")))


def compose(level, payload):
    """Titre, lignes, priorité et étiquettes de la notification d'un groupe d'alertes."""
    alerts = payload.get("alerts", [])
    firing = [summary(a) for a in alerts if a.get("status") == "firing"]
    resolved = [summary(a) for a in alerts if a.get("status") == "resolved"]
    if firing:
        title = level["one"] if len(firing) == 1 else "{} {}".format(len(firing), level["many"])
        lines = firing + (["Résolu : " + r for r in resolved])
        return title, lines, level["priority"], [level["tag"]]
    title = "Résolu" if len(resolved) == 1 else "{} alertes résolues".format(len(resolved))
    return title, resolved, 2, ["white_check_mark"]


def describe(error):
    if isinstance(error, urllib.error.HTTPError):
        return "HTTP {}".format(error.code)
    if isinstance(error, urllib.error.URLError):
        return str(error.reason)
    return type(error).__name__


def send_ntfy(title, lines, priority, tags):
    body = {"topic": NTFY_TOPIC, "title": title, "message": "\n".join(lines),
            "priority": priority, "tags": tags}
    if CLICK_URL:
        body["click"] = CLICK_URL
    headers = {"Content-Type": "application/json"}
    if NTFY_TOKEN:
        headers["Authorization"] = "Bearer " + NTFY_TOKEN
    request = urllib.request.Request(NTFY_URL + "/", data=json.dumps(body).encode(),
                                     headers=headers, method="POST")
    with urllib.request.urlopen(request, timeout=TIMEOUT):
        pass


def send_sms(title, lines):
    text = "\n".join([title] + ["- " + line for line in lines])
    if len(text) > SMS_MAX:
        text = text[:SMS_MAX - 1] + "…"
    query = urllib.parse.urlencode({"user": FREE_USER, "pass": FREE_KEY, "msg": text})
    with urllib.request.urlopen(FREE_URL + "?" + query, timeout=TIMEOUT):
        pass


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        level = LEVELS.get(self.path.strip("/"))
        if level is None:
            return self.reply(404)
        try:
            payload = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))))
        except ValueError:
            return self.reply(400)

        title, lines, priority, tags = compose(level, payload)
        try:
            send_ntfy(title, lines, priority, tags)
            log("ntfy : envoyé ({}, {})".format(title, "; ".join(lines)))
            return self.reply(200)
        except (urllib.error.URLError, OSError) as error:
            log("ntfy : échec ({}) pour {}".format(describe(error), title))

        if level["sms"] and FREE_USER and FREE_KEY:
            try:
                send_sms(title, lines)
                log("SMS : envoyé en secours ({})".format(title))
                return self.reply(200)
            except (urllib.error.URLError, OSError) as error:
                log("SMS : échec ({})".format(describe(error)))
        return self.reply(502)

    def reply(self, code):
        self.send_response(code)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *args):
        pass  # pas de ligne par requête : seuls les envois sont journalisés


def main():
    host, _, port = os.environ.get("RELAY_LISTEN", "127.0.0.1:9095").rpartition(":")
    if not NTFY_TOKEN:
        log("ntfy : pas de jeton (credential ntfy-token), envoi anonyme")
    if FREE_USER and not FREE_KEY:
        log("SMS : pas de clé (credential free-mobile-key), secours désactivé")
    ThreadingHTTPServer((host, int(port)), Handler).serve_forever()


if __name__ == "__main__":
    sys.exit(main())
