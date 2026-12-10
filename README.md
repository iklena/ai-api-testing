# ai-api-testing-petstore

API-регресія публічного [Swagger Petstore](https://petstore3.swagger.io/) (OpenAPI 3.0, v1.0.27)
у вигляді Postman-колекції.

- API: `https://petstore3.swagger.io/api/v3`
- Специфікація: <https://petstore3.swagger.io/api/v3/openapi.json>

## Що всередині

```
collections/petstore-collection.json   Postman-колекція v2.1
.github/workflows/newman.yml           CI: Jira gate, прогін Newman, HTML-звіт, публікація на GitHub Pages
.github/scripts/jira-gate.sh           перевірка Jira для щотижневого запуску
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

- на `push` у `main`, коли змінюється `collections/petstore-collection.json` або сам workflow;
- **щотижня за розкладом: щопонеділка о 07:00 UTC**, але лише якщо в Jira є тікети проєкту `PET` з лейблом
  `api-testing` у статусі `Fixed` (див. [Щотижневий запуск і Jira gate](#щотижневий-запуск-і-jira-gate));
- вручну: вкладка **Actions** → **AI testing. API regression (Newman)** → **Run workflow** (`workflow_dispatch`).
  Прапорець **`jira_gate`** (за замовчуванням вимкнений) вмикає ту саму перевірку Jira, що й розклад.

**Що робить** (Node 24, `newman@6`, репортери `cli`, `json`, `htmlextra`):

1. Job `jira-gate` (лише за розкладом і для ручного запуску з `jira_gate`) вирішує, чи потрібна регресія.
2. Job `newman` проганяє колекцію і завжди (навіть коли assertions падають) завантажує артефакти:
   - `newman-json-report` — `results/newman-report.json`;
   - `newman-html-report` — `reports/newman-report.html`.
   Артефакти доступні на сторінці запуску у вкладці **Actions** (зберігаються 30 днів).
3. Job `publish-report` публікує HTML-звіт на GitHub Pages через `actions/deploy-pages`.
   Він працює **лише на `main`**, **лише коли `newman` справді відпрацював** (пройшов або впав на assertions)
   і створив звіт, і **навіть коли assertions падають** (job `newman` тоді червоний, але звіт усе одно
   публікується; саме тоді він найпотрібніший). Якщо `newman` пропущено (gate не пустив регресію або впав)
   чи звіт не створено взагалі (наприклад, не встановився Newman), публікація пропускається.

**Опублікований звіт:** <https://iklena.github.io/ai-api-testing/> — завжди останній прогін на `main`.
Звіт публічний: у ньому видно запити та відповіді Petstore (секретів у колекції немає).

### Щотижневий запуск і Jira gate

Розклад: `cron: "0 7 * * 1"`, тобто щопонеділка о **07:00 UTC**. Регресія за розкладом виконується **лише тоді, коли в
Jira (`https://iklena.atlassian.net`) є тікети проєкту `PET` з лейблом `api-testing` у статусі `Fixed`**. Це перевіряє job
`jira-gate`, який іде перед `newman`.

**Що робить `jira-gate`** (скрипт `.github/scripts/jira-gate.sh`):

1. Перевіряє, що задані секрети `JIRA_EMAIL` і `JIRA_API_TOKEN`. Якщо ні, job **падає з явною помилкою**:
   запуск за розкладом стає червоним, а не мовчки пропускається.
2. Перевіряє вхід через `GET /rest/api/3/myself`: потрібна відповідь `200` із справжнім активним користувачем
   (`accountId`). Інакше job падає. Це захист від анонімної відповіді Jira (`200` і 0 тікетів), яку легко
   прийняти за «тікетів немає».
3. Шукає тікети через `GET /rest/api/3/search/jql` з JQL
   `project = "PET" AND labels = "api-testing" AND status = "Fixed" ORDER BY key ASC` (до 100 тікетів).
4. Записує знайдені тікети з посиланнями у **summary запуску** (сторінка запуску → **Summary**).
5. Є тікети → запускається `newman` (і далі `publish-report`). Немає → `newman` і `publish-report` пропускаються,
   запуск зелений, а в summary написано, що тікетів немає. Будь-яка помилка Jira (401, 400, мережа) → job падає,
   регресія не запускається.

**Що виконується в яких запусках:**

| Запуск | `jira-gate` | `newman` | `publish-report` |
|---|---|---|---|
| `push` у `main` (колекція або workflow) | пропускається | так | так, якщо `newman` відпрацював |
| ручний запуск, `jira_gate` вимкнено | пропускається | так | лише на `main`, якщо `newman` відпрацював |
| ручний запуск, `jira_gate` увімкнено | так | лише якщо є тікети | лише на `main`, якщо `newman` відпрацював |
| розклад (понеділок 07:00 UTC) | завжди | лише якщо є тікети | якщо `newman` відпрацював |

**Секрети** (Settings → Secrets and variables → Actions → New repository secret), потрібні лише для `jira-gate`:

- `JIRA_EMAIL` — email облікового запису Atlassian, під яким створено API-токен;
- `JIRA_API_TOKEN` — API-токен цього облікового запису (звичайний, не «with scopes»):
  <https://id.atlassian.com/manage-profile/security/api-tokens> → **Create API token**.

Через GitHub CLI (токен вводиться в інтерактивному запиті й не потрапляє в історію оболонки):

```bash
gh secret set JIRA_EMAIL --repo iklena/ai-api-testing --body "<email акаунта Atlassian>"
gh secret set JIRA_API_TOKEN --repo iklena/ai-api-testing
```

**Ручна перевірка логіки gate:** **Actions** → **AI testing. API regression (Newman)** → **Run workflow** →
увімкніть **jira_gate**; або

```bash
gh workflow run "AI testing. API regression (Newman)" --repo iklena/ai-api-testing -f jira_gate=true
```

Результат дивіться в **Summary** запуску. Без секретів такий запуск має впасти з повідомленням про відсутні секрети.

**Важливо знати:**

- Статус `Fixed` має існувати в Jira. Якщо такого статусу немає, пошук поверне `400`, і gate впаде з поясненням.
- Проєкт, лейбл і статус задано змінними `JIRA_PROJECT`, `JIRA_LABEL` і `JIRA_STATUS` у кроці `jira-gate`
  у `.github/workflows/newman.yml`; тікети інших проєктів регресію не запускають.
- Розклад працює лише з файлу в гілці за замовчуванням (`main`), а GitHub може запускати його із затримкою.
- У публічному репозиторії GitHub вимикає scheduled-workflows після 60 днів без активності в репозиторії;
  тоді їх треба ввімкнути у вкладці **Actions**.

### Одноразове налаштування GitHub Pages

Workflow не вміє вмикати Pages сам, це робиться один раз у репозиторії:

1. **Settings** → **Pages**.
2. У розділі **Build and deployment** у полі **Source** оберіть **GitHub Actions**.

Поки Pages не ввімкнено, job `publish-report` падатиме; job `newman` і артефакти від цього не залежать.

## Примітки

- Petstore — публічна демо-служба: вона спільна, може бути повільною або тимчасово недоступною.
- Для самих запитів до Petstore автентифікація не потрібна. Секрети Jira потрібні тільки для `jira-gate`
  (щотижневий запуск і ручний запуск із `jira_gate`).
