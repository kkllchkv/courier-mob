# Риски

Девять рисков приложения курьера: чем грозит каждый и как его воспроизвести руками. Приложения для iOS пока нет, поэтому часть рисков сейчас проверяется только со стороны сервера, а часть ждёт приложения.

| # | Риск | Чем грозит | Сейчас |
| --- | --- | --- | --- |
| 1 | Действие без связи потерялось | Курьер отдал заказ, а в системе он не доставлен | Нужно приложение |
| 2 | Повторная отправка выполнилась дважды | Действие записано два раза, история заказа неверна | Серверная часть |
| 3 | Диспетчер отменил заказ, пока курьер без связи | Курьер везёт отменённый заказ | Серверная часть |
| 4 | Заказ закрыт без фото | Нечем подтвердить доставку в споре | Серверная часть |
| 5 | Виден чужой заказ | Утекают имя, телефон и адрес клиента | Серверная часть |
| 6 | Сессия истекла посреди доставки | Курьер не может закрыть заказ или теряет сделанное | Серверная часть |
| 7 | Нет доступа к камере | Без фото заказ не закрыть, курьер застрял | Нужно приложение |
| 8 | Система закрыла приложение в фоне | Пропали очередь действий или снятое фото | Нужно приложение |
| 9 | Сервер отвечает ошибкой или медленно | Курьер жмёт кнопку снова и снова или видит пустой экран | Серверная часть |

«Серверная часть» значит, что ответ сервера можно проверить уже сейчас. Как на него реагирует приложение, проверим, когда оно появится.

## Подготовка

Запустите бэкенд с флагом `-test-api`, как в [stage-1-backend.md](stage-1-backend.md). Во втором окне задайте две команды: `start` возвращает исходные данные и входит как Анна, `move` меняет статус заказа.

```bash
BASE=http://127.0.0.1:8080
start() { curl -s -X POST $BASE/test/reset; TOKEN=$(curl -s $BASE/v1/auth/login -d '{"login":"anna","password":"courier-1"}' | sed -E 's/.*"access_token":"([^"]+)".*/\1/'); }
move() { curl -s -X POST "$BASE/v1/orders/$1/status" -H "Authorization: Bearer $TOKEN" -H "Idempotency-Key: $2" -d "$3"; }
```

Ответы ниже настоящие, время у вас будет другим.

## 1. Действие без связи потерялось

**Нужно приложение для iOS.** Включить авиарежим, сменить статус, вернуть связь. Действие должно дойти до сервера само и ровно один раз.

## 2. Повторная отправка выполнилась дважды

Сервер отвечает дольше, чем ждёт клиент. Клиент получает таймаут, но действие выполнено:

```bash
start
curl -s $BASE/test/faults -d '{"delay_ms":3000,"count":1}'
curl -sS -m 1 -X POST $BASE/v1/orders/o-1/status -H "Authorization: Bearer $TOKEN" -H "Idempotency-Key: risk-2" -d '{"status":"accepted","version":1}'
sleep 3
move o-1 risk-2 '{"status":"accepted","version":1}'
```

Ответ:

```text
curl: (28) Operation timed out after 1001 milliseconds with 0 bytes received
{"id":"o-1","number":"K-0001","status":"accepted","version":2,"customer":"Мария","phone":"+70000000001","address":"ул. Примерная, 1","lat":55.7558,"lon":37.6173,"comment":"Домофон 12","has_photo":false,"created_at":"2027-01-01T03:39:46.600597Z","updated_at":"2027-01-01T03:39:49.639625Z"}
```

Хорошо: повтор с тем же ключом вернул версию 2. Плохо было бы увидеть версию 3 или ошибку.

**В приложении проверить:** повтор уходит с прежним ключом, а не с новым.

## 3. Диспетчер отменил заказ, пока курьер без связи

```bash
start
curl -s -X POST $BASE/test/orders/o-1/cancel
move o-1 risk-3 '{"status":"accepted","version":1}'
```

Ответ:

```text
{"id":"o-1","number":"K-0001","status":"cancelled","version":2,"customer":"Мария","phone":"+70000000001","address":"ул. Примерная, 1","lat":55.7558,"lon":37.6173,"comment":"Домофон 12","has_photo":false,"created_at":"2027-01-01T03:39:50.672403Z","updated_at":"2027-01-01T03:39:50.69223Z"}
{"error":{"code":"version_conflict","message":"the order has changed on the server"},"order":{"id":"o-1","number":"K-0001","status":"cancelled","version":2,"customer":"Мария","phone":"+70000000001","address":"ул. Примерная, 1","lat":55.7558,"lon":37.6173,"comment":"Домофон 12","has_photo":false,"created_at":"2027-01-01T03:39:50.672403Z","updated_at":"2027-01-01T03:39:50.69223Z"}}
```

