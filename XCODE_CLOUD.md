# Сборка через Xcode Cloud и TestFlight

Настройка делается один раз на Mac в Xcode 15 или новее (этому проекту нужен Xcode 16). Дальше каждый push в ветку
собирается на машинах Apple и приходит в TestFlight. Ключи и пароли в репозитории не нужны.

## Что должно быть в проекте (для любого приложения)
- Общая схема с Archive: `xcshareddata/xcschemes/*.xcscheme`.
- `CODE_SIGN_STYLE = Automatic`, `DEVELOPMENT_TEAM = ""`: команду подставляет `ci_post_clone.sh`.
- `INFOPLIST_KEY_ITSAppUsesNonExemptEncryption = NO`, если своего шифрования нет, иначе каждая сборка ждёт ответа.
- Папка `ci_scripts` рядом с `.xcodeproj`. Она общая, её можно копировать как есть:
  - `ci_post_clone.sh`: команда для подписи и пометка тестовой сборки;
  - `ci_pre_xcodebuild.sh`: ставит компилятор Metal, без него Xcode 26 и новее не соберёт `.metal`.
- По желанию `BuildFlavor.swift` с `isInternalTest = false`: во всех ветках, кроме `main`, скрипт включает его.
- Тесты не читают файлы по `#filePath`: на машине с тестами нет исходников.

Номер сборки ставит сам Xcode Cloud: 1, 2, 3 и дальше.

## Настройки workflow
| Поле | Значение |
|---|---|
| Environment | Xcode: Latest Release (загрузка принимает только Xcode 26 и новее) |
| Start Condition | Branch Changes, Custom Branches: `rebuild` |
| Action | Archive, iOS, схема `FurSim`, Deployment Preparation: TestFlight (Internal Testing Only) |
| Post-Action | TestFlight Internal Testing, своя группа тестировщиков |

Группу надо создать до Post-Action: App Store Connect > приложение > TestFlight > плюс рядом с Internal Testing.
Чтобы push не запускал сборку, добавьте `[ci skip]` в сообщение коммита.

## Релиз
Сборки Internal Testing Only нельзя отправить в App Store. Для релиза нужен второй workflow на ветку `main`
с TestFlight and App Store: в нём тестовая кнопка «Unlock for testing» выключена.

В подписке Apple Developer есть 25 часов сборки в месяц на всю команду.
