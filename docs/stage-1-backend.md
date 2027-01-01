# Бэкенд руками

Пройдём путь курьера без приложения: вход, заказ, фото, доставка. По дороге повторим запрос и поймаем конфликт. Правила описаны в [rules.md](rules.md).

Ответы ниже настоящие. У вас будут другие токен и время.

## 1. Запуск

Нужен Go 1.24 или новее. В первом окне терминала, из папки проекта:

```sh
cd backend
go run ./cmd/courier-api -test-api
```

Порт 8080 занимает и магазин FatCoconut. Если он запущен, добавьте `-addr 127.0.0.1:8081` и ниже поменяйте порт в `BASE`.

Во втором окне:

```bash
BASE=http://127.0.0.1:8080
curl -s $BASE/healthz
```

Ответ:

```text
{"status":"ok"}
```

Вернём исходные данные, чтобы номера и версии совпали с примером. Ответ пустой, код 204:

```bash
curl -s -X POST -w '%{http_code}\n' $BASE/test/reset
```

Ответ:

```text
204
```

## 2. Вход

```bash
LOGIN=$(curl -s $BASE/v1/auth/login -d '{"login":"anna","password":"courier-1"}')
echo $LOGIN
```

Ответ:

```text
{"access_token":"FHBS552FB6QWSIYFL5TWDHITR6","courier":{"id":"c-1","name":"Анна Тестова"},"expires_at":"2027-01-01T15:39:41.261671Z"}
```

Токен нужен в каждом запросе, сохраним его:

```bash
TOKEN=$(echo $LOGIN | sed -E 's/.*"access_token":"([^"]+)".*/\1/')
```

Без токена список заказов закрыт:

```bash
curl -s $BASE/v1/orders
```

Ответ:

```text
{"error":{"code":"unauthorized","message":"sign in first"}}
```

## 3. Заказы

```bash
curl -s $BASE/v1/orders -H "Authorization: Bearer $TOKEN"
```

Ответ:

```text
{"orders":[{"id":"o-1","number":"K-0001","status":"assigned","version":1,"customer":"Мария","phone":"+70000000001","address":"ул. Примерная, 1","lat":55.7558,"lon":37.6173,"comment":"Домофон 12","has_photo":false,"created_at":"2027-01-01T03:39:41.233059Z","updated_at":"2027-01-01T03:39:41.233059Z"},{"id":"o-2","number":"K-0002","status":"assigned","version":1,"customer":"Олег","phone":"+70000000002","address":"ул. Примерная, 25","lat":55.7601,"lon":37.625,"comment":"","has_photo":false,"created_at":"2027-01-01T03:39:41.23306Z","updated_at":"2027-01-01T03:39:41.23306Z"}]}
```

У Анны два заказа. Третий, `o-3`, у Бориса, и для Анны его как будто нет:

```bash
curl -s $BASE/v1/orders/o-3 -H "Authorization: Bearer $TOKEN"
```

Ответ:

```text
{"error":{"code":"order_not_found","message":"no such order"}}
```

## 4. Принимаем заказ

Статус будем менять часто, поэтому сделаем короткую команду. Она принимает номер заказа, ключ повтора и тело запроса:

```bash
move() { curl -s -X POST "$BASE/v1/orders/$1/status" -H "Authorization: Bearer $TOKEN" -H "Idempotency-Key: $2" -d "$3"; }
move o-1 key-accept '{"status":"accepted","version":1}'
```

Ответ:

```text
{"id":"o-1","number":"K-0001","status":"accepted","version":2,"customer":"Мария","phone":"+70000000001","address":"ул. Примерная, 1","lat":55.7558,"lon":37.6173,"comment":"Домофон 12","has_photo":false,"created_at":"2027-01-01T03:39:41.233059Z","updated_at":"2027-01-01T03:39:41.305837Z"}
```

Версия выросла с 1 до 2.

## 5. Повторяем тот же запрос

Представим, что ответ потерялся и приложение отправило действие ещё раз:

```bash
curl -s -i -X POST $BASE/v1/orders/o-1/status -H "Authorization: Bearer $TOKEN" -H "Idempotency-Key: key-accept" -d '{"status":"accepted","version":1}'
```

Ответ:

```text
HTTP/1.1 200 OK
Content-Type: application/json; charset=utf-8
Idempotent-Replayed: true
Date: Fri, 01 Jan 2027 03:39:41 GMT
Content-Length: 312

{"id":"o-1","number":"K-0001","status":"accepted","version":2,"customer":"Мария","phone":"+70000000001","address":"ул. Примерная, 1","lat":55.7558,"lon":37.6173,"comment":"Домофон 12","has_photo":false,"created_at":"2027-01-01T03:39:41.233059Z","updated_at":"2027-01-01T03:39:41.305837Z"}
```

Ответ тот же, версия осталась 2, и появился заголовок `Idempotent-Replayed: true`.

С тем же ключом, но другим содержимым сервер откажет:

```bash
move o-1 key-accept '{"status":"picked_up","version":2}'
```

Ответ:

```text
{"error":{"code":"idempotency_key_reused","message":"this key was used for a different request"}}
```

## 6. Забираем и пробуем закрыть без фото

```bash
move o-1 key-pickup '{"status":"picked_up","version":2}'
move o-1 key-deliver '{"status":"delivered","version":3}'
```

Ответ:

