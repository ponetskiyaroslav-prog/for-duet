# Fur & Purr (FurSim)

ASMR-приложение для iPhone: шерсть кота, где каждый волос двигается под пальцем, мурчание со звуком и вибрацией,
привязанность к коту и главная фишка — шерсть своего кота по фото. Подписка Premium через StoreKit 2.

Правила работы для Claude Code и Claude в приложении: `CLAUDE.md`.

## Запуск
Xcode 16 или новее: открыть `FurSim.xcodeproj`, выбрать Team, запустить на iPhone с iOS 17+.
Покупки при запуске из Xcode уже работают в тестовом режиме (`Config/Products.storekit` подключён к схеме).
Папки в проекте синхронизированы с диском: новый файл в `FurSim/` попадает в сборку сам.

## Устройство (MVVM)
```
FurSim/
  App/        AppModel (создаёт сервисы и вью-модели), AppRouter (что открыто), AppLinks, LaunchOptions
  Models/     кот, привязанность, настроение, шерсть, настройки — чистая логика без UI
  Services/
    Fur/          рендер и физика на Metal: FurRenderer, FurShaders.metal, FurGeometry, CoatPainter, DensityGovernor
    Sound/        SoundEngine, SoundSynth (звук считается, аудиофайлов нет), PurrHaptics
    PhotoCoat/    PhotoCoatMaker: Vision находит кота, кусок шерсти становится текстурой
    Store/        SubscriptionService (StoreKit 2)
    Storage/      CatStore, SettingsStore, CoatGallery
  ViewModels/  по одной на экран
  Views/       SwiftUI; шерсть живёт под всеми экранами
  Design/      цвета, кнопки, общие элементы
FurSimTests/   логика, хранение, звук, шейдер, фото, покупки
Config/        Products.storekit
ci_scripts/    скрипты Xcode Cloud, подходят и для других приложений
ci/            скрипты для скриншотов и видео
```
View знает только свою ViewModel. Рендер не знает про котов и экраны: получает `FurLook` и окрас, отдаёт `FurFrame`.

## Шерсть
Ощущение под пальцем задают константы в `furSimulate` (FurShaders.metal), они из первой сборки.
Два места там важны для плавности: `calm` не даёт волосам биться после поглаживания, `random2` даёт каждому волосу
свою случайность. Тест `testFurComesToRestAfterAStroke` гоняет настоящий шейдер и следит, чтобы это не сломалось.

## CI
- Xcode Cloud и TestFlight: `XCODE_CLOUD.md`, скрипты в `ci_scripts/`.
- `tests.yml`: автотесты в симуляторе и Release-сборка для iPhone в каждой ветке, логи в ветке `ci-tests`.
- `pictures.yml`: скриншоты всех экранов (`ci-screenshots`, `ci-screenshots-small`) и видео шерсти (`ci-videos`).

Прежняя версия приложения лежит в ветке `before-rebuild`. Что сделать в App Store Connect: `APP_STORE.md`.
