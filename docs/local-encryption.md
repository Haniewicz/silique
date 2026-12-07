# Lokalne szyfrowanie notatek (2026-12-07)

Zmiana na polecenie właściciela przed publikacją w Google Play: każda notatka ma
być szyfrowana na urządzeniu. Wcześniejszy stan: jawne dokumenty w SQLite i jawna
kopia `markdown/<vaultId>/<noteId>.md` dla notatników bez hasła; szyfrowane
lokalnie były tylko notatniki z hasłem, notatki ukryte i obrazy.

## Model po zmianie

- Każdy dokument notatki jest pieczętowany kluczem notatnika (AEAD,
  AAD `silique:2:local-note:<vaultId>:<noteId>`), także w notatniku
  automatycznie odblokowywanym.
- Klucz notatnika jest opakowany kluczem urządzenia (`localKey`) w systemowym
  magazynie kluczy; notatnik z dodatkowym hasłem wymaga hasła po restarcie,
  pozostałe odblokowują się automatycznie.
- Rewizje synchronizacji były i są pieczętowane niezależnie (E2EE); protokół,
  serwer i format rewizji bez zmian.
- Notatki ukryte i obrazy zachowują dotychczasowe, osobne szyfrowanie.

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
