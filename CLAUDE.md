# Правила работы в этом репозитории

Здесь работают Claude Code на Mac владельца и Claude в приложении. Правила одни для обоих. Отвечать по-русски,
код, комментарии и коммиты на английском. Репозиторий публичный: никаких ключей, паролей, Team ID и личных данных.

## Работа с Git
1. Перед работой: `git switch main && git pull --ff-only`. Посмотреть `git log -5` и чужие открытые ветки (`git branch -r`).
2. Каждая задача в своей короткой ветке от `main`: `cc/<тема>` для Claude Code, `duet/<тема>` для Claude в приложении.
   Одна ветка живёт день или два. Прямо в `main` не пушить.
3. Перед возвратом: `git fetch && git rebase origin/main`, затем сборка и тесты.
4. Возврат в `main`: `git switch main && git pull --ff-only && git merge --no-ff <ветка> && git push`, потом удалить ветку.
   Если `main` ушёл вперёд, повторить шаг 3. Force-push в `main` запрещён.
5. Чужую ветку не менять. Если обе стороны правят одно и то же, первой сливается та, что готова, вторая делает rebase.
6. Не коммитить: выбранную Team в `project.pbxproj`, `xcuserdata`, `BuildFlavor.isInternalTest = true`.
   Если Team попала в изменения: `git diff FurSim.xcodeproj` и убрать эти строки.

## Сборка и проверка
| Что | Когда |
|---|---|
| Xcode на Mac, Cmd+R | быстрая проверка своей ветки на iPhone |
| GitHub Actions, `tests.yml` | каждый push в любую ветку, бесплатно. Если у GitHub нет свободного Mac, запуск отменяется через 15 минут: это не ошибка кода |
| Xcode Cloud и TestFlight | каждое слияние в `main`. 25 часов в месяц, поэтому сливать законченное, а не каждый шаг |

Слияние, где изменилась только документация, делать с `[ci skip]` в сообщении последнего коммита.

На этом Mac Xcode 16.2, в облаке новее. Код должен собираться в обоих: API из iOS 26 и новее только вместе с
`#if compiler(>=6.2)` и `if #available`. `objectVersion` проекта не поднимать выше 77.

Из терминала на Mac:
```
xcodebuild build -project FurSim.xcodeproj -scheme FurSim -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO
xcodebuild test -project FurSim.xcodeproj -scheme FurSim -destination "id=$(bash ci/pick-simulator.sh)" CODE_SIGNING_ALLOWED=NO
```

### Запуск на iPhone из Xcode
iPhone кабелем к Mac, на телефоне «Доверять» и Настройки > Конфиденциальность и безопасность > Режим разработчика.
В Xcode один раз выбрать Team в Signing & Capabilities, вверху выбрать iPhone, Cmd+R. Если Xcode 16.2 не
поддерживает iOS этого iPhone, проверять через TestFlight.

### Если сборка упала
- Прошла или нет: `gh api repos/ponetskiyaroslav-prog/for-duet/commits/main/check-runs --jq '.check_runs[]|[.app.slug,.name,.conclusion,.output.title]'`.
- Xcode Cloud, полный текст: Xcode > Report navigator > Cloud > сборка > Logs, или App Store Connect > приложение > Xcode Cloud.
- GitHub Actions: ветка `ci-tests`, файлы `result.txt`, `summary.txt`, `release-summary.txt`.
- Чинить причину, а не отключать тест. Исправление идёт той же дорогой: ветка, проверка, `main`.
- Пока `main` не собирается, новые функции в него не сливать.

Настройка Xcode Cloud и перенос в новое приложение: `XCODE_CLOUD.md`.

## Это приложение: Fur & Purr (FurSim)
iPhone, iOS 17+, SwiftUI и Metal, рынок США, все тексты в приложении на английском. Подробнее: `README.md`,
выпуск: `APP_STORE.md`.

- **MVVM.** `Views` знает только свою `ViewModel`. `ViewModels` держат состояние экрана и зовут `Services`. `Models` без UI.
  Навигация через `AppRouter`, сервисы создаёт `AppModel`. Новый экран: файл в `Views`, файл в `ViewModels`.
- Папки синхронизированы с Xcode: новый файл в `FurSim/` попадает в сборку сам, `project.pbxproj` править не надо.
- **Ощущение шерсти не менять без прямой просьбы владельца.** Константы `furSimulate` в `FurShaders.metal` взяты из первой сборки.
  `calm` и `random2` держат волосы спокойными, их проверяет `testFurComesToRestAfterAStroke`.
- Id подписок одинаковы в `SubscriptionService.swift`, `Config/Products.storekit` и App Store Connect.
- Зависимостей нет. Новую добавлять только с согласия владельца.
- Прежняя версия: ветка `before-rebuild`, её не трогать. Ветка `rebuild` уже слита в `main`, в ней не работать.
