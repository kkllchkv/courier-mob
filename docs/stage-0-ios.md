# Приложение для iOS: первый запуск

Цель этапа: убедиться, что оно собирается, запускается на симуляторе и ставится на iPhone.

> **Что проверено.** Сборка и запуск на симуляторе проверены на Mac (Xcode 27.3, iOS 26.1) и в GitHub Actions (Xcode 27.2, iOS 27.2). Запуск на iPhone и часть команд ещё не проверены, такие разделы отмечены.

## 1. Из чего состоит проект

| Часть | Что это | У нас |
| --- | --- | --- |
| Проект | Файл, который открывает Xcode | `ios/Courier.xcodeproj` |
| Target | Что собираем. Из одного target получается одно приложение | `Courier` |
| Configuration | Как собираем. Debug для разработки, Release для пользователей: он быстрее, но отлаживать его труднее | Обе |
| Scheme | Что и в какой конфигурации делает каждая кнопка: Run собирает Debug, Archive собирает Release | `Courier` |
| Bundle ID | Уникальное имя приложения. По нему его узнают iOS и Appium | `com.kkllchkv.courier` |
| Версия и сборка | Версию видит пользователь, номер сборки растёт с каждой отправкой | `0.1.0` и `1` |
| Подпись | Доказывает iPhone, кто собрал приложение. Симулятору не нужна | Автоматическая |

Настройки лежат в `ios/Config/App.xcconfig`. Новые файлы в папке `ios/Courier` попадают в сборку сами, проект править не надо.

Минимальная версия iOS: 17.0. Идентификаторы элементов для автотестов: [accessibility-ids.md](accessibility-ids.md).

## 2. Запуск на симуляторе

Нужны macOS 26.6 или новее, Xcode 27.2 или новее и симулятор с iOS 17 или новее. Самая новая iOS не обязательна: годится и тот симулятор, что уже есть. Список:

```bash
xcrun simctl list runtimes
```

1. Откройте проект:

```bash
open ios/Courier.xcodeproj
```

2. Вверху окна выберите симулятор iPhone.
3. Нажмите Run (⌘R).

Откроется экран входа. Для входа нужен бэкенд: [stage-1-ios.md](stage-1-ios.md).

## 3. Запуск на iPhone (ещё не проверено)

Хватит бесплатного Apple ID. У такой подписи есть ограничения: приложение работает 7 дней, потом его надо поставить заново, а push-уведомления недоступны.

1. Xcode → Settings → Accounts: добавьте свой Apple ID.
2. Там же откройте Manage Certificates и добавьте Apple Development.
3. Узнайте Team ID. Это значение `OU` в ответе:

```bash
security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject
```

4. Создайте личный файл настроек и впишите в него Team ID. В git он не попадает:

```bash
cp ios/Config/Local.xcconfig.example ios/Config/Local.xcconfig
```

5. Подключите iPhone кабелем и подтвердите доверие компьютеру.
6. Включите на iPhone режим разработчика: Настройки → Конфиденциальность и безопасность → Режим разработчика. Телефон перезагрузится. Если пункта нет, сначала подключите телефон к Mac с открытым Xcode.
7. Выберите iPhone вверху окна Xcode и нажмите Run.
8. Если iPhone не доверяет разработчику: Настройки → Основные → VPN и управление устройством → ваш Apple ID → Доверять.

Не выбирайте команду на вкладке Signing & Capabilities: Xcode запишет Team ID в файл проекта, и он попадёт в git.

Если Xcode пишет, что Bundle ID занят, добавьте в `Local.xcconfig` свой, например `PRODUCT_BUNDLE_IDENTIFIER = com.kkllchkv.courier.dev`.

## 4. Готовая сборка на симуляторе

`simctl` управляет симулятором из терминала. Те же команды выполняет GitHub Actions.

Собранное приложение лежит на странице запуска в [Actions](https://github.com/kkllchkv/courier-mob/actions), артефакт `courier-ios-simulator`. Для скачивания надо войти в GitHub. Внутри `Courier.app.zip`, снимки экранов и журналы. Скачивание ещё не проверено.

Распакуйте оба архива, запустите симулятор и выполните из папки с `Courier.app`:

```bash
xcrun simctl install booted Courier.app
```

```bash
xcrun simctl launch booted com.kkllchkv.courier
```

Снимок экрана и удаление приложения вместе с данными:

```bash
xcrun simctl io booted screenshot home.png
```

```bash
xcrun simctl uninstall booted com.kkllchkv.courier
```

Эта сборка только для симулятора, на iPhone она не встанет.

## 5. Где смотреть логи (ещё не проверено на Mac)

- **Запуск из Xcode:** панель внизу окна, ⇧⌘Y.
- **Симулятор из терминала:**

```bash
xcrun simctl spawn booted log stream --predicate 'process == "Courier"'
```

- **iPhone:** программа «Консоль» на Mac, слева выберите телефон, в поиске введите `Courier`.
- **Падения на iPhone:** Xcode → Window → Devices and Simulators → View Device Logs.
- **Сборка в GitHub Actions:** `build.log` в артефакте.

## Что запомнить

- Симулятор запускает сборку для Mac-процессора без сертификата Apple. Камера, push и закрытие приложения системой на нём ведут себя не так, как на телефоне.
- Сборка для симулятора и сборка для iPhone это разные файлы.
- Appium находит приложение по Bundle ID, а элементы по `accessibility id`.
