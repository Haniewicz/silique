#!/usr/bin/env python3
"""Wgrywa podpisany AAB do Google Play (Android Publisher API v3).

Domyślnie niczego nie publikuje: tworzy edycję, wgrywa bundle, ustawia tor,
waliduje edycję i ją usuwa. Dopiero `--commit` zatwierdza edycję (wypuszcza
wydanie na tor). Brak sekretów w repo: klucz konta usługi podaje `--key` albo
`PLAY_SERVICE_ACCOUNT_KEY`.

Użycie:
  python3 tool/play_upload.py --key /sciezka/play-service-account.json \
    --aab build/app-release.aab --track alpha --release-name 0.2.71 \
    --notes-pl "…" --notes-en "…" --commit

Wymaga Pythona 3 (stdlib) i `openssl` w PATH (JWT RS256).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.request

try:
    from play_api_check import API, SCOPE, TOKEN_URL, http, sign_jwt
except ImportError:  # uruchomienie jako `python3 tool/play_upload.py` z repo
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from play_api_check import API, SCOPE, TOKEN_URL, http, sign_jwt

UPLOAD = "https://androidpublisher.googleapis.com/upload/androidpublisher/v3"

STATUSES = ("completed", "inProgress", "draft", "halted")
NOTE_LIMIT = 500


def get_token(key_path: str) -> str:
    with open(key_path, encoding="utf-8") as fh:
        key = json.load(fh)
    now = int(time.time())
    jwt = sign_jwt(
        {
            "iss": key["client_email"],
            "scope": SCOPE,
            "aud": TOKEN_URL,
            "iat": now,
            "exp": now + 3600,
        },
        key["private_key"],
    )
    form = (
        "grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion="
        + jwt
    ).encode()
    req = urllib.request.Request(
        TOKEN_URL,
        data=form,
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return json.loads(resp.read().decode())["access_token"]
    except urllib.error.HTTPError as error:
        print(
            f"Nie udało się pobrać tokenu ({error.code}): {error.read().decode(errors='replace')}",
            file=sys.stderr,
        )
        raise SystemExit(1)


def upload_bundle(token: str, package: str, edit_id: str, path: str) -> dict:
    with open(path, "rb") as fh:
        data = fh.read()
    url = f"{UPLOAD}/applications/{package}/edits/{edit_id}/bundles?uploadType=media"
    req = urllib.request.Request(
        url,
        data=data,
        headers={
            "Authorization": "Bearer " + token,
            "Content-Type": "application/octet-stream",
            "Accept": "application/json",
        },
        method="POST",
    )
    last = None
    for attempt in range(1, 4):
        try:
            with urllib.request.urlopen(req, timeout=600) as resp:
                return json.loads(resp.read().decode())
        except urllib.error.HTTPError as error:
            body = error.read().decode(errors="replace")
            last = f"HTTP {error.code}: {body}"
            if error.code not in (429, 500, 502, 503, 504):
                break
        except (TimeoutError, urllib.error.URLError) as error:
            last = f"{error.__class__.__name__}: {error}"
        print(f"  upload próba {attempt} nieudana ({last}); ponawiam", file=sys.stderr)
        time.sleep(5 * attempt)
    msg = last or "nieznany błąd"
    print(f"BŁĄD uploadu bundle: {msg}", file=sys.stderr)
    raise SystemExit(1)


def make_release(args) -> dict:
    notes = []
    pl = (args.notes_pl or "").strip()
    en = (args.notes_en or "").strip()
    if len(pl) > NOTE_LIMIT or len(en) > NOTE_LIMIT:
        print(
            f"BŁĄD: notatki wydania mają limit {NOTE_LIMIT} znaków na język "
            f"(pl={len(pl)}, en={len(en)}).",
            file=sys.stderr,
        )
        raise SystemExit(2)
    if pl:
        notes.append({"language": "pl-PL", "text": pl})
    if en:
        notes.append({"language": "en-US", "text": en})
    release = {"versionCodes": [args.version_code], "status": args.status}
    if args.release_name:
        release["name"] = args.release_name
    if notes:
        release["releaseNotes"] = notes
    return {"track": args.track, "releases": [release]}


def show_track(token: str, package: str, track: str) -> None:
    status, body = http("POST", f"{API}/applications/{package}/edits", token, {})
    if status != 200:
        print(f"UWAGA: nie mogę utworzyć edycji do odczytu ({status}): {body[:300]}", file=sys.stderr)
        return
    edit_id = json.loads(body)["id"]
    try:
        status, body = http(
            "GET", f"{API}/applications/{package}/edits/{edit_id}/tracks/{track}", token
        )
        print(f"TOR {track}: HTTP {status}")
        print(body)
        status, body = http(
            "GET", f"{API}/applications/{package}/edits/{edit_id}/bundles", token
        )
        if status == 200:
            bundles = json.loads(body).get("bundles", [])
            print("BUNDLE w aplikacji:")
            for bundle in bundles:
                print(
                    f"  versionCode={bundle.get('versionCode')} "
                    f"sha256={bundle.get('sha256')} sha1={bundle.get('sha1')}"
                )
    finally:
        http("DELETE", f"{API}/applications/{package}/edits/{edit_id}", token)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--key",
        default=os.environ.get("PLAY_SERVICE_ACCOUNT_KEY")
        or os.environ.get("GOOGLE_APPLICATION_CREDENTIALS"),
    )
    parser.add_argument("--package", default="pl.silique.app")
    parser.add_argument("--aab", required=True)
    parser.add_argument("--track", default="alpha")
    parser.add_argument("--release-name", default="")
    parser.add_argument("--version-code", required=True)
    parser.add_argument("--status", default="completed", choices=STATUSES)
    parser.add_argument("--notes-pl", default="")
    parser.add_argument("--notes-en", default="")
    parser.add_argument(
        "--commit",
        action="store_true",
        help="Zatwierdź edycję i wypuść wydanie. Bez tej flagi edycja jest walidowana i usuwana.",
    )
    args = parser.parse_args()
    if not args.key:
        print("Podaj --key /ścieżkę/do/play-service-account.json", file=sys.stderr)
        return 2
    if not os.path.isfile(args.aab):
        print(f"Brak pliku AAB: {args.aab}", file=sys.stderr)
        return 2

    digest = hashlib.sha256()
    with open(args.aab, "rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            digest.update(chunk)
    print(f"AAB: {args.aab} ({os.path.getsize(args.aab)} B, sha256 {digest.hexdigest()})")

    token = get_token(args.key)
    status, body = http("POST", f"{API}/applications/{args.package}/edits", token, {})
    if status != 200:
        print(f"BŁĄD edits.insert ({status}): {body[:1500]}", file=sys.stderr)
        return 1
    edit_id = json.loads(body)["id"]
    print(f"Edycja: {edit_id}")
    committed = False
    try:
        bundle = upload_bundle(token, args.package, edit_id, args.aab)
        print(f"Bundle: {json.dumps(bundle, ensure_ascii=False)}")
        release = make_release(args)
        print(f"Tor {args.track}: {json.dumps(release, ensure_ascii=False)}")
        status, body = http(
            "PUT",
            f"{API}/applications/{args.package}/edits/{edit_id}/tracks/{args.track}",
            token,
            release,
        )
        if status != 200:
            print(f"BŁĄD tracks.update ({status}): {body[:1500]}", file=sys.stderr)
            return 1
        print(f"Tor zaktualizowany: {body[:600]}")

        status, body = http(
            "POST", f"{API}/applications/{args.package}/edits/{edit_id}:validate", token, {}
        )
        if status != 200:
            print(f"BŁĄD walidacji edycji ({status}): {body[:2000]}", file=sys.stderr)
            return 1
        print("Walidacja edycji: OK")

        if not args.commit:
            print("Bez --commit: edycja NIE została zatwierdzona; usuwam ją.")
            print(json.dumps(release, ensure_ascii=False, indent=2))
            return 0

        status, body = http(
            "POST", f"{API}/applications/{args.package}/edits/{edit_id}:commit", token, {}
        )
        if status != 200:
            print(f"BŁĄD commit ({status}): {body[:2000]}", file=sys.stderr)
            return 1
        committed = True
        print(f"COMMIT OK: {body[:800]}")
        show_track(token, args.package, args.track)
        return 0
    finally:
        if not committed:
            status, _ = http(
                "DELETE", f"{API}/applications/{args.package}/edits/{edit_id}", token
            )
            print(f"Edycja usunięta: HTTP {status}")


if __name__ == "__main__":
    sys.exit(main())
