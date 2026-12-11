# Rotacja tożsamości podpisu Androida (2026-12-11)

Decyzja właściciela: nowy klucz podpisu z tożsamością `CN=Silique` zamiast
historycznego `CN=Nova Notes`. Alias keystore: `silique` (wcześniej `nova-notes`).

## Co się zmieniło

| | Przed | Po (od 0.2.70) |
| --- | --- | --- |
| Keystore | `silique-release.jks` (klucz z 2026-10-19) | **nowy** `silique-release.jks` (2026-12-11) |
| Alias | `nova-notes` / `silique` po zmianie aliasu | `silique` |
| CN certyfikatu | `CN=Nova Notes` | **`CN=Silique`** |
| SHA-256 certyfikatu | `2021902e8c43…3467996e` | **`d6d285cbe51d9b9fe919e0b7f4e56113b4c74e9c23baf701f6b89de76d18ea9b`** |
| Algorytm | RSA 4096, ważny do 2054 | RSA 4096, ważny do 2054 |

Nowy certyfikat jest self-signed (jak poprzedni), PKP/Trusted Web Activity nie
dotyczy. Stary klucz i certyfikat zachowano wyłącznie do weryfikacji wydań
≤ 0.2.69 (`.private/legacy-silique-release-2026-12-11.jks`).

## Konsekwencje

- **Android:** podpis aplikacji się zmienił, więc instalacje 0.2.69 (i starsze)
  **nie przyjmą aktualizacji** nowego pakietu. Trzeba: eksport vaulta (ZIP) lub
  pełny sync → odinstalowanie starej wersji → instalacja 0.2.70 → import/login →
  ponowne dodanie widgetów. To ta sama procedura, co przy zmianie applicationId.
- **GitHub APK:** nowe wydania są podpisane nowym kluczem; użytkownicy starego
  kanału muszą przejść migrację opisaną wyżej.
- **Play:** jeśli aplikacja **nie była jeszcze enrollmentowana**, przy tworzeniu
  release wybierz **Export and upload** nowego keystore jako app signing key
  (PEPK, alias `silique`). Jeśli była — użyj **key upgrade** (Play przepakowuje
  z linią rotacji, więc istniejące instalacje zachowują ciągłość aktualizacji).
- **Desktop (macOS/Windows/Linux):** bez zmian; tożsamości desktopowe i kanały
  aktualizacji pozostają nietknięte.
- **Dane i protokół:** bez zmian — domeny AEAD `nova:1:*`, Keychain, GTK ID,
  bundle ID macOS i serwer zostają.

## Weryfikacja

```sh
keytool -list -v -keystore silique-release.jks -storepass <storePassword> \
  | grep -E "Alias name|Owner:|SHA256:"
# Alias name: silique
# Owner: CN=Silique, O=Silique, C=PL
# SHA256: D6:D2:85:CB:...:EA:9B
```

CI: `android-play.yml` ma zapięty nowy odcisk (`d6d285cb…`) i buduje AAB z
nowego sekretu; `tool/prepare_update.py` odrzuci APK podpisany innym
certyfikatem.

## Rollback

Rotacja tożsamości podpisu jest **nieodwracalna dla nowej linii wydań**: nie
wolno wracać do starego klucza (użytkownicy, którzy przeszli na 0.2.70, nie
dostaną aktualizacji podpisanej starym kluczem). Stary klucz trzymamy tylko do
weryfikacji archiwalnych paczek.
