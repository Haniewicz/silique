# Publikacja Silique w Google Play

Stan na 2026-12-07. Dotyczy aplikacji Androida z tożsamością `pl.silique.app`
i usuniętym wewnętrznym auto-aktualizatorem (aktualizacje tylko z Play — patrz
[migration-android-package.md](migration-android-package.md)).

## Co już jest w repo

- `applicationId = "pl.silique.app"` i `namespace` — **nazwa pakietu jest
  trwała** w Play, więc nie zmieniaj jej po pierwszym uploadzie.
- Workflow **`android-play.yml`** w `Haniewicz/silique-releases`: buduje podpisany
  AAB z podanego SHA, weryfikuje **certyfikat klucza przesyłania**
  (`fa1b2470…505e`), pakiet `pl.silique.app`, `versionCode` w zakresie
  77…2 100 000 000 oraz `versionName` (pinned bundletool 1.18.1), publikuje
  artefakt `silique-play-aab`.
  Nie publikuje wydania i nie dotyka kanałów aktualizacji.
- Polityka prywatności: <https://haniewicz.github.io/silique-privacy/>
  (źródło: `Haniewicz/silique-privacy`; **przed zgłoszeniem uzupełnić e-mail**).
- Tożsamość podpisu — **dwa klucze** (Play wymaga, by klucz przesyłania różnił
  się od klucza podpisywania aplikacji):
  - **app signing key** (podpisuje instalacje z Play, ten sam co APK z GitHuba):
    `silique-release.jks`, `keyAlias=silique`, cert
    `d6d285cbe51d9b9fe919e0b7f4e56113b4c74e9c23baf701f6b89de76d18ea9b`
    (`CN=Silique`); sekrety `ANDROID_KEYSTORE_BASE64`,
    `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_PASSWORD`.
  - **upload key** (podpisuje AAB wysyłany do Play; Play przepisuje go na app
    signing key): `silique-play-upload.jks`, `keyAlias=upload`, cert
    `fa1b2470469044607002d49f4ac0fcdfcbbb09d982ae4b732cb3964c7d85505e`
    (`CN=Silique Upload`); sekrety `ANDROID_PLAY_UPLOAD_KEYSTORE_BASE64`,
    `ANDROID_PLAY_UPLOAD_STORE_PASSWORD`, `ANDROID_PLAY_UPLOAD_KEY_PASSWORD`.
  - Lokalne i GitHub APK buduje się **app signing key**, AAB wyłącznie
    **upload key** — dzięki temu certyfikat instalacji z Play = certyfikat APK
    z GitHuba i kanały się nie rozjeżdżają.

## 1. Konto deweloperskie (właściciel)

1. <https://play.google.com/console> → załóż konto **osobiste**, opłać $25,
   przejdź weryfikację tożsamości (zwykle 1–3 dni), włącz 2FA.
