# Nagranie dla deklaracji usługi pierwszoplanowej `dataSync` (Play Console)

Play wymaga w **App content → Usługi działające na pierwszym planie** opisu
i **linku do wideo** demonstrującego użycie każdego zadeklarowanego typu.
Silique deklaruje `dataSync` (sync z serwerem użytkownika). Wideo ma być
krótkie (30–45 s), pokazywać **realną aplikację** i **realną usługę**:
uruchomienie synchronizacji przez użytkownika → stałe powiadomienie → przejście
aplikacji w tło → zakończenie synchronizacji i zniknięcie powiadomienia.

## Przygotowanie (przed nagraniem)

1. Telefon z Silique 0.2.70 (np. z Play → Testowanie wewnętrzne) i włączonymi
   powiadomieniami dla aplikacji; sync skonfigurowany (Konto i synchronizacja,
   serwer właściciela, konto zalogowane).
2. Utwórz **nowy vault `Demo Play`** i **wyłącz mu synchronizację** (przełącznik
   w Ustawienia → Konto i synchronizacja).
3. Przenieś `play-demo-vault.zip` na telefon, rozpakuj (np. do
   `Download/play-demo-vault`) i w aplikacji, w vaultcie `Demo Play`, wybierz
   **Import** wskaż folder `play-demo-vault` — zaimportują się 4 notatki i 6
   obrazów (~9 MB). Sprawdź, że obrazy się wyświetlają i że vault ma sync OFF.
4. Wyłącz DND, sprawdź, że masz sieć. Włącz nagrywanie ekranu (Quick Settings →
   Nagrywanie ekranu, 1080p, z mikrofonem).

Dlaczego vault z obrazami: pierwsza synchronizacja ~9 MB trwa na tyle długo,
że powiadomienie zdąży być widoczne po przejściu w tło. To dane generyczne —
nie pokazuj prywatnych notatek.

## Scenariusz (30–45 s)

| Czas | Co widać | Narracja (PL) / napisy (EN) |
| --- | --- | --- |
| 0:00–0:04 | Lista notatek `Demo Play` (4 notatki, w tym `Album — lato` z obrazami) | „To Silique — prywatne notatki. Dane zostają na telefonie." / "This is Silique, a private notes app." |
| 0:04–0:07 | Ustawienia → Konto i synchronizacja → wiersz `Demo Play`, przełącznik sync OFF | „Synchronizacja jest opcjonalna i wyłączona dla tego notatnika." / "Sync is optional and currently off for this notebook." |
| 0:07–0:11 | Włączasz synchronizację. Pojawia się powiadomienie „Synchronizacja Silique / Synchronizowanie…" | „Włączam synchronizację — startuje usługa pierwszoplanowa typu dataSync." / "I turn sync on; the dataSync foreground service starts." |
| 0:11–0:18 | Home (aplikacja w tle). Otwierasz panel powiadomień — widoczne stałe powiadomienie synchronizacji | „Aplikacja jest w tle, a synchronizacja trwa dalej — widać stałe powiadomienie." / "The app is in the background, sync continues, and the ongoing notification stays visible." |
| 0:18–0:30 | Czekasz na zakończenie; powiadomienie znika. Wracasz do aplikacji: status „Zsynchronizowano • E2EE" | „Po zakończeniu synchronizacji usługa się zatrzymuje i powiadomienie znika. Usługa działa tylko podczas synchronizacji uruchomionej przez użytkownika." / "When sync finishes the service stops and the notification disappears. The service only runs during a user-initiated sync." |
| 0:30–0:38 | (opcjonalnie) notatka z obrazem po sync; brak powiadomienia w spoczynku | „Bez aktywnej synchronizacji usługa nie działa i nie ma powiadomienia." / "No active sync, no service, no notification." |

Jeśli sync kończy się zbyt szybko, aby zobaczyć powiadomienie w tle: dodaj do
vaulta jeszcze kilka dużych, generycznych zdjęć (import ponownie), albo
nagrywaj w słabszym zasięgu sieci (nie ustawiaj trybu samolotowego).

## Po nagraniu

1. Przytnij do 30–45 s, dodaj napisy EN (i PL), bez danych osobowych.
2. Wgraj jako **YouTube unlisted** (albo Google Drive „każdy z linkiem") i
   skopiuj link — wideo musi być dostępne dla recenzentów bez logowania.
3. Play Console → **Monitoruj i ulepszaj → App content → Usługi działające na
   pierwszym planie** → typ `dataSync` → opis + link do wideo + odpowiedzi
   o opóźnieniu/przerwaniu (treść w `deliverables/play-fgs-declaration.txt`).

## Co widać w kodzie (do obrony deklaracji)

- `AndroidManifest.xml`: `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_DATA_SYNC`,
  `<service android:name="pl.silique.app.SiliqueSyncService"
  android:foregroundServiceType="dataSync" />`.
- `lib/services/notebook.dart`: `withBackgroundTask(...)` owija wyłącznie
  operację `sync` (start przed krokiem, stop w `finally`).
- `SiliqueSyncService.kt`: `startForeground(...)` z typem `dataSync` i stałym
  powiadomieniem; usługa nie wykonuje pracy sieciowej ani nie działa okresowo.
- Po zakończeniu/błędzie/anulowaniu sync `finally` woła `stop()` — usługa i
  powiadomienie znikają.

## Ograniczenie środowiska AiBrain

Na AiBrain nie ma podłączonego telefonu (`adb devices` puste), `/dev/kvm` ani
emulatora, więc nagrania nie da się tu zarejestrować uczciwie. Opcje:
- nagrywasz na telefonie wg powyższego scenariusza (najprościej), albo
- włączasz **bezprzewodowe debugowanie** na telefonie (Ustawienia dewelopera →
  Debugowanie bezprzewodowe; podaj mi IP:port i kod parowania) — wtedy mogę
  uruchomić/zatrzymać `adb shell screenrecord` z AiBrain i ściągnąć MP4; Ty
  wykonujesz gesty na telefonie.
