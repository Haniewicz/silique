# Android: nowy identyfikator pakietu `pl.silique.app` (2026-12-07)

Decyzja właściciela (2026-12-07, przy przygotowaniu publikacji w Google Play):
nazwa pakietu Androida zmienia się z historycznej `pl.novanotes.nova_notes`
(pozostałość po wcześniejszej nazwie produktu, obecna we wszystkich wydaniach
do 0.2.68+77) na `pl.silique.app`. Nazwa pakietu w Google Play jest trwała i
nie można jej zmienić po pierwszym uploadzie, dlatego została wybrana przed
publikacją, a nie po niej. `applicationId` jest teraz równy `namespace`.

Razem z tą zmianą (w pierwszym wydaniu pod nowym id) z Androida zniknął
wewnętrzny auto-aktualizator APK:
Android aktualizuje się **wyłącznie przez Google Play**. Na Androida nie ma
sekcji „Aktualizacje”, nie ma sprawdzania feedu, pobierania ani instalowania
paczki (usunięte uprawnienie `REQUEST_INSTALL_PACKAGES` i FileProvider).
Aktualizator desktopowy (macOS DMG/Sparkle, Windows EXE, Linux DEB/RPM) działa
bez zmian.

## Jeśli widzisz „Nie udało się przygotować aktualizacji"

To oczekiwany skutek zmiany pakietu, nie błąd zapisu notatek. Wbudowany
auto-aktualizator w 0.2.68+77 (i starszych) wymaga APK o **tej samej nazwie
pakietu** co zainstalowana aplikacja (`update.packageName == activity.packageName`
w `SiliqueUpdates.kt`). Wersja 0.2.69 ma już `pl.silique.app`, a telefon ma
`pl.novanotes.nova_notes`, więc instalacja jest odrzucana, a klient pokazuje
ogólny komunikat o przygotowaniu aktualizacji. Ten sam błąd wystąpi przy każdej
próbie „Zainstaluj aktualizację" ze starej wersji.

Rozwiązanie: **ręczna migracja** (nowa aplikacja instaluje się obok starej):

1. W starej wersji zabezpiecz dane: eksport vaulta (ZIP) i/lub upewnij się, że
   wszystko jest zsynchronizowane z serwerem. Nie odinstalowuj starej aplikacji
   przed tym krokiem.
2. Pobierz `Silique-0.2.69.apk` z
   <https://github.com/Haniewicz/silique-releases/releases/tag/v0.2.69>
   (SHA-256: `2e27cf79f6533229760c3e5c646ec9317f3af1160cd2e83f57bafcedfee06a91`)
   i zainstaluj — powstanie osobna aplikacja `pl.silique.app`.
3. Otwórz nową wersję: zaloguj się i pobierz vault z serwera albo zaimportuj
   rozpakowany folder z eksportu (import przyjmuje folder, nie ZIP).
4. Sprawdź notatki, dodaj widgety od nowa, dopiero potem odinstaluj starą wersję.
5. Od 0.2.69 Android aktualizuje się **tylko przez Google Play** (auto-aktualizatora
   już nie ma); do czasu publikacji w Play kolejne wersje instaluj ręcznie z APK.

## Co to znaczy dla instalacji na Androidzie

To **nowa aplikacja** z punktu widzenia systemu:

- inny katalog danych (`/data/data/pl.silique.app/…` zamiast starego),
- inne wpisy Keystore (klucze są przypisane do UID aplikacji),
- osobne instancje widgetów na pulpicie (stare działają do odinstalowania
  starej aplikacji; do nowej dodajesz własne),
- brak aktualizacji w miejscu ze starej wersji i odwrotnie.

Danych starej instalacji **nie da się odczytać** z nowego pakietu. Klucze i
notatki zostają w starej aplikacji, dopóki użytkownik jej nie odinstaluje.

## Migracja pojedynczego urządzenia

Kolejność ma znaczenie — eksport/sync przed odinstalowaniem starej wersji:

1. W starej wersji (np. 0.2.68) upewnij się, że vault jest zsynchronizowany z
   serwerem **albo** wyeksportuj go do Markdown (Eksport vaulta; na Androidzie
   powstaje ZIP do udostępnienia). Import na Androidzie przyjmuje drzewo
   folderów, nie ZIP, więc rozpakuj archiwum **przed** importem (np. w Plikach).
2. Zainstaluj nową wersję (`pl.silique.app`) — z Google Play albo z APK na
   GitHubie.
3. Zaloguj się i pobierz vault z serwera; bez serwera zaimportuj rozpakowany
   folder z eksportu (Import na Androidzie wybiera folder przez systemowy
   selektor). Alternatywa: wyeksportuj vault na desktopie do katalogu i przenieś
   ten katalog na telefon.
4. Dodaj widgety jeszcze raz.
5. Dopiero teraz odinstaluj starą aplikację (jej dane i klucze znikną).

Jeśli stara instalacja ma dane bez kopii, nie odinstalowuj jej przed
wykonaniem kroku 1 — po usunięciu nie ma drogi odzyskania kluczy.

## Podpis i kanały aktualizacji

- **Podpis: rotacja 2026-12-11 (0.2.70).** Obowiązuje nowy klucz CN=Silique,
  certyfikat `d6d285cb…18ea9b`, alias `silique`. Poprzedni klucz
  (`2021902e…996e`, CN=Nova Notes) podpisywał wydania do 0.2.69; instalacje
  z nim **nie zaktualizują się** nowym pakietem — trzeba eksportu/syncu i świeżej
  instalacji. Szczegóły i kolejność: [signing-identity-rotation](signing-identity-rotation-2026-12-11.md).
  W Play App Signing użyj nowego keystore jako app signing key (PEPK, alias
  `silique`); jeśli aplikacja była już enrollmentowana starym kluczem, użyj
  **key upgrade** (zachowuje aktualizacje istniejących instalacji).
- Play przyjmuje nowe aplikacje tylko jako AAB. `versionCode` to dodatnia
  liczba całkowita ≤ 2 100 000 000, unikalna w obrębie aplikacji i rosnąca w
  kolejnych uploadach (obecnie build 77, więc następny musi być 78+).
- APK z GitHuba pozostaje kanałem sideload: nie aktualizuje się sam i nie jest
  aktualizowany przez Play dla użytkowników, którzy zainstalowali go ręcznie.
  Instalowanie nowszych APK nad starą instalacją tego samego pakietu nadal
  działa, o ile podpis się zgadza.

## Czego ta zmiana nie dotyczy

- tożsamości desktopowe: bundle ID macOS, wpis Keychain, GTK `APPLICATION_ID`
  i katalog danych Linuksa, alias i certyfikat podpisu Androida, historyczne
  domeny AEAD v1 i discovery `/.well-known/…` — wszystkie pozostają bez zmian
  (identyfikatory trwałości danych, nie marka). Pełna lista: [rebrand.md](rebrand.md).
- Serwer, protokół synchronizacji, kryptografia i formaty plików — bez zmian.
