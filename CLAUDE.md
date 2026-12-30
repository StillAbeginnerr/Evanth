# Jarvis project instructions

**Read [`docs/rules.md`](docs/rules.md) before changing anything. Every rule in it is mandatory.** If a rule blocks the
task, stop and ask; never work around it or edit the rules to make a change pass.

The rules most often broken:

- **Layout (S1–S3):** the Mac app lives in `mac/`, the iPhone app in `ios/`, web pages in `web/`, Markdown only in
  `docs/` (plus this file and `README.md`). Folders and doc names are lowercase kebab-case; Swift files are PascalCase.
- **Backend and UI apart (S5):** logic goes in `mac/sources/backend/<feature>/`, views in `mac/sources/ui/<area>/`.
  The backend never declares a view.
- **Small (C2):** no Swift file over 400 lines, no function over 80. Split a growing type into `Type+Job.swift` files.
- **Safety (C8, C9):** serious steps always go through `approve()`. Never rename Keychain services, data files,
  `UserDefaults` keys, bundle ids or the phone API.
- **Design (D1–D4):** calm, minimal and few words, with control and safety up front. Colours come from `Jv` only.
  Inspire, never copy: take a reference's mood, never its fonts, palette, structure, wording or signature devices.
- **Done (§ 6):** `npm run check` passes, `./mac/build.sh` builds, docs updated in the same commit.
