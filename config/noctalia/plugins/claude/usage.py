#!/usr/bin/env python3
"""Print the account's Claude rate limits as ari's usage.json does: {"rate_limits": {"five_hour": {...}, ...}}.

The limits come from claude.ai's usage endpoint, signed in with Claude Code's own login, so they count use from
everywhere (the desktop app, claude.ai, every Claude Code session), not only from the Claude Code sessions that write
usage.json. The token is only read, never refreshed (a refresh would rotate it under Claude Code): once it has
expired, this fails until Claude Code runs again and renews it. Exits 1, printing nothing, on any failure.
"""
import datetime
import json
import os
import sys
import time
import urllib.request

URL = "https://api.anthropic.com/api/oauth/usage"


def token():
    base = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")
    with open(os.path.join(base, ".credentials.json")) as f:
        oauth = json.load(f)["claudeAiOauth"]
    expires = oauth.get("expiresAt")
    if expires and expires / 1000 <= time.time():
        raise RuntimeError("token expired")
    return oauth["accessToken"]


def window(w):
    if not isinstance(w, dict) or w.get("utilization") is None:
        return None
    used = w.get("utilization_precise", w["utilization"])
    resets = 0
    if w.get("resets_at"):
        resets = int(datetime.datetime.fromisoformat(w["resets_at"]).timestamp())
    return {"used_percentage": used, "resets_at": resets}


def main():
    req = urllib.request.Request(URL, headers={
        "Authorization": "Bearer " + token(),
        "anthropic-beta": "oauth-2025-04-20",
        "User-Agent": "noctalia-claude-limits",
    })
    with urllib.request.urlopen(req, timeout=10) as r:
        data = json.load(r)
    limits = {k: w for k in ("five_hour", "seven_day") if (w := window(data.get(k)))}
    if not limits:
        raise RuntimeError("no limits in the reply")
    print(json.dumps({"rate_limits": limits}))


if __name__ == "__main__":
    try:
        main()
    except Exception as e:  # noqa: BLE001 - any failure means "no reading"; the plugin keeps its last one
        print(e, file=sys.stderr)
        sys.exit(1)