```text
{"id":"o-1","number":"K-0001","status":"picked_up","version":3,"customer":"Мария","phone":"+70000000001","address":"ул. Примерная, 1","lat":55.7558,"lon":37.6173,"comment":"Домофон 12","has_photo":false,"created_at":"2027-01-01T03:39:41.233059Z","updated_at":"2027-01-01T03:39:41.335841Z"}
{"error":{"code":"photo_required","message":"add a delivery photo first"}}
```

Первый запрос прошёл, второй отклонён: нужно фото.

## 7. Фото и доставка

Сделаем картинку в один пиксель и отправим её:

```bash
echo 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==' | base64 -d > /tmp/courier-photo.png
curl -s -X PUT $BASE/v1/orders/o-1/photo -H "Authorization: Bearer $TOKEN" -H 'Content-Type: image/png' --data-binary @/tmp/courier-photo.png
```

Ответ:

```text
{"id":"o-1","number":"K-0001","status":"picked_up","version":3,"customer":"Мария","phone":"+70000000001","address":"ул. Примерная, 1","lat":55.7558,"lon":37.6173,"comment":"Домофон 12","has_photo":true,"created_at":"2027-01-01T03:39:41.233059Z","updated_at":"2027-01-01T03:39:41.357741Z"}
```

`has_photo` стал `true`, а версия осталась 3. Поэтому прежний запрос подходит без изменений, даже с тем же ключом: отказ его не занял.

```bash
move o-1 key-deliver '{"status":"delivered","version":3}'
```

Ответ:

```text
{"id":"o-1","number":"K-0001","status":"delivered","version":4,"customer":"Мария","phone":"+70000000001","address":"ул. Примерная, 1","lat":55.7558,"lon":37.6173,"comment":"Домофон 12","has_photo":true,"created_at":"2027-01-01T03:39:41.233059Z","updated_at":"2027-01-01T03:39:41.366643Z"}
```

Заказ доставлен.

## 8. Конфликт

Анна видит заказ `o-2` с версией 1. Пока она едет без связи, диспетчер его отменяет:

```bash
curl -s -X POST $BASE/test/orders/o-2/cancel
```

Ответ:

```text
{"id":"o-2","number":"K-0002","status":"cancelled","version":2,"customer":"Олег","phone":"+70000000002","address":"ул. Примерная, 25","lat":55.7601,"lon":37.625,"comment":"","has_photo":false,"created_at":"2027-01-01T03:39:41.23306Z","updated_at":"2027-01-01T03:39:41.376064Z"}
```

Связь вернулась, и приложение отправляет «принять» со старой версией:

```bash
move o-2 key-accept-2 '{"status":"accepted","version":1}'
```

Ответ:

```text
{"error":{"code":"version_conflict","message":"the order has changed on the server"},"order":{"id":"o-2","number":"K-0002","status":"cancelled","version":2,"customer":"Олег","phone":"+70000000002","address":"ул. Примерная, 25","lat":55.7601,"lon":37.625,"comment":"","has_photo":false,"created_at":"2027-01-01T03:39:41.23306Z","updated_at":"2027-01-01T03:39:41.376064Z"}}
```

Это ответ 409. В поле `order` лежит актуальный заказ, так что второй запрос приложению не нужен.

## 9. Потерянный ответ

Включим задержку в 3 секунды на один запрос, а ждать будем только одну. Сначала создадим новый заказ:

```bash
curl -s $BASE/test/orders -d '{"courier_id":"c-1","customer":"Пётр","address":"ул. Примерная, 3"}'
curl -s $BASE/test/faults -d '{"delay_ms":3000,"count":1}'
curl -sS -m 1 -X POST $BASE/v1/orders/o-4/status -H "Authorization: Bearer $TOKEN" -H "Idempotency-Key: key-lost" -d '{"status":"accepted","version":1}'
```

Ответ:

```text
{"id":"o-4","number":"K-0004","status":"assigned","version":1,"customer":"Пётр","phone":"","address":"ул. Примерная, 3","lat":0,"lon":0,"comment":"","has_photo":false,"created_at":"2027-01-01T03:39:41.395448Z","updated_at":"2027-01-01T03:39:41.395448Z"}
curl: (28) Operation timed out after 1003 milliseconds with 0 bytes received
```

Для клиента это ошибка. Подождём и посмотрим на заказ:

```bash
sleep 3
curl -s $BASE/v1/orders/o-4 -H "Authorization: Bearer $TOKEN"
```

Ответ:

```text
{"id":"o-4","number":"K-0004","status":"accepted","version":2,"customer":"Пётр","phone":"","address":"ул. Примерная, 3","lat":0,"lon":0,"comment":"","has_photo":false,"created_at":"2027-01-01T03:39:41.395448Z","updated_at":"2027-01-01T03:39:44.419412Z"}
```

Сервер всё-таки выполнил действие. Таймаут значит «неизвестно», а не «не получилось», и повторять надо с тем же ключом:

```bash
move o-4 key-lost '{"status":"accepted","version":1}'
```

Ответ:

```text
{"id":"o-4","number":"K-0004","status":"accepted","version":2,"customer":"Пётр","phone":"","address":"ул. Примерная, 3","lat":0,"lon":0,"comment":"","has_photo":false,"created_at":"2027-01-01T03:39:41.395448Z","updated_at":"2027-01-01T03:39:44.419412Z"}
```

## Что запомнить

- `version` защищает от действий по устаревшим данным, `Idempotency-Key` от двойного выполнения.
- Приложение решает, что делать, по `error.code`, а не по тексту ошибки.
- Другие сбои собраны в [risks.md](risks.md).
