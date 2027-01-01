# Courier

Учебный проект по тестированию мобильных приложений: приложение курьера для iOS и Android и бэкенд. Автотесты на Python живут в отдельном проекте.

| Папка | Что внутри |
| --- | --- |
| `backend/` | Go, только стандартная библиотека. Данные в памяти: перезапуск возвращает исходные |
| `ios/` | Приложение для iOS: SwiftUI, iOS 17 и новее. Вход, заказы, смена статуса, фото и работа без связи |
| `android/` | Приложение для Android: Kotlin и Jetpack Compose, Android 9 и новее. Тот же путь курьера |
| `docs/openapi.yaml` | Контракт API и коды ошибок |
| [docs/rules.md](docs/rules.md) | Правила заказа, повторов и сессий простыми словами |
| [docs/risks.md](docs/risks.md) | Риски приложения и как их воспроизвести |
| [docs/accessibility-ids.md](docs/accessibility-ids.md) | Идентификаторы элементов для автотестов |
| [docs/stage-0-ios.md](docs/stage-0-ios.md) | Приложение для iOS: сборка, подпись, логи |
| [docs/stage-1-ios.md](docs/stage-1-ios.md) | Приложение для iOS: вход и заказы вместе с бэкендом |
| [docs/stage-3-ios.md](docs/stage-3-ios.md) | Приложение для iOS: доставка, фото и очередь без связи |
| [docs/stage-5-android.md](docs/stage-5-android.md) | Приложение для Android: запуск, отличия от iOS, проверки |
| [docs/stage-1-backend.md](docs/stage-1-backend.md) | Бэкенд руками: команды от входа до доставки |

GitHub Actions на каждый пуш проверяет бэкенд, собирает приложения для iOS и Android и проходит по их экранам на симуляторе и эмуляторе.

## Запуск бэкенда

Нужен Go 1.24 или новее.

```
cd backend
go run ./cmd/courier-api -test-api
```

Адрес: `http://127.0.0.1:8080`. Чтобы открыть с телефона в той же сети, добавьте `-addr 0.0.0.0:8080`. С этим адресом сервис и тестовые ручки видны всей сети, поэтому только в домашней.

Токен живёт 12 часов. Другой срок задаёт флаг `-token-ttl`, например `-token-ttl 1m`.

Учебные курьеры: `anna` / `courier-1`, `boris` / `courier-2`.

## Тесты

```
cd backend
go test ./...
```

## Тестовые ручки

Работают только с флагом `-test-api`.

| Запрос | Что делает |
| --- | --- |
| `POST /test/reset` | Возвращает исходные данные, завершает сессии |
| `POST /test/orders` | Создаёт заказ: `courier_id`, `customer`, `phone`, `address`, `comment`, `lat`, `lon` |
| `POST /test/orders/{id}/cancel` | Отменяет заказ от имени диспетчера |
| `POST /test/sessions/expire` | Делает все токены истёкшими |
| `POST /test/faults` | Следующие `count` запросов к `/v1` получают задержку `delay_ms` и ошибку `status` |

В `/test/faults` поле `count` обязательно, от 1. `delay_ms` от 0 до 60000. Без `status` запрос только задерживается, а потом выполняется как обычно.
