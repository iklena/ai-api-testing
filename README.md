# ai-api-testing-petstore

API-регресія публічного [Swagger Petstore](https://petstore3.swagger.io/) (OpenAPI 3.0, v1.0.27)
у вигляді Postman-колекції.

- API: `https://petstore3.swagger.io/api/v3`
- Специфікація: <https://petstore3.swagger.io/api/v3/openapi.json>

## Що всередині

```
collections/petstore-collection.json   Postman-колекція v2.1
.github/workflows/newman.yml           CI: прогін Newman, HTML-звіт, публікація на GitHub Pages
results/                               сирі результати прогонів, JSON (не комітяться)
reports/                               HTML-звіти (не комітяться)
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

Потрібен Node.js 18+. Для HTML-звіту потрібен репортер
[`newman-reporter-htmlextra`](https://www.npmjs.com/package/newman-reporter-htmlextra):

```bash
npm install -g newman@6 newman-reporter-htmlextra@1.23.1

newman run collections/petstore-collection.json \
  --reporters cli,json,htmlextra \
  --reporter-json-export results/newman-report.json \
  --reporter-htmlextra-export reports/newman-report.html
```

Після прогону відкрийте `reports/newman-report.html` у браузері.

Без HTML-звіту достатньо `npx newman run collections/petstore-collection.json`.
Інший хост:

```bash
newman run collections/petstore-collection.json --env-var baseUrl=https://example.com/api/v3
```

Код виходу `0` — усі перевірки пройшли, `1` — є невдалі (зручно для CI).

## CI та звіти

Workflow `.github/workflows/newman.yml` — **«AI testing. API regression (Newman)»**.

**Запуск:**

- автоматично на `push` у `main`, коли змінюється `collections/petstore-collection.json` або сам workflow;
- вручну: вкладка **Actions** → **AI testing. API regression (Newman)** → **Run workflow** (`workflow_dispatch`).

**Що робить** (Node 24, `newman@6`, репортери `cli`, `json`, `htmlextra`):

1. Job `newman` проганяє колекцію і завжди (навіть коли assertions падають) завантажує артефакти:
   - `newman-json-report` — `results/newman-report.json`;
   - `newman-html-report` — `reports/newman-report.html`.
   Артефакти доступні на сторінці запуску у вкладці **Actions** (зберігаються 30 днів).
2. Job `deploy` публікує HTML-звіт на GitHub Pages через `actions/deploy-pages`.
   Він працює **лише на `main`** і **навіть коли assertions падають** (job `newman` тоді червоний,
   але звіт усе одно публікується; саме тоді він найпотрібніший). Якщо звіт не створено взагалі
   (наприклад, не встановився Newman), публікація пропускається.

**Опублікований звіт:** <https://iklena.github.io/ai-api-testing/> — завжди останній прогін на `main`.
Звіт публічний: у ньому видно запити та відповіді Petstore (секретів у колекції немає).

### Одноразове налаштування GitHub Pages

Workflow не вміє вмикати Pages сам, це робиться один раз у репозиторії:

1. **Settings** → **Pages**.
2. У розділі **Build and deployment** у полі **Source** оберіть **GitHub Actions**.

Поки Pages не ввімкнено, job `deploy` падатиме; job `newman` і артефакти від цього не залежать.

## Примітки

## Примітки

- Petstore — публічна демо-служба: вона спільна, може бути повільною або тимчасово недоступною.
- Автентифікація не потрібна: використані операції працюють без токенів та ключів.
