# SA-MP Launcher для macOS (SwiftUI)

Нативное приложение для macOS 13+. Игра и клиент SA-MP — программы Windows, поэтому запускаются через Wine.

## Установка

1. Скачайте `wine-stable` со страницы https://github.com/Gcenx/macOS_Wine_builds/releases и перетащите **Wine Stable.app** в «Программы» (подойдёт и CrossOver).
2. Apple Silicon: `softwareupdate --install-rosetta`.
3. Скачайте готовое приложение из артефактов workflow «Build macOS app» или соберите: `bash macos/scripts/build.sh` (нужен Xcode).
4. Приложение подписано без сертификата Apple. При первом запуске: «Системные настройки» → «Конфиденциальность и безопасность» → «Всё равно открыть».
5. В настройках (⌘,) укажите папку GTA San Andreas 1.0 US для Windows с клиентом SA-MP.

## Отличия от Linux-версии

Нет DXVK, переключателя V-Sync и иконки из `samp.exe`. Настройки лежат в `~/Library/Application Support/SA-MP Launcher/`.