Хорошо: 409 `version_conflict`, и внутри заказ со статусом `cancelled`.

**В приложении проверить:** курьер видит, что заказ отменён, а действие не висит в очереди вечно.

## 4. Заказ закрыт без фото

```bash
start
move o-1 risk-4a '{"status":"accepted","version":1}' > /dev/null
move o-1 risk-4b '{"status":"picked_up","version":2}' > /dev/null
move o-1 risk-4c '{"status":"delivered","version":3}'
```

Ответ:

```text
{"error":{"code":"photo_required","message":"add a delivery photo first"}}
```

Хорошо: 422 `photo_required`, заказ остался в `picked_up`.

**В приложении проверить:** если фото ещё не загрузилось, «доставлен» не уходит раньше него.

## 5. Виден чужой заказ

Заказ `o-3` принадлежит Борису, а `o-999` не существует:

```bash
start
curl -s $BASE/v1/orders/o-3 -H "Authorization: Bearer $TOKEN"
curl -s $BASE/v1/orders/o-999 -H "Authorization: Bearer $TOKEN"
```

Ответ:

```text
{"error":{"code":"order_not_found","message":"no such order"}}
{"error":{"code":"order_not_found","message":"no such order"}}
```

Хорошо: ответы одинаковые.

**В приложении проверить:** после выхода Анны и входа Бориса на том же телефоне не видно её заказов, даже без связи.

## 6. Сессия истекла посреди доставки

```bash
start
curl -s -X POST $BASE/test/sessions/expire
move o-1 risk-6 '{"status":"accepted","version":1}'
TOKEN=$(curl -s $BASE/v1/auth/login -d '{"login":"anna","password":"courier-1"}' | sed -E 's/.*"access_token":"([^"]+)".*/\1/')
move o-1 risk-6 '{"status":"accepted","version":1}'
```

Ответ:

```text
{"error":{"code":"token_expired","message":"session expired"}}
{"id":"o-1","number":"K-0001","status":"accepted","version":2,"customer":"Мария","phone":"+70000000001","address":"ул. Примерная, 1","lat":55.7558,"lon":37.6173,"comment":"Домофон 12","has_photo":false,"created_at":"2027-01-01T03:39:50.79657Z","updated_at":"2027-01-01T03:39:50.853541Z"}
```

Хорошо: сначала 401 `token_expired`, а после нового входа то же действие проходит.

**В приложении проверить:** после входа курьер возвращается к своему заказу, а очередь и фото на месте.

## 7. Нет доступа к камере

**Нужно приложение для iOS.** Запретить камеру при первом запросе, а потом отозвать доступ в Настройках. Приложение должно объяснить, что делать, и не зависнуть.

## 8. Система закрыла приложение в фоне

**Нужно приложение для iOS.** Сделать фото или поставить действие в очередь, свернуть приложение и завершить его процесс. После запуска фото и очередь должны остаться.

## 9. Сервер отвечает ошибкой или медленно

Следующие два запроса получат 503, третий пройдёт:

```bash
start
curl -s $BASE/test/faults -d '{"status":503,"count":2}'
move o-1 risk-9 '{"status":"accepted","version":1}'
move o-1 risk-9 '{"status":"accepted","version":1}'
move o-1 risk-9 '{"status":"accepted","version":1}'
```

Ответ:

```text
{"error":{"code":"injected_fault","message":"failure requested through /test/faults"}}
{"error":{"code":"injected_fault","message":"failure requested through /test/faults"}}
{"id":"o-1","number":"K-0001","status":"accepted","version":2,"customer":"Мария","phone":"+70000000001","address":"ул. Примерная, 1","lat":55.7558,"lon":37.6173,"comment":"Домофон 12","has_photo":false,"created_at":"2027-01-01T03:39:50.863956Z","updated_at":"2027-01-01T03:39:50.92669Z"}
```

Включённая ошибка срабатывает до обработки, поэтому заказ при ней не меняется. Для медленного ответа передайте `delay_ms` без `status`, как в риске 2.

**В приложении проверить:** видно, что идёт отправка, кнопку нельзя нажать дважды, повторы идут с паузой.

Убрать включённые сбои: `curl -s -X POST $BASE/test/reset`. Эта команда возвращает и исходные заказы.
