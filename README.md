# Fur & Purr (FurSim)

ASMR-приложение для iOS: реалистичная шерсть кота на Metal, мурчание, привязанность к коту
и главная фишка — шерсть своего кота по фото. Подписка Premium через StoreKit 2.

## Архитектура (MVVM)
```
FurSim/
  App/          FurSimApp, RootView, AppModel (сборка зависимостей, роутер шитов, настройки)
  Models/       FurTool, CoatPreset/CoatSource, CatProfile, CatLibrary, CatMood, AppSettings, FurQuality
  Services/
    Rendering/      FurRenderer (Metal, физика шерсти на GPU), FurShaders.metal, ShaderTypes.h
    Audio/          SoundscapeEngine (процедурное мурчание, звук шерсти, вибрация)
    Store/          SubscriptionService (StoreKit 2)
    Persistence/    CatStore, SettingsStore
    CoatExtraction/ CoatExtractor (Vision: находит кота, вырезает, делает текстуру шерсти)
  ViewModels/   Petting, Cats, NewCat, Paywall, Settings, Onboarding
  Views/        Petting, Cats, Paywall, Settings, Onboarding, Components
  Resources/    Assets, PrivacyInfo.xcprivacy, Products.storekit
```
View знает только свою ViewModel. ViewModel работает с моделями и сервисами. Рендерер не знает про UI:
получает `FurRenderParameters`, отдаёт `FurFrameStats` (касания, скорость, направление по шерсти).

## Запуск
Открыть `FurSim.xcodeproj` в Xcode 16+, выбрать Team, запустить на iPhone (iOS 17+).
Покупки локально: Scheme > Run > Options > StoreKit Configuration = Products.storekit.

## CI
`.github/workflows/screenshots.yml`: сборка для симулятора на macOS-раннере и скриншоты основных экранов.
Скриншоты и build.log кладутся в ветку `ci-screenshots`.

Что сделать в App Store Connect — в `APP_STORE.md`.
