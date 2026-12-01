# Max Dock

Apple Silicon Mac uchun bitta yengil menyu-panel ilovasida 14 ta qulaylik:

| Funksiya | Tugma |
|---|---|
| Tezkor ishga tushirgich (ilova, fayl, hisob, valyuta) | ⌥Space |
| Bufer tarixi | ⌘⇧C nusxalash · ⌘⇧V tarix · ⌘⌥⇧V formatsiz |
| Matn shablonlari | `;tel` → to'liq matn |
| Ilovaga tugma | o'zingiz belgilaysiz |
| Oyna joylash | ⌃⌥ ← → ↑ ↓ ↩ C U I J K D F G ⌫ · chetga sudrash |
| Alt-Tab | ⌥Tab |
| Dock ko'rinishlari | belgiga sichqoncha |
| Ekrandan matn (OCR) | ⌘⇧2 |
| Tarjima | ⌃⌥T |
| Audio qurilma va sample rate | menyu paneli |
| Mikrofonni o'chirish | ⌘⇧M |
| Uyg'oq rejim | menyu paneli |
| Ish rejimlari (Studio …) | menyu paneli |
| Konvertor | ⌘⇧K · Finder → Xizmatlar |
| Yuklanmalarni tartiblash | avtomatik |
| Rang olish | ⌘⇧X |

Barcha tugmalarni sozlamalarda o'zgartirish mumkin. Til: o'zbek, ingliz, rus.

## Ruxsatlar
- **Accessibility** — joylash, oyna joylash, Alt-Tab, Dock ko'rinishlari, shablonlar, tarjima.
- **Screen Recording** — oyna rasmlari va OCR.

## Yig'ish
```sh
zsh build.sh            # build/Max Dock.app va build/MaxDock-<versiya>.dmg
```
GitHub Actions har `main` push'ida DMG'ni Releases'ga joylaydi; ilova o'zi yangilanadi.
