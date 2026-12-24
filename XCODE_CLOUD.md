# Сборка через Xcode Cloud и TestFlight

Каждое слияние в `main` собирается на машинах Apple и приходит в TestFlight. Настройка делается один раз на Mac
в Xcode 15 или новее (этому проекту нужен Xcode 16). Ключи и пароли в репозитории не нужны.

## Почему сборку запускает только `main`
В подписку Apple Developer входит 25 часов сборки в месяц на всю команду. Работа идёт в коротких ветках, они
Xcode Cloud не запускают. Одно слияние в `main` = одна сборка. Если новое слияние пришло раньше, чем закончилась
сборка, старая отменяется сама (Auto-cancel Builds). Коммит с `[ci skip]` в сообщении сборку не запускает:
так сливаются правки документации.

## Разовая настройка
1. Xcode > Settings > Accounts: добавить Apple Account с подпиской Developer.
2. Проект > Signing & Capabilities > Team. Изменение в `project.pbxproj` не коммитить: команду подставляет скрипт.
3. Report navigator > Cloud > Get Started, выбрать приложение, Next.
4. Edit Workflow. Archive > Deployment Preparation: TestFlight (Internal Testing Only). Остальное уже верно:
   ветка `main`, Xcode: Latest Release (загрузка принимает только Xcode 26 и новее).
   Имя workflow должно начинаться с `Default` или `TestFlight`, по нему скрипт узнаёт тестовую сборку.
5. Grant Access: войти в GitHub под аккаунтом с правами администратора репозитория (для личного репозитория это
   его владелец, соавтора недостаточно) и дать доступ только к этому репозиторию.
6. Создать запись приложения в App Store Connect, если её ещё нет, и нажать Start Build с веткой `main`.
7. App Store Connect > приложение > TestFlight > плюс у Internal Testing: создать группу, добавить себя.
   Затем Xcode Cloud > Manage Workflows > workflow > Post-Actions > TestFlight Internal Testing, выбрать группу.

## Что нужно в проекте нового приложения
- Общая схема с Archive: `xcshareddata/xcschemes/*.xcscheme`.
- `CODE_SIGN_STYLE = Automatic`, `DEVELOPMENT_TEAM = ""`.
- `INFOPLIST_KEY_ITSAppUsesNonExemptEncryption = NO`, если своего шифрования нет, иначе каждая сборка ждёт ответа.
- Папка `ci_scripts` рядом с `.xcodeproj`, копируется как есть:
  - `ci_post_clone.sh`: команда для подписи и пометка тестовой сборки;
  - `ci_pre_xcodebuild.sh`: ставит компилятор Metal, без него Xcode 26 и новее не соберёт `.metal`.
- По желанию `BuildFlavor.swift` с `isInternalTest = false`: в тестовых сборках скрипт включает его.
- Тесты не читают файлы по `#filePath`: на машине с тестами нет исходников.
- `CLAUDE.md`: общие части взять отсюда, раздел про приложение написать заново.

Номер сборки ставит сам Xcode Cloud: 1, 2, 3 и дальше.

## Релиз
Сборки Internal Testing Only нельзя отправить в App Store. Для релиза нужен второй workflow с именем `App Store`,
с ручным запуском (Manual Start) и TestFlight and App Store. В нём нет тестовой кнопки «Unlock for testing».
