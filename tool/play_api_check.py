#!/usr/bin/env python3
"""Sprawdza dostęp do Google Play Developer API kontem usługi.

Użycie:
  python3 tool/play_api_check.py --key /sciezka/play-service-account.json
  PLAY_SERVICE_ACCOUNT_KEY=/sciezka/play-service-account.json python3 tool/play_api_check.py

Wymaga tylko Pythona 3 (stdlib) i `openssl` w PATH. Nie publikuje niczego:
tworzy edycję (edits.insert), odczytuje tory (edits.tracks.list) i usuwa edycję.
Kod wyjścia 0 = połączenie i uprawnienia działają.
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

SCOPE = "https://www.googleapis.com/auth/androidpublisher"
TOKEN_URL = "https://oauth2.googleapis.com/token"
API = "https://androidpublisher.googleapis.com/androidpublisher/v3"


def b64url(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def sign_jwt(claims: dict, private_key: str) -> str:
    header = {"alg": "RS256", "typ": "JWT"}
    signing_input = (
        b64url(json.dumps(header, separators=(",", ":")).encode())
        + "."
        + b64url(json.dumps(claims, separators=(",", ":")).encode())
    )
    with tempfile.NamedTemporaryFile("w", suffix=".pem", delete=False) as fh:
        fh.write(private_key)
        key_path = fh.name
    try:
        proc = subprocess.run(
            ["openssl", "dgst", "-sha256", "-sign", key_path],
            input=signing_input.encode(),
            capture_output=True,
        )
    finally:
        os.unlink(key_path)
    if proc.returncode != 0 or not proc.stdout:
        raise SystemExit(
            "Nie udało się podpisać JWT przez openssl: "
            + proc.stderr.decode(errors="replace").strip()
        )
    return signing_input + "." + b64url(proc.stdout)


def http(method: str, url: str, token: str | None = None, payload: dict | None = None):
    data = None
    headers = {"Accept": "application/json"}
    if payload is not None:
        data = json.dumps(payload).encode()
        headers["Content-Type"] = "application/json"
    if token:
        headers["Authorization"] = "Bearer " + token
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            body = resp.read().decode(errors="replace")
            return resp.status, body
    except urllib.error.HTTPError as error:
        return error.code, error.read().decode(errors="replace")


def explain(status: int, body: str) -> str:
    try:
        parsed = json.loads(body)
        message = parsed.get("error", {}).get("message", body)
        reasons = [
            e.get("reason", "")
            for e in parsed.get("error", {}).get("errors", [])
            if isinstance(e, dict)
        ]
    except Exception:
        message, reasons = body, []
    if status in (401, 403):
        return (
            f"\nWskazówki: HTTP {status}. {message} {reasons or ''}\n"
            "- 401/invalid_client: zły klucz JSON lub usunięte konto usługi.\n"
            "- 403 insufficient permissions: konto usługi nie jest zaproszone w Play Console\n"
            "  (Zarządzaj kontem → Użytkownicy i uprawnienia) albo brakuje uprawnień do Silique;\n"
            "  nowe uprawnienia potrafią propagować się do ~24 h.\n"
            "- 403 'has not been linked': API nie jest włączone w projekcie Cloud\n"
            "  (Google Play Android Developer API) albo projekt nie jest podpięty."
        )
    if status == 404:
        return f"\nWskazówki: HTTP 404 — sprawdź package name ({message})."
    return f"\nHTTP {status}: {message}"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--key", default=os.environ.get("PLAY_SERVICE_ACCOUNT_KEY") or os.environ.get("GOOGLE_APPLICATION_CREDENTIALS"))
    parser.add_argument("--package", default="pl.silique.app")
    args = parser.parse_args()
    key_path = args.key
    if not key_path:
        print("Podaj --key /ścieżkę/do/play-service-account.json", file=sys.stderr)
        return 2
    try:
        with open(key_path, encoding="utf-8") as fh:
            key = json.load(fh)
        email = key["client_email"]
        private_key = key["private_key"]
    except Exception as error:
        print(f"Nie mogę wczytać klucza {key_path}: {error}", file=sys.stderr)
        return 2

    now = int(time.time())
    jwt = sign_jwt(
        {
            "iss": email,
            "scope": SCOPE,
            "aud": TOKEN_URL,
            "iat": now,
            "exp": now + 3600,
        },
        private_key,
    )
    form = ("grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=" + jwt).encode()
    req = urllib.request.Request(
        TOKEN_URL,
        data=form,
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            token_body = resp.read().decode()
    except urllib.error.HTTPError as error:
        print(f"Nie udało się pobrać tokenu ({error.code}): {error.read().decode(errors='replace')}", file=sys.stderr)
        return 1
    token = json.loads(token_body)["access_token"]
    print(f"OK  token uzyskany dla konta usługi: {email}")

    status, body = http("POST", f"{API}/applications/{args.package}/edits", token, {})
    if status != 200:
        print(f"BŁĄD  edits.insert → {explain(status, body)}", file=sys.stderr)
        return 1
    edit_id = json.loads(body)["id"]
    print(f"OK  edycja utworzona (edits.insert) — id {edit_id}")

    status, body = http("GET", f"{API}/applications/{args.package}/edits/{edit_id}/tracks", token)
    if status != 200:
        print(f"BŁĄD  tracks.list → {explain(status, body)}", file=sys.stderr)
        http("DELETE", f"{API}/applications/{args.package}/edits/{edit_id}", token)
        return 1
    tracks = json.loads(body).get("tracks", [])
    print(f"OK  odczytano torów: {len(tracks)}")
    for track in tracks:
        releases = track.get("releases", [])
        versions = ", ".join(
            f"{r.get('versionCodes', [])} ({r.get('status', '?')})" for r in releases
        ) or "brak wydań"
        print(f"    - {track.get('track')}: {versions}")

    status, body = http("DELETE", f"{API}/applications/{args.package}/edits/{edit_id}", token)
    print(("OK  " if status in (200, 204) else "UWAGA  ") + f"edycja sprzątnięta (HTTP {status})")
    print("\nPOŁĄCZENIE DZIAŁA: konto usługi ma dostęp do Play Developer API dla " + args.package + ".")
    return 0


if __name__ == "__main__":
    sys.exit(main())
