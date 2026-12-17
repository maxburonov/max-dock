# Max Dock 1.0

Apple Silicon Mac uchun bitta yengil menyu-panel ilovasi. Faqat kerakli, har kuni ishlatiladigan narsalar:

| Modul | Nima qiladi | Tugma |
|---|---|---|
| Bufer tarixi | Nusxalangan matn, havola, rasmlarni eslab qoladi | ⌘⇧C nusxalash · ⌘⇧V tarix · ⌘⌥⇧V formatsiz |
| Max Finder | Ikki panelli fayl menejeri, tez qidiruv, Telegramga yuborish (⌘⇧T), AirDrop, fleshka yordamchisi | ⌃⌥E |
| Ishga tushirgich | Ilova, fayl, hisob-kitob, valyuta | ⌥Space |
| Oyna joylash | Yarim / chorak / uchdan bir, chetga sudrash | ⌃⌥ ← → ↑ ↓ ↩ … |
| Alt-Tab | Barcha oynalar rasm bilan | ⌥Tab |
| Dock ko'rinishlari | Belgiga sichqoncha — oynalar | — |
| Audio | Chiqish/kirish qurilmasi, sample rate, mikrofon | ⌘⇧M |
| Uyg'oq rejim | Render tugaguncha Mac uxlamaydi | menyu |
| Konvertor | Audio, video, rasm | ⌘⇧K · Finder → Xizmatlar |
| Tartib | Yuklanmalar va Ish stolidagi *tinch yotgan* fayllar o'z papkasiga (ochiq fayl hech qachon ko'chmaydi) | menyu |
| Max Ovoz | Ovozni matnga — oflayn (tinyasr), istalgan dasturda, o'z tugmangiz bilan (Fn, ⌥, Caps Lock ham bo'ladi) | ⌥ (o'ng) ushlab |

Barcha tugmalar sozlamalarda o'zgaradi. Til: o'zbek (yangi lotin), ingliz, rus. Max Dock Dock'da hech qachon ko'rinmaydi — faqat menyu panelida.

## Ruxsatlar
- **Accessibility** — tugmalar dvigateli (CGEvent tap), joylash, oyna joylash, Alt-Tab, Dock ko'rinishlari, Max Ovoz matn kiritishi.
- **Screen Recording** — Alt-Tab va Dock'dagi oyna rasmlari.
- **Mikrofon** — Max Ovoz.

## Yig'ish
```sh
zsh build.sh            # build/Max Dock.app va build/MaxDock-<versiya>.dmg
```
Max Ovoz uchun Rust kerak (`cargo`): build.sh tinyasr'ni `Vendor/tinyasr` ga yig'adi. GitHub Actions har `main` push'ida DMG'ni Releases'ga joylaydi; ilova o'zi yangilanadi.

## Litsenziya
Max Ovoz [tinyasr](https://github.com/dkaraush/tinyasr) (GPL-3.0-or-later) asosida; shu sababli Max Dock ham GPL-3.0 ostida, manba ochiq.
