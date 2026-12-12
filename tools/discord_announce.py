#!/usr/bin/env python3
"""Announce a stable T-Box release in the Discord #announcements channel.

Usage:
  gh release view vX.Y.Z --json name,url,body > rel.json
  DISCORD_WEBHOOK=... python3 tools/discord_announce.py rel.json [--dry-run] [--test]

--dry-run  print the message instead of sending it.
--test     send it, then delete it right away (checks the webhook works).
Without DISCORD_WEBHOOK it does nothing, so a fork or a missing secret never fails the build.
"""
import json
import os
import re
import sys
import urllib.request

LIMIT = 3900  # Discord allows 4096 characters in an embed description


def build(rel):
    body = rel["body"].replace("\r\n", "\n")
    body = body.split("\n---")[0].strip()  # drop "Build N · sha" and the signing note
    body = re.sub(r"^#{1,6}\s*(.+)$", r"**\1**", body, flags=re.M)
    if len(body) > LIMIT:
        body = body[:LIMIT].rsplit("\n", 1)[0] + "\n…"
    body += (
        f"\n\n[Download and full notes]({rel['url']})"
        "\nFeather/AltStore source: https://raw.githubusercontent.com/maniac75/t-box-for-torbox/main/docs/source.json"
    )
    return {
        "username": "T-Box",
        "allowed_mentions": {"parse": []},
        "embeds": [{
            "title": f"{rel['name']} is out",
            "url": rel["url"],
            "description": body,
            "color": 0x2B7FFF,
        }],
    }


def send(url, payload, wait):
    req = urllib.request.Request(
        url + ("?wait=true" if wait else ""),
        data=json.dumps(payload).encode(),
        headers={"Content-Type": "application/json", "User-Agent": "T-Box-release-bot"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read() or b"{}")


def delete(url, message_id):
    req = urllib.request.Request(
        f"{url}/messages/{message_id}",
        headers={"User-Agent": "T-Box-release-bot"},
        method="DELETE",
    )
    urllib.request.urlopen(req, timeout=30).close()


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    flags = {a for a in sys.argv[1:] if a.startswith("--")}
    payload = build(json.load(open(args[0], encoding="utf-8")))
    if "--dry-run" in flags:
        print(json.dumps(payload, indent=2, ensure_ascii=False))
        return
    url = os.environ.get("DISCORD_WEBHOOK", "").strip()
    if not url:
        print("DISCORD_WEBHOOK not set: skipping the Discord announcement")
        return
    if "--test" in flags:
        msg = send(url, payload, wait=True)
        delete(url, msg["id"])
        print("Test message sent and deleted")
        return
    send(url, payload, wait=False)
    print("Announced on Discord")


if __name__ == "__main__":
    main()
