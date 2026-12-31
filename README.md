<div align="center">
  <img src="frontend/assets/icon.png" alt="csqttr Logo" width="128" height="128">

  # csqttr (Android)

  <p><strong>Мобильный клиент многопоточного QUIC/TURN-туннеля (Flutter + Rust)</strong></p>
</div>

Эта ветка (`mobile`) содержит только мобильную версию приложения для Android (`backend/` + `frontend/`), очищенную от десктопных целей и зависимостей.

## Быстрый запуск и сборка

### Системные требования
* **Flutter SDK:** >= 3.44.x (Dart >= 3.12.x)
* **Rust:** stable + таргеты `aarch64-linux-android`, `armv7-linux-androideabi`
* **Android SDK / NDK:** API 35+, NDK `28.2.13676358`, JDK 17

### Установка зависимостей и запуск на устройстве
```bash
cd frontend
flutter pub get
flutter run
```

### Сборка release APK
```bash
cd frontend
flutter pub get
flutter build apk --release --split-per-abi --target-platform android-arm64,android-arm
```

Готовые APK появятся в `frontend/build/app/outputs/flutter-apk/`:
* `app-arm64-v8a-release.apk` — для современных 64-битных устройств Android
* `app-armeabi-v7a-release.apk` — для 32-битных устройств ARM

### Тесты
```bash
cd frontend
flutter test --no-pub
```

## Структура ветки `mobile`
```text
.
├── backend/                  # Ядро csqtt-core на Rust (протокол, Gooby, Android TUN UDS)
└── frontend/                 # Мобильный интерфейс на Flutter + нативный слой Android
    ├── android/              # Kotlin (TunVpnService, DeployEngine, WebView, MediaHost)
    ├── lib/
    │   ├── main.dart         # Точка входа мобильного клиента
    │   ├── mobile/           # Экраны, шторки и виджеты V2
    │   ├── models/           # Модели профилей и настроек (Isar)
    │   ├── service/          # VPN, деплой, подписки, локализация, криптография
    │   └── l10n/             # Локализация (RU/EN)
    ├── rust/                 # Мост flutter_rust_bridge к backend/
    └── test/                 # Юнит- и виджет-тесты
```
