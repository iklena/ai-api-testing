# ai-api-testing-petstore

API-регресія публічного [Swagger Petstore](https://petstore3.swagger.io/) (OpenAPI 3.0, v1.0.27)
у вигляді Postman-колекції.

- API: `https://petstore3.swagger.io/api/v3`
- Специфікація: <https://petstore3.swagger.io/api/v3/openapi.json>

## Що всередині

```
collections/petstore-collection.json   Postman-колекція v2.1
results/                               сирі результати прогонів (не комітяться)
reports/                               звіти (не комітяться)
```

### Сценарій колекції

| # | Запит | Очікуваний статус (за OpenAPI) |
|---|-------|-------------------------------|
| 1 | Create pet — `POST /pet` | 200 |
| 2 | Get pet (after create) — `GET /pet/{petId}` | 200 |
| 3 | Update pet — `PUT /pet` | 200 |
| 4 | Get pet (after update) — `GET /pet/{petId}` | 200 |
| 5 | Delete pet (cleanup) — `DELETE /pet/{petId}` | 200 |
| 6 | Verify deletion — `GET /pet/{petId}` | 404 |

У кожному запиті перевіряються:

- **статус** — за документацією OpenAPI;
- **схема відповіді** — `Pet` (обов'язкові `id`, `name`, `photoUrls`; `status` ∈ `available | pending | sold`);
- **узгодженість даних** — відповідь збігається з тим, що було надіслано (id, name, status, category, photoUrls, tags),
  а після оновлення змінені поля справді змінилися.

### Дані та змінні

- `baseUrl` — змінна колекції (за замовчуванням `https://petstore3.swagger.io/api/v3`).
- `petId` та решта даних генеруються у pre-request запиту «Create pet» і не зашиті в колекцію:
  `petId = Date.now() * 1000 + random(0..999)`, назви містять `petId`, тож паралельні прогони не конфліктують.
- Крок 5 видаляє створений запис, крок 6 очищає тимчасові змінні колекції.
  **Не запускайте з `--bail`**: інакше після збою в середині сценарію запис може лишитися на сервері.

## Як запустити

### Postman

`Import` → оберіть `collections/petstore-collection.json` → `Run collection`.
Щоб націлити колекцію на інший хост, змініть змінну колекції `baseUrl`.

### Newman (CLI)

Потрібен Node.js 18+.

```bash
npx newman run collections/petstore-collection.json \
  -r cli,json,junit \
  --reporter-json-export results/results.json \
  --reporter-junit-export reports/junit.xml
```

Інший хост:

```bash
npx newman run collections/petstore-collection.json --env-var baseUrl=https://example.com/api/v3
```

Код виходу `0` — усі перевірки пройшли, `1` — є невдалі (зручно для CI).

## Примітки

- Petstore — публічна демо-служба: вона спільна, може бути повільною або тимчасово недоступною.
- Автентифікація не потрібна: використані операції працюють без токенів та ключів.