2. Nazwa dewelopera jest publiczna (np. „Kamil Haniewicz"). Adres e-mail konta
   będzie widoczny dla Google, nie w sklepie; osobny e-mail kontaktowy podaj
   w listingu.
3. Konto osobiste utworzone po 2023-11-13 wymaga **12 testerów opt-in przez
   14 kolejnych dni** w closed testing, zanim dostaniesz produkcję
   (<https://support.google.com/googleplay/android-developer/answer/14151465>).

## 2. Utworzenie aplikacji

- Play Console → **Create app**:
  - nazwa: `Silique` (≤30 znaków; można zmienić później),
  - **package name: `pl.silique.app`** (nieodwracalne; sprawdź, czy konsola
    przyjmuje — jeśli nazwa jest zajęta, zatrzymaj się),
  - język domyślny: polski, typ: aplikacja,
  - **free** (zmiana free→paid jest niemożliwa),
  - e-mail kontaktowy, deklaracje, akceptacja Play App Signing.

## 3. Klucz podpisu (Play App Signing)

W pierwszym release step jest sekcja **App signing**. Rekomendacja: **własny
klucz jako app signing key**, żeby certyfikat w Play był ten sam co w APK
z GitHuba (zgodność podpisów i jednakowe aktualizacje). Od 0.2.70 obowiązuje
**nowy klucz CN=Silique** (certyfikat `d6d285cb…ea9b`, wygenerowany 2026-12-11);
stare instalacje podpisane poprzednim kluczem wymagają reinstalacji — patrz
[signing-identity-rotation](signing-identity-rotation-2026-12-11.md).

1. W konsoli: **Change app signing key → Export and upload** (opcja „Use an
   existing key from a Java keystore"). Konsola poda komendę `pepk.jar` z
   `--encryptionkey=...` (jednorazowy klucz sesji).
2. Wykonaj na maszynie z keystore (Mac właściciela, plik `silique-release.jks`
   kopiowany z sekretów lub z `~/.local/share/silique-signing/`):
   ```sh
   java -jar pepk.jar --keystore=silique-release.jks --alias=silique \
     --output=app-signing.zip --include-cert --rsa-aes-encryption \
     --encryption-key-path=encryption_public_key.pem
   ```
   Wgraj `app-signing.zip`. **Nie zgaduj aliasu** — potwierdź `keytool -list`.
3. AAB podpisujesz tym samym keystore (Play pozwala użyć klucza app signing jako
   upload key; opcjonalnie wygeneruj później osobny upload key i dodaj go do
   sekretów CI — wtedy workflow musi podpisywać AAB nowym kluczem i **pin
   certyfikatu `d6d285cb…` w `android-play.yml` trzeba zmienić** na certyfikat
   upload key, bo `keytool -printcert` na AAB pokaże już inny certyfikat).
4. **Kopia klucza jest warunkiem życia aplikacji**: utrata własnego app signing
   key = brak możliwości aktualizacji. Alternatywa: pozwól Google wygenerować
   klucz, a do dystrybucji poza sklepem pobieraj podpisany universal APK z
   Play Console (wtedy zmienia się proces kanału GitHub — decyzja właściciela).
5. Jeśli keystore zgubisz/kradzież: **upload key** da się zresetować, a własny
   app signing key da się *teoretycznie* wymienić przez Play (key upgrade), ale
   to skomplikowana procedura i nie jest awaryjnym planem — traktuj klucz jako
   nieodwracalny. Certyfikat jest ważny do 2054-03-06 (Play nie wymaga rotacji
   przed 2033).

## Model szyfrowania (stan po 2026-12-07)

- Każda notatka (tytuł, treść, tagi, folder) jest szyfrowana lokalnie AEAD
  kluczem notatnika. Klucz notatnika jest opakowany kluczem instalacji, który
  zależy od trybu poświadczeń: systemowy magazyn kluczy (Android Keystore,
  macOS Keychain, Windows DPAPI, Secret Service), a w trybie `local` — prywatny
  plik aplikacji (słabsza ochrona, nadal sandbox). Notatnik z dodatkowym hasłem
  wyprowadza klucz z hasła (Argon2id) i nie zapisuje go w ogóle.
- Aplikacja nie zapisuje już jawnych plików `.md`; starsze kopie lustrzane są
  usuwane przy pierwszym uruchomieniu nowej wersji, a jawne dokumenty z
  poprzednich wersji są przepieczętowywane przy pierwszym odblokowaniu.
- Obrazy są szyfrowane tym samym kluczem notatnika (manifest + chunki); notatki
  ukryte mają dodatkową warstwę hasłową. Synchronizacja jest szyfrowana
  end-to-end (serwer widzi techniczne metadane).
- Ustawienia interfejsu (skróty, motyw) nie są notatkami i mogą być zapisane
  lokalnie jawnie.

## 3a. Push zatwierdzonych commitów (wymagane)

Workflow checkoutuje źródło z **publicznego** `Haniewicz/silique` i podaje pełny
SHA — commit musi być wypchnięty, inaczej checkout skończy się błędem 422.
Kolejność zgodna z polityką repo: bump `pubspec.yaml`, notatki `docs/<wersja>.md`,
merge `dev`→`main`, `git push origin main` (albo push gałęzi, z której SHA ma
być budowany). Lokalne commity `dev` bez pusha nie istnieją dla CI.

## 4. Budowanie AAB

Z commita, który ma być opublikowany (pełny 40-hex SHA obecny w
`Haniewicz/silique`):

```sh
gh workflow run android-play.yml -R Haniewicz/silique-releases \
  -f source_ref=<PEŁNY_SHA>
# opcjonalnie drugi upload z wyższym versionCode:
# gh workflow run android-play.yml -R Haniewicz/silique-releases \
#   -f source_ref=<PEŁNY_SHA> -f build_number=78
gh run list -R Haniewicz/silique-releases --workflow android-play.yml --limit 3
gh run download <RUN_ID> -R Haniewicz/silique-releases -n silique-play-aab
```

Workflow w podsumowaniu runu podaje `package`, `versionCode`, `versionName`,
SHA-256 certyfikatu i SHA-256 bundle'a. Artefakt: `app-release.aab`.

Ograniczenia Play: `versionCode` musi rosnąć przy każdym uploadzie. Publiczne
wydanie GitHub `0.2.68+77` (2026-12-05) nie zawiera szyfrowania lokalnego,
dlatego pierwszy upload do Play to **0.2.69+78** (commit z bumpem), następne
79, 80… `versionName` trzymamy spójnie z wydaniami GitHub.

Weryfikacja lokalna (opcjonalna, na maszynie z keystore) — AAB z workflow musi
mieć `versionCode` 78 lub wyższy:

```sh
flutter build appbundle --release           # android/key.properties musi istnieć
B=build/app/outputs/bundle/release/app-release.aab
keytool -printcert -jarfile "$B" | grep SHA256
java -jar bundletool-all-1.18.1.jar dump manifest --bundle "$B" --module base | grep -E 'package=|versionCode|versionName'
```

## 5. Upload i tory testowe

1. **Internal testing** (od razu): Test and release → Testing → Internal testing
   → Create new release → wgraj AAB → dodaj testerów (e-maile) → Roll out.
   Internal testing nie liczy się do wymogu 12 testerów.
2. **Closed testing**: 12 testerów, opt-in **nieprzerwanie 14 dni**. Zmiana
   testera/opt-out resetuje licznik. Po 14 dniach: Dashboard → **Apply for
   production** (pytania o testy, urządzenia, gotowość; odpowiedzi warto
   przygotować z sekcji 7).
3. **Production**: Create release → AAB → staged rollout (np. 10% → 100%).
   Review zwykle ≤7 dni. Rollout można wstrzymać (Halt rollout).

### Upload przez Play Developer API (od 2026-12-17)

Dostęp konta usługi do `pl.silique.app` sprawdza read-only
`python3 tool/play_api_check.py --key <klucz>`. Po zbudowaniu AAB workflow
`android-play.yml`:

```sh
python3 tool/play_upload.py --key /sciezka/play-service-account.json \
  --aab app-release.aab --track alpha --release-name 0.2.71 --version-code 80 \
  --notes-pl "…" --notes-en "…"
# po sprawdzeniu wyniku: to samo wywołanie z --commit
```

Bez `--commit` skrypt wgrywa bundle do roboczej edycji, ustawia tor, waliduje
edycję i ją usuwa — niczego nie publikuje. Z `--commit` zatwierdza edycję:
`alpha` to **Closed testing**, `internal` to **Internal testing**. Jeżeli
odpowiedź na commit zaginie, skrypt nie usuwa edycji i nie ponawia commitu
(nie jest idempotentny): odczytuje tor i mówi, czy `versionCode` już tam jest;
przy niepewnym wyniku sprawdź Play Console. Skrypt nie zmienia listy testerów
(API `edits.testers` obsługuje tylko grupy Google; listy e-mail konfiguruje
się w konsoli). Klucz konta usługi trzymać poza repo
(`.private/play-service-account.json`, 0600).

## 6. App content (deklaracje)

- **Privacy policy**: `https://haniewicz.github.io/silique-privacy/`
  (uzupełnij najpierw e-mail w `index.html`).
- **Ads**: „No, my app does not contain ads".
- **Foreground service** (dla target API 36): zadeklaruj typ **dataSync**,
  opis celu (synchronizacja notatek) i, jeśli konsola poprosi, krótkie wideo
  demonstracyjne. Manifest ma `FOREGROUND_SERVICE_DATA_SYNC` i
  `SiliqueSyncService`. Wymagania:
  <https://support.google.com/googleplay/android-developer/answer/13392821>.
- **Countries/regions**: wybierz kraje dystrybucji (start: Polska + wybrane).
- **Store settings**: kategoria (Productivity lub Tools), dane kontaktowe
  dewelopera, e-mail wsparcia, adres strony.
- **Data safety** (wersja bez publicznego serwera dewelopera): aplikacja
  **nie zbiera** danych użytkownika i nie udostępnia ich deweloperowi; dane
  notatek są lokalne i szyfrowane; synchronizacja opcjonalna wyłącznie
  z serwerem użytkownika (deweloper jej nie odbiera). Brak analityki, reklam,
  crash-SDK. Jeżeli kiedykolwiek uruchomisz publiczny serwer z rejestracją
  e-mail — **zaktualizuj politykę i Data safety** (e-mail = dane osobowe;
  potrzebne też usuwanie konta).
- **Sign-in details**: nie dotyczy (aplikacja działa bez konta).
- **Target audience**: grupy 13+ (nie zaznaczaj poniżej 13 — Families policy);
  **content rating**: ankieta IARC → kategoria Productivity/Utility, brak
  treści wrażliwych → zwykle „Everyone"/PEGI 3.
- **Target API**: aplikacja ma targetSdk 36 (spełnia wymóg Play dla nowych
  aplikacji). Sprawdź ostrzeżenia w pre-launch report (np. 16 KB pages —
  biblioteki mają `p_align ≥ 0x4000`, zgodnie).
- **Link do polityki w aplikacji**: Play wymaga polityki w listingu; dla
  aplikacji z deklaracjami danych warto dodać też link w Ustawieniach
  (obecnie brak — zadanie do backlogu).
- **Data safety — szyfrowanie**: notatki są szyfrowane na urządzeniu (AEAD;
  klucz chroniony przez systemowy magazyn kluczy, prywatny plik aplikacji albo
  hasło notatnika — zależnie od konfiguracji), a synchronizacja jest szyfrowana
  end-to-end. Eksport/udostępnienie tworzy jawną kopię na żądanie użytkownika.
  Deweloper nie zbiera danych; „encrypted in transit" dotyczy wyłącznie ruchu do
  serwera wskazanego przez użytkownika (HTTPS).
- **Government/news/health/financial features**: nie.
- **Permissions**: po usunięciu auto-aktualizatora nie ma wrażliwych uprawnień;
  ewentualne ostrzeżenia Play (np. 16 KB page size) obsłuż zgodnie z raportem
  pre-launch.

## 7. Store listing

| Element | PL | EN |
| --- | --- | --- |
| Tytuł (≤30) | `Silique — prywatne notatki` | `Silique — private notes` |
| Krótki opis (≤80) | `Zaszyfrowane notatki Markdown z synchronizacją z Twoim serwerem.` | `Encrypted Markdown notes with optional sync to your own server.` |
| Pełny opis (≤4000) | patrz `play/listing-pl.md` | patrz `play/listing-en.md` |

Grafiki: ikona **512×512** PNG, feature graphic **1024×500**, **2–8 zrzutów
z telefonu** (PNG/JPEG, 16:9 lub 9:16, 320–3840 px). Zrzuty muszą pokazywać
realny interfejs (lista notatek, edytor, menu zaznaczenia, Ustawienia,
synchronizacja). Nie dodawaj tekstu „wkrótce" ani fałszywych funkcji.

## 8. Checklista przed pierwszym uploadem

- [ ] konto zweryfikowane, $25 opłacone
- [ ] aplikacja utworzona z `pl.silique.app` (konsola przyjęła nazwę)
- [ ] bump wersji + notatki + merge `dev`→`main` + **push** do `Haniewicz/silique`
- [ ] odcisk app signing key w Play Console = `d6d285cb…18ea9b` (CN=Silique)
- [ ] odcisk upload key = `fa1b2470…8505e` (CN=Silique Upload; Play nie pozwala użyć tego samego certyfikatu co app signing)
- [ ] deklaracja Foreground service (dataSync) w App content
- [ ] polityka prywatności publiczna, z uzupełnionym e-mailem
- [ ] app signing key = istniejący keystore (`keytool -list` potwierdza alias)
- [ ] AAB z workflow, cert upload key `fa1b2470…`, `versionCode` = 79 (0.2.70)
- [ ] store listing PL+EN, ikona, feature graphic, zrzuty
- [ ] Data safety / content rating / target audience wypełnione
- [ ] internal testing: instalacja z Play na jednym urządzeniu
- [ ] closed testing: 12 testerów, start licznika 14 dni
- [ ] production access → staged rollout

## 9. Po publikacji

- Android aktualizuje się **tylko z Play**; kanał APK z GitHuba zostaje dla
  sideloadu (bez auto-aktualizacji).
- Nowe wydanie: bump `pubspec.yaml` (build rośnie) → merge `dev`→`main` →
  workflow AAB → upload do Play (lub `-f build_number=` dla dodatkowego uploadu
  tego samego SHA).
- Rollback: wstrzymaj rollout; poprawka = nowy, wyższy `versionCode`.
- Nie usuwaj aplikacji z konsoli, żeby „zacząć od nowa" — nazwa pakietu
  przepada bezpowrotnie.
