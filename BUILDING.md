# Сборка CSQTTR

В `Backend/` находятся Rust-клиент, сервер, iOS-библиотека, общие исходники и
скрипт дополнительного сервера. `Frontend/` содержит Gradle-проект Android.
Gooby уже включён в [исходники ядра](Backend/rust-client/vendor/gooby).
Сведения о версии и стратегии есть в [UPSTREAM.txt](Backend/rust-client/vendor/gooby/UPSTREAM.txt)
и [GOOBY.txt](Backend/rust-client/GOOBY.txt).

## Linux и Windows

Запускайте команды из корня репозитория. Нужен Python 3.11 или новее. В Linux
используйте `python3 build.py`, в Windows — `py -3 build.py`. Скрипт Windows
запускает сборку внутри WSL 2. Если дистрибутива WSL 2 ещё нет, установите его
командой `wsl --install` по [инструкции Microsoft](https://learn.microsoft.com/windows/wsl/install).
JDK, Android SDK/NDK и Rust для Windows-сборки устанавливаются внутри WSL 2.

| Цель | Результат |
| --- | --- |
| `android` | APK в `Output/android/debug/` или `Output/android/release/`, нативные библиотеки в `Output/android-core/` |
| `android-core` | Только нативные библиотеки Android в `Output/android-core/` |
| `client` | Rust CLI для хоста в `Output/client/<target>/` |
| `server` | Сервер для Linux-хоста в `Output/server/<target>/` |
| `server-cores` | Три серверных бинарника musl в `Output/server-cores/` |
| `ios` | Статические библиотеки для устройства и симуляторов, в `Output/ios/<target>/` на macOS с Xcode |
| `ios-check` | Проверка компиляции iOS-библиотеки средствами Rust на хосте |
| `all` | В Linux и WSL 2 собирает Android, CLI и серверные цели и выполняет проверку iOS-библиотеки. На macOS собирает CLI и библиотеки iOS |

Для Rust нужны Rust 1.97.1 или новее, CMake, Clang, pkg-config и компилятор C/C++.
Для `server-cores` также нужны Zig 0.17.0, `cargo-zigbuild` и PowerShell
(`pwsh` или доступный из WSL `powershell.exe`) для манифеста происхождения.
Для iOS установите цели Rust
`aarch64-apple-ios`, `aarch64-apple-ios-sim` и `x86_64-apple-ios`.

## Android

Нужны Flutter 3.50.3 в `PATH`, JDK 21, Android SDK Platform 37 (`platforms;android-37.0`),
Android SDK Platform 36 (`platforms;android-36`) и 35 (`platforms;android-35`) для Flutter-модуля и его плагинов,
Build Tools 36.0.0, NDK r28c (`ndk;28.2.13676358`), CMake 3.22.1 и `cargo-ndk`.
Для 32-битного LuaJIT при сборке armeabi-v7a на Ubuntu x86_64 нужен `gcc-multilib`.

```bash
sudo apt-get install build-essential gcc-multilib cmake clang pkg-config ninja-build
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
cargo install cargo-ndk --locked
export ANDROID_HOME=/path/to/android-sdk
export JAVA_HOME=/path/to/jdk-21
python3 build.py android --test
python3 build.py android --abis arm64-v8a
```

По умолчанию собираются три ABI и универсальный APK. `ANDROID_NDK_HOME`
может переопределить путь к NDK внутри SDK. Пути SDK и настройки подписи
Gradle можно также задать в `Frontend/local.properties`. Для установки APK
поверх существующего приложения нужны одинаковые applicationId и ключ подписи
и подходящий versionCode. Для подписанной сборки задайте `KEYSTORE_FILE`,
`KEYSTORE_PASSWORD`, `KEY_ALIAS` и `KEY_PASSWORD` и запустите
`python3 build.py android --variant release`.

## Flutter Preview

Для отладочной сборки установите Flutter 3.50.3 и добавьте `flutter` в PATH.
Помимо SDK для основного Android-приложения нужен пакет `platforms;android-36`
для Flutter-модуля. Сами SDK разместите по путям без кириллицы: Gradle
Flutter-модуля считывает путь к SDK из Java properties.
Цветовые значения взяты из [палитр FOCSQ для mobile/](https://github.com/luminescq/focsq/blob/30bcdcbfd20d26e1436b029d0604c3901fb2eea2/mobile/app/src/main/java/com/csqtt/client/ui/v2/design/V2Colors.kt).

```bash
python3 build.py android --flutter-preview --abis arm64-v8a
adb install -r Output/android/flutter-preview/app-arm64-v8a-debug.apk
```

Эта сборка устанавливается отдельным пакетом `csqttr.quic.amurcanov.flutterdev`.
Обычная и тестовая сборки используют Flutter для экранов приложения. Для входа
в Дион, MAX и VK приложение показывает страницы провайдеров в Android WebView.
`--frame-timing` выводит замеры рендера в `adb logcat`.

## Релизы в GitHub Actions

Workflow **Build and release CSQTTR** собирает APK при пуше в ветку.
Pre-release получает тег вида `3.0.0-abcdef123456`, где числовая часть взята
из последнего опубликованного релиза с тегом `X.Y.Z`. До первого такого релиза
используется версия из Gradle. APK pre-release устанавливается как отдельное
приложение с суффиксом `.preview` и debug-подписью GitHub runner.

Для обычного релиза запустите тот же workflow вручную и введите `version`,
например `3.0.0`. Скрипт `.github/scripts/version.py` обновит исходники версии,
а тег `3.0.0` будет указывать на коммит с этими изменениями. Для подписанной
сборки нужны секреты `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`
и `KEY_PASSWORD`. Версии проверенных серверных бинарников и версии сторонних
зависимостей указаны в их собственных манифестах.

## Серверные ядра и собственный репозиторий релизов

Серверные исполняемые файлы исключены из APK. При деплое приложение определяет
архитектуру VPS, загружает ядро по HTTPS, проверяет размер и SHA-256, затем
сохраняет его в приватный кэш. Кэш повторно проверяется перед использованием.
Ошибка загрузки или проверки останавливает операцию до изменения сервера.
Для первой загрузки требуется доступ к GitHub Releases; после успешного
кэширования то же ядро можно использовать без повторной загрузки.

Ссылки, размеры и SHA-256 закреплены в `Frontend/app/src/main/assets/server-downloads.json`.
Сейчас это публичный релиз Fikisq/csqttr `server-core-debug46-20261104`.
Мейнтейнеры Afteroid/csqttr или другого форка могут размещать ядра у себя:

1. Выполните `python3 build.py server-cores` для Linux amd64, arm64 и armv7 либо возьмите проверенные
   совместимые бинарники из указанного релиза.
2. Опубликуйте `csqtt-linux-amd64`, `csqtt-linux-arm64`, `csqtt-linux-armv7`
   в публичном версионном релизе своего репозитория.
3. Замените URL в `server-downloads.json`. Для неизменённых файлов оставьте
   размеры и SHA-256; для новых файлов пересчитайте оба значения.
4. Проверьте скачивание всех трёх URL без авторизации и соберите APK.

Не используйте изменяемую ссылку `latest` и не помещайте GitHub-токен в APK.
Изменение релиза или файла манифеста в GitHub не меняет адреса в уже выпущенном APK:
для перехода на другой источник необходима новая сборка приложения.
Версия ядра сервера не должна обновляться без проверки совместимости с клиентом.
