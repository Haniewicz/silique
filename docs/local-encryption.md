# Lokalne szyfrowanie notatek (2026-12-07)

Zmiana na polecenie właściciela przed publikacją w Google Play: każda notatka ma
być szyfrowana na urządzeniu. Wcześniejszy stan: jawne dokumenty w SQLite i jawna
kopia `markdown/<vaultId>/<noteId>.md` dla notatników bez hasła; szyfrowane
lokalnie były tylko notatniki z hasłem, notatki ukryte i obrazy.

## Model po zmianie

- Każdy dokument notatki jest pieczętowany kluczem notatnika (AEAD,
  AAD `silique:2:local-note:<vaultId>:<noteId>`), także w notatniku
  automatycznie odblokowywanym.
- Klucz notatnika jest opakowany kluczem instalacji (`localKey`). Gdzie leży ten
  klucz, zależy od trybu poświadczeń: systemowy magazyn kluczy (Android Keystore,
  macOS Keychain, Windows DPAPI, Linux Secret Service) albo — w trybie `local`
  i w starszych instalacjach po odmowie migracji — prywatny plik JSON aplikacji
  (słabsza ochrona, nadal sandbox). Notatnik z dodatkowym hasłem wyprowadza klucz
  z hasła (Argon2id, 64 MiB/3 iteracje), nie zapisując go na dysku.
- Rewizje synchronizacji były i są pieczętowane niezależnie (E2EE); protokół,
  serwer i format rewizji bez zmian.
- Obrazy (manifest i chunki) są pieczętowane tym samym kluczem notatnika co
  notatki; osobna warstwa hasłowa dotyczy wyłącznie notatek ukrytych.

## Migracja istniejących danych

- Przy pierwszym odblokowaniu notatnika jawne dokumenty (starsi klienci) są
  rozpoznawane po zawartości, pieczętowane i zapisywane z powrotem — bez zmiany
  treści i bez utraty danych.
- Przy starcie aplikacja usuwa całe drzewo `markdown/` (stare, jawne kopie
  lustrzane). Katalog jest wewnętrzny dla aplikacji; nie zawiera niczego, czego
  nie ma w bazie.
- Nowe zapisy nie tworzą już żadnych plików `.md`; usunięto z kontraktu pamięci
  operację `mirror` oraz pole `mirrorWarning`.
- Eksport całego notatnika do Markdown pozostaje jawny **na żądanie użytkownika**
  (to funkcja eksportu, nie kopia robocza).

## Czego to nie obejmuje

- Jawnego Markdown z eksportu/udostępnienia — to funkcja inicjowana przez
  użytkownika, tworząca kopię poza modelem szyfrowania.

- Nazwa notatnika (wyświetlana) i ustawienia interfejsu (skróty, motyw) mogą
  być zapisane lokalnie jawnie — nie są treścią notatek.
- Kopia zapasowa systemu (Android backup) nie jest kontrolowana przez aplikację;
  użytkownik decyduje o backupie urządzenia.
- Serwer użytkownika widzi zaszyfrowane rewizje i techniczne metadane
  (identyfikatory, czasy, rozmiary).

## Bramki

`flutter analyze` czysty; pełna suita 1397 pass / 46 skip / 0 fail; nowe testy
`test/local_encryption_test.dart` (pieczętowanie dokumentu, migracja jawnego
dokumentu, usunięcie starych kopii). Dokumentacja użytkownika: polityka
prywatności v1.3 i listingi PL/EN.
