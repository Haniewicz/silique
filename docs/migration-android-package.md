# Android: nowy identyfikator pakietu `pl.silique.app` (2026-12-07)

Decyzja właściciela (2026-12-07, przy przygotowaniu publikacji w Google Play):
nazwa pakietu Androida zmienia się z historycznej `pl.novanotes.nova_notes`
(pozostałość po wcześniejszej nazwie produktu, obecna we wszystkich wydaniach
do 0.2.68+77) na `pl.silique.app`. Nazwa pakietu w Google Play jest trwała i
nie można jej zmienić po pierwszym uploadzie, dlatego została wybrana przed
publikacją, a nie po niej. `applicationId` jest teraz równy `namespace`.

W tym samym wydaniu z Androida zniknął wewnętrzny auto-aktualizator APK:
Android aktualizuje się **wyłącznie przez Google Play**. Na Androida nie ma
sekcji „Aktualizacje”, nie ma sprawdzania feedu, pobierania ani instalowania
paczki (usunięte uprawnienie `REQUEST_INSTALL_PACKAGES` i FileProvider).
Aktualizator desktopowy (macOS DMG/Sparkle, Windows EXE, Linux DEB/RPM) działa
bez zmian.

## Co to znaczy dla instalacji na Androidzie

To **nowa aplikacja** z punktu widzenia systemu:

- inny katalog danych (`/data/data/pl.silique.app/…` zamiast starego),
- inne wpisy Keystore (klucze są przypisane do UID aplikacji),
- inne instancje widgetów na pulpicie (stare przestają działać),
- brak aktualizacji w miejscu ze starej wersji i odwrotnie.

Danych starej instalacji **nie da się odczytać** z nowego pakietu. Klucze i
notatki zostają w starej aplikacji, dopóki użytkownik jej nie odinstaluje.

## Migracja pojedynczego urządzenia

Kolejność ma znaczenie — eksport/sync przed odinstalowaniem starej wersji:

1. W starej wersji (np. 0.2.68) upewnij się, że vault jest zsynchronizowany z
   serwerem **albo** wyeksportuj go do Markdown (Eksport vaulta; na Androidzie
   powstaje ZIP do udostępnienia).
2. Zainstaluj nową wersję (`pl.silique.app`) — z Google Play albo z APK na
   GitHubie.
3. Zaloguj się i pobierz vault z serwera; bez serwera użyj importu z eksportu.
4. Dodaj widgety jeszcze raz.
5. Dopiero teraz odinstaluj starą aplikację (jej dane i klucze znikną).

Jeśli stara instalacja ma dane bez kopii, nie odinstalowuj jej przed
wykonaniem kroku 1 — po usunięciu nie ma drogi odzyskania kluczy.

## Podpis i kanały aktualizacji

- Klucz podpisu się nie zmienia (certyfikat `2021902e…3467996e`, ten sam
  keystore i alias). W Google Play App Signing, przy tworzeniu aplikacji,
  wybierz użycie **istniejącego klucza** jako app signing key — wtedy podpisy
  APK z GitHuba i buildów z Play są zgodne, a przejście między kanałami nie
  wymaga odinstalowania.
- Play przyjmuje nowe aplikacje tylko jako AAB. `versionCode` pierwszego
  uploadu może być dowolny, ale kolejne muszą rosnąć (obecnie build 77).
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
