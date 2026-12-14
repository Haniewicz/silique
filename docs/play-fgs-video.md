# Nagranie dla deklaracji usługi pierwszoplanowej `dataSync` (Play Console)

Materiał gotowy: `deliverables/Silique-FGS-demo.mp4` (60 s, 720×1600, H.264,
napisy EN wtopione; `deliverables/silique-fgs-demo.srt` do YouTube).

## Co REALNIE pokazuje nagranie (0.2.70, sprawdzone w emulatorze)

W kodzie 0.2.70 usługa `SiliqueSyncService` (`dataSync`) startuje **tylko dla
operacji z dziennika** (`_journaled` w `lib/services/notebook.dart`):

- **Wyślij oczekujące zmiany** (`forceFlushPending`),
- **Wymuś pełne ściągnięcie** (`forceFullPull`),
- **Ustaw to urządzenie jako źródło prawdy** (`resetToLocalSourceOfTruth`),
- **Dokończ operację** (wznowienie przerwanej operacji z dziennika).

**Zwykła synchronizacja (`sync()` → `_operation(_sync)`) NIE startuje usługi
pierwszoplanowej.** Wcześniejszy opis („FGS podczas każdej synchronizacji”) był
nieaktualny — deklaracja Play musi opisywać faktyczne użycie: długie,
uruchamiane przez użytkownika operacje synchronizacji/naprawy.

Nagranie pokazuje:

| Czas | Co widać |
| --- | --- |
| 0:00–0:03 | `Status synchronizacji` notatnika Demo Play: „Oczekujące zmiany: 2" |
| 0:03–0:09 | tap „Wyślij oczekujące zmiany" → spinner operacji, ikona synchronizacji w pasku stanu |
| 0:09–0:13 | Home — aplikacja w tle |
| 0:13–0:57 | panel powiadomień: stałe „Synchronizacja Silique / Synchronizowanie…" (sekcja Silent) |
| 0:57–1:00 | po zakończeniu: „No notifications" (usługa i powiadomienie zniknęły) |

Ostatnie 3 s to prawdziwy zrzut panelu powiadomień z tej samej sesji, zrobiony
po zakończeniu synchronizacji (screenrecord pod emulatorem bez KVM gubił klatki
po ~57 s).

## Jak materiał powstał (powtórzenie)

1. Emulator Android 14 (x86_64) w workspace, TCG (`ANDROID_I_WANT_MY_TCG=yes`),
   `-no-window -gpu swiftshader_indirect -accel off`; AVD 720×1600.
2. Lokalny `silique-server-public` na `127.0.0.1:8791` + wolny proxy TCP
   `127.0.0.1:8792` (limit pasma/delay) — aplikacja łączy się z
   `http://localhost:8792` przez `adb reverse` (dozwolone jako localhost;
   `10.0.2.2` odrzuca walidacja HTTPS).
3. Konto demo, vault `Demo Play`, import 4 notatek + 6 obrazów (~9 MB) i drugi
   zestaw 2 notatek + 6 obrazów; po odcięciu `adb reverse` import tworzy
   oczekujące zmiany (auto-sync nie może ich wysłać).
4. Nagranie: `adb shell screenrecord --size 720x1600 --bit-rate 4M`, w trakcie
   przywrócony `adb reverse`, tap „Wyślij oczekujące zmiany", Home, panel
   powiadomień; po zakończeniu zrzut „No notifications".
5. Montaż: przycięcie do 57 s, CFR 30 fps, napisy ASS (DejaVu Sans), 3-sekundowa
   końcówka ze zrzutu; `ffmpeg` statyczny w `.tools/ffmpeg-static`.

## Do Play Console

Play Console → Monitoruj i ulepszaj → App content → **Usługi działające na
pierwszym planie** → typ `dataSync`:
- opis: zob. `deliverables/play-fgs-declaration.txt` (zaktualizowany),
- link do wideo: wgraj mp4 jako **YouTube unlisted** (albo Drive „każdy z
  linkiem") i wklej link; napisy EN można dodać z pliku SRT.

## Uwagi

- Emulator = prawdziwe działanie aplikacji i usługi Androida, ale nagranie nie
  ma dźwięku i ma niską płynność (brak KVM).
- Status bar pokazuje ikonę samolotu, bo transport do serwera szedł przez
  `adb reverse` (localhost), a nie przez sieć komórkową.
- Jeśli wolisz nagranie z prawdziwego telefonu — scenariusz można odtworzyć
  analogicznie (import demo, wyłącz transport, „Wyślij oczekujące zmiany").
