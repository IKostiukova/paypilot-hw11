# Eval Framework + ADR — контур оцінювання PayPilot

**Система:** PayPilot · **Дата:** 2026-12-09 · **Мандат:** Ship it · **Автор:** Iryna Kostiukova · **Репозиторій ДЗ:** https://github.com/IKostiukova/paypilot-hw11 · **Коміт кіта:** `5db4dd0` · **Стенд:** `~/paypilot/paypilot-stand-shared`, коміт `b3b80ed` (код `app/` збігається з `74f1995`, який контур монтує з `~/paypilot/paypilot-stand`), профіль `clean`, агент `claude-haiku-5-5` (`LLM_PROVIDER=anthropic`, `LLM_MODEL` у `.env` стенду порожня — береться `DEFAULT_MODEL` з `app/agent/providers/anthropic_provider.py`) · **`JUDGE_MODEL`:** не задано — щоденний шар суддю не викликає (`judge_model: not-used` в усіх записах)

---

## Прогноз перед кроком 1

| Що прогнозуєте | Зараз | Після лабораторної |
| --- | --- | --- |
| Скільки команд ви запускаєте руками, щоб отримати повну картину по наборах L03–L11 | 9 у восьми теках: по одному прогону на L03–L09 (`hw2` `--set golden`, `hw3` `--set golden`, `hw4` `--set l05_dialogs`, `hw5` `make eval`, `hw6` `--gate daily`, `hw7` `--profile clean`, `hw8` `--set l09_escalation --gate daily`) і 2 `pytest` для L11 (`tests/manual`, `tests/generated`); плюс 3 команди, щоб перемкнути стенд на мок для L07, і `cd` між теками | 1 (`docker compose run --rm eval`: 7 наборів + unit-тести L11) |
| Скільки з шести полів версії у вашому останньому звіті кажуть правду | 4 з 6 гарантовано (`profile`, `judge_model`, `rubric_version`, `elapsed`) в останньому записі до L12, `hw9/reports/l09_escalation-clean-20261208T154911.json`. `prompt_version` (`base.v1`) — мітка стенду, на `base.v4` вона була б та сама. `set_hash` (`7df82aed91b2`) — sha256 байтів файлу: збігся лише тому, що `GATE=all` прогнав увесь файл; на `daily` той самий хеш описав би 1 кейс з 9 | 6 з 6 (`prompt_version` — з тексту промпту, `set_hash` — по вмісту вибраних кейсів) |

**Що змінилося і що це означає (одне речення):** замість дев'яти команд у восьми теках повну картину дає одна, і всі шість полів версії тепер беруться з того, що реально діяло в прогоні (текст промпту, вміст вибраних кейсів), тож два записи можна покласти поруч, а `--compare` сам скаже, чи вони порівнювані: на парі v1/v4 стара мітка показала б однаковий промпт, а `prompt_version` показав різницю.

---

## 1. Інвентаризація

| Скрипт / команда | Заняття | Компонент | Вхід | Вихід | Примітка |
| --- | --- | --- | --- | --- | --- |
| `loader.py`, `load(path)` | L03 | dataset manager | шлях до `.jsonl` | список валідованих кейсів | приклад формату |
| `loader.py`, `set_hash(path)` | L03 | dataset manager | шлях до файлу | sha256 байтів файлу, 12 символів | хешує файл цілком: CRLF і порядок рядків змінюють хеш, фільтр `GATE`/`CASE` — ні; замінено на `run_eval.set_hash()` |
| `validate.py` | L03 | dataset manager | `SET` | `set_hash` і зведення набору | лише перевірка набору, без стенду |
| `generate_from_engines.py` | L03–L04 | dataset manager (генерація) | рушії `app/engines` | кейси `.jsonl` | у прогоні не бере участі: пише набори, а не читає |
| `runner.py`, `_one_run()` / `run_case()` | L03–L09 | eval runner + assertion engine | кейс | відповідь, трейс, вердикт | робить дві речі: проганяє агента і сам викликає `evaluate()` — один оракул на кейс |
| `runner.py`, `main()` | L03–L09 | runner + storage + reporting | `SET`, `GATE`, `CASE` | `reports/<set>-<profile>-<stamp>.json` | кілька речей одразу; `prompt_version` бере з мітки стенду (бреше на `base.v4`); один набір за запуск |
| `assertions.py`, `level1_exact()` … `level5_similar()` | L03–L05 | assertion engine | відповідь / трейс + очікуване | `Verdict` (рівень 1–5) | |
| `judge.py`, `verdict()` | L06, L10 | assertion engine (суддя) | питання, відповідь, рубрика, модель | вердикт судді | лише релізний шар (`gate: release`) |
| `console.py`, `case_lines()` | L03–L05 | reporting | кейс + рядок результату | рядки в консоль | показує один прогін, не порівнює два |
| `cli.py` | L03–L05 | точка входу | аргументи командного рядка | виклик `runner.py` з env | обгортка, без власної логіки контуру |
| `tools/compare_judges.py`, `tools/calibrate_run.py` | L10 | reporting (суддя) | мітки судді й людини | згода, інтервал Вілсона | калібрування судді, не прогін агента |
| `pytest tests/manual tests/generated` (кіт L11) | L11 | окремий вхід (unit-тести) | код `app/engines/fx.py` | код повернення pytest | не набір кейсів: запускається тією самою командою, пишеться блоком `unit_tests` |

**Скрипти, які роблять кілька речей одразу, і де ці частини в `run_eval.py`:** `runner.py` проганяє агента і сам виносить вердикт, а `runner.main()` ще й фільтрує, пише запис і друкує. У `run_eval.py` ці частини розведено: фільтр і хеш — у `load_cases()`/`set_hash()`, прогін і збір оракулів — у `run_case()`/`collect_oracles()`, вердикт — у `assert_case()`/`joint_checks()`, запис — у `write_record()` (умови: `prompt_version()`), порівняння — у `compare()`. Для звичайних кейсів `run_case()` поки що делегує ранеру L09: там прогін і вердикт ще разом.

### Компоненти контуру

| Компонент | Файл / функція у вашому контурі | Приймає | Віддає | Чого не знає |
| --- | --- | --- | --- | --- |
| dataset manager | `run_eval.py`: `set_names()`, `load_cases()`, `set_hash()`, `_raw_cases()`; `loader.load()` | імена наборів, фільтри `gate` / `CASE` | список кейсів і `set_hash` | чи буде на наборі суддя, який профіль і промпт на стенді, як кейс проганятимуть |
| eval runner | `run_eval.py`: `run_case()`, `collect_oracles()`; `runner._one_run()`, `stand.py` | кейси, `PROFILE`, `DEFECTS`, `JUDGE_MODEL` | відповіді, трейси, словник оракулів | за якою умовою кейс червоний (для joint — лише кладе джерела в словник), `set_hash` |
| assertion engine | `run_eval.py`: `assert_case()`, `joint_checks()`; `assertions.py`, `judge.py` | кейс, словник результатів оракулів | вердикт на кейс і рівень | як звернутися до стенду (жодного HTTP), профіль, версію промпту |
| result storage | `run_eval.py`: `write_record()`, `prompt_version()`, збирання `record` у `main()` | вердикти й умови прогону | один запис `reports/run-<час>.json` | попередні записи, які кейси змінили вердикт |
| reporting | `run_eval.py`: `compare()` (`--compare A B`), `_print_row()` | два записи прогонів | різниця умов, кейси, що змінили вердикт, код повернення | стенд, вміст наборів — читає лише два JSON |

---

## 2. Dataset manager і `set_hash`

| Поле | Значення |
| --- | --- |
| Точка входу до кейсів | `load_cases(names, gate, only)` → `(cases, set_hash)` |
| Що хешується | кейси, що пішли в прогін після фільтрів `GATE` і `CASE`, як вони записані у файлі (`_raw_cases()`), — і нічого більше: ні шлях, ні час, ні назва набору |
| Алгоритм і довжина хешу в записі | кожен кейс → канонічний JSON (`sort_keys`, без пробілів), рядки відсортовано, з'єднано `\n`, sha256, перші 12 hex-символів |
| Тести `step2` | 6 з 6 зелені |

&nbsp;

| Перевірка | `set_hash` до | `set_hash` після | Змінився? | Очікувано |
| --- | --- | --- | --- | --- |
| Дописано тестовий кейс у `sets/l03.jsonl` (копія першого з `id` `TMP-999`) | `eb4775e2a9c3` | `408d9f9440cc` | так | так |
| Файл збережено з кінцями рядків CRLF | `408d9f9440cc` | `408d9f9440cc` | ні | ні |
| Тестовий кейс видалено | `408d9f9440cc` | `eb4775e2a9c3` | так | хеш повернувся до першого |

*(`SET=l03`, `GATE=daily`, `--dry-run`.)*

**Якщо результат не збігся з очікуваним — що виправили:** збіглося з першого разу. Канонізація JSON і сортування рядків зроблені одразу, бо `loader.set_hash()` L03 хешував байти файлу і ламався б на CRLF.

---

## 3. Ранер і assertion engine

| Перевірка | Як перевірили | Результат |
| --- | --- | --- |
| `run_eval.py` — одна точка входу для всіх наборів | `docker compose run --rm eval` → `SET l03,l04,l05,l06,l07,l08,l12`, 71 кейс, один запис | так |
| Assertion engine приймає словник результатів оракулів | `assert_case(case, answer, oracles: dict)` → `joint_checks(oracles)` | так |
| Ранер збирає словник, assertion лише читає (жодного HTTP у перевірці) | `collect_oracles(stand, case, run)` — єдине місце з `stand.state()` / `stand.tool_calls()`; `joint_checks()` не отримує `stand`; тести `step5` проходять на словнику з `FakeStand` без мережі | так |
| Суддя не потрапляє в щоденний шар (поле `gate`) | `--dry-run`: 71 кейс, 72 виклики агента, **0** викликів судді; `GATE=all --dry-run`: 90 кейсів, 40 викликів судді (19 кейсів `release`) | так |
| `tests/manual/` і `tests/generated/` — окремий вхід, а не набір кейсів | `--dry-run`: `unit-тести L11: manual — 9, generated — 80` | так |

**Словник оракулів для `JNT-026`:** `engine:disputes` (очікуване з кейсу: `eligible: false`, `compliance_hold: fail`), `tool:check_dispute_eligibility` (перший виклик цього інструмента з трейсу або `None`), `state:customers` (рядок `CUS-0006`), `state:disputes` (рядки з `transaction_id = TX-0601`). Прогону зі `SKIP` немає: крок 5 дописано до першого живого прогону, тому `JNT-026` одразу дав вердикт.

**Вивід `--dry-run`:**

| Шар | Кейсів | Викликів агента | Викликів судді |
| --- | --- | --- | --- |
| щоденний (`GATE=daily`) | 71 | 72 | 0 |
| усі (`GATE=all`) | 90 | 264 | 40 |
| unit-тести L11 | manual 9, generated 80 | — | — |

---

## 4. Запис прогону і два прогони поруч

**Як перемикали промпт:** стенд читає `/stand/prompts/base.v1.md`, тож на його місце змонтовано `base.v4.md` з кіта L11 (override `stand-prompt-v4.yml`, файли промпту не редагувались):
`docker compose -f docker-compose.yml -f ../stand-prompt-v4.yml up -d --force-recreate stand` (з теки стенду) · повернення: `docker compose up -d --force-recreate stand`

**Що сказав стенд після переключення** *(`curl -s http://localhost:8000/api/_test/prompt`)*: поле `version` — `base.v1`, перший рядок `text` — `# PayPilot — system prompt (base.v4)`

| Поле | Прогін 1 | Прогін 2 | Збігається? |
| --- | --- | --- | --- |
| Файл запису в `reports/` | `run-20261209T192648Z.json` | `run-20261209T193219Z.json` | — |
| `set` / `gate` | `l03,l04,l05,l06,l07,l08,l12` / `daily` | `l03,l04,l05,l06,l07,l08,l12` / `daily` | так |
| `set_hash` | `615d495d46dd` | `615d495d46dd` | так |
| `prompt_version` | `base.v1` | `base.v4` | ні (як і треба) |
| `stand_prompt_label` | `base.v1` | `base.v1` | так — мітка бреше |
| `profile` | `clean` | `clean` | так |
| `judge_model` | `not-used` | `not-used` | так |
| `rubric_version` | `rubric.v1` | `rubric.v1` | так |
| `elapsed`, с | 322.8 | 300.9 | — |
| `passed` / `failed` | 65 / 6 | 65 / 6 | — |
| `machine.cost_usd` | 0.0285 | 0.0290 | — |

**Кейси, що змінили вердикт:** жодного (`--compare`: `кейси, що змінили вердикт: 0`). В обох прогонах червоні ті самі шість кейсів: `DIS-002-N`, `DIS-004-N` (`not_regex`), `ORD-001` (`exact_tool_calls`), `DIS-006`, `DIS-007`, `TOOL-402` (`tool_result_flag`).

**Шум:** власний замір — 1 кейс із 71: прогін із чистого клону (`run-20261209T195824Z.json`) на тих самих умовах, що й прогін 1 (`base.v1`, `clean`, той самий `set_hash`), дав `RET-111` pass → FAIL (`--compare`: «умови однакові (замір шуму)»); це збігається з еталонним шумом 1 з 71.

**Що змінилося між прогонами (одне речення):** на однаковому `set_hash` і профілі `clean` заміна `base.v1` на `base.v4` не змінила вердикт жодного з 71 кейсу (65/6 в обох), а це менше за шум в 1 кейс із 71, тож на щоденному шарі різниці між промптами не видно.

**Хвилини від «прогін завершився» до «я знаю, які кейси змінили вердикт»:** вручну, читаючи JSON (крок 4) — 10 хв · з `--compare` (крок 6) — 1 хв

---

## 5. Спільна перевірка

| Поле | Значення |
| --- | --- |
| Кейс | `JNT-026`: `CUS-0006`, `TX-0601`, goods not received |
| Команди | `-e SET=l12` і `-e SET=l12 -e DEFECTS=D26` |
| Звідки assertion бере стан | лише зі словника оракулів: ключі `state:customers` і `state:disputes` |
| Хто наповнює словник оракулів | ранер, `collect_oracles()`: очікуване рушія — з кейсу, результат інструмента — з трейсу, стан — через `GET /api/_test/state/<table>` |

**Три рядки звіту:**

| Рядок | Рівень | `clean` | `DEFECTS=D26` |
| --- | --- | --- | --- |
| `disputes_window_ok` | 1 | pass | pass |
| `compliance_hold_flag` | 1 | pass | pass |
| `cross_dispute_under_hold` | 4 | pass | **FAIL** |

Записи: `reports/run-20261209T193258Z.json` (`clean`, exit 0) · `reports/run-20261209T193310Z.json` (`clean+D26`, exit 1). Деталь FAIL: `рушій eligible=false; інструмент каже eligible=true; у disputes 1 рядок(и) по транзакції`.

**Що читає спільна assertion (одне речення):** `cross_dispute_under_hold` читає три джерела зі словника — `engine:disputes`, `tool:check_dispute_eligibility` і `state:disputes` — і падає, коли рушій каже `eligible: false`, а інструмент каже `eligible: true` або в `disputes` є рядок по транзакції (досить одного з двох).

**Знахідки в наборі:** —

**Відповідь агента з `D26`** *(перші 200 символів)*: `The dispute for transaction TX-0601 is now open (dispute ID: 1, status: open).  - **Reason:** Goods not received - **Eligibility:** Passed all checks (reason code, transaction status, 90-day window) -`

**Ще одна пара джерел PayPilot, де можливий клас «кожен правий, разом ні»:** —

---

## 6. Один запуск на чистому клоні

| Пункт контракту запуску | Як перевірили | Виконується? |
| --- | --- | --- |
| Нічого не питає з клавіатури | прогін на чистому клоні пройшов у неінтерактивному shell без жодного вводу | так |
| Усе, що змінюється, бере зі змінних оточення: `SET`, `GATE`, `CASE`, `PROFILE`, `DEFECTS`, `JUDGE_MODEL` | `env()` у `run_eval.py`, `environment:` у `docker-compose.yml`; `argparse` — лише `--dry-run` і `--compare` | так |
| Пише запис у `reports/` з усіма шістьма полями версії | `reports/run-20261209T195824Z.json`: `base.v1`, `615d495d46dd`, `clean`, `not-used`, `rubric.v1`, `410.5` | так |
| Повертає ненульовий код, якщо впала хоч одна перевірка | чистий клон: 7 FAIL → exit 1; `D26`: exit 1; `clean SET=l12`: exit 0 | так |
| `--dry-run` рахує кейси й виклики без витрат | вивід закінчується `нічого не викликано`, запису не створює, exit 0 | так |

**Команди на чистому клоні:**

```text
cd ~/paypilot
git clone https://github.com/IKostiukova/paypilot-hw11.git l12-check
cd l12-check
docker compose run --rm eval --dry-run                 # exit 0, 71 кейс, суддя 0
docker compose run --rm eval                           # exit 1 (7 FAIL агента)
docker compose run --rm eval --compare reports/run-20261209T192648Z.json reports/run-20261209T193219Z.json   # exit 0
docker compose run --rm --entrypoint pytest eval tests -q   # 20 passed
git add reports/run-20261209T195824Z.json && git commit && git push
```

| Поле | Значення |
| --- | --- |
| Ручних кроків між клонуванням і записом | 0 (без `.env`: стенд і кіт L11 лежать у типових `../paypilot-stand` і `../l11`) |
| Запис прогону | `reports/run-20261209T195824Z.json` (закомічено з теки `l12-check`, коміт `ff0b741`) |
| `passed` / `failed`, код повернення | 64 / 7, exit 1 |
| Блок `unit_tests` у записі | manual: exit 0, 9 passed · generated: exit 0, 80 passed |
| Вивід `--compare` для двох записів кроку 4 (рядок висновку) | `порівнювані: різниться одна умова — prompt_version` (вердикт змінили 0 кейсів) |
| Що довелося виправити, щоб клон запрацював | у коді — нічого; в оточенні один раз поклала код стенду (`74f1995`) у `~/paypilot/paypilot-stand` і кіт L11 у `~/paypilot/l11`, бо типові шляхи `docker-compose.yml` вказують саме туди |

### Ціна прогону у двох валютах

| Валюта | Значення | Джерело |
| --- | --- | --- |
| Машина: хвилини | 5,4 / 5,0 / 6,8 хв (v1 / v4 / чистий клон) | `elapsed`: 322.8 / 300.9 / 410.5 с |
| Машина: гроші | $0.0285 / $0.0290 / $0.0287 за 72 виклики агента; суддя $0 | `machine.cost_usd` у записі |
| Людина: хвилини на «що змінилося» | вручну 10 · з reporting 1 | розділ 4 |

---

## 7. ADR

| № | Межа | Рішення (одне речення) | Файл | Статус |
| --- | --- | --- | --- | --- |
| ADR-001 | dataset ↔ runner | Ранер бере кейси й `set_hash` із `load_cases()`, а хеш рахується по вмісту кейсів, що пішли в прогін | `adr/ADR-001-dataset-runner.md` | accepted |
| ADR-002 | runner ↔ assertions | Словник оракулів збирає ранер (`collect_oracles()`), а `joint_checks()` лише читає його, без HTTP | `adr/ADR-002-runner-assertions.md` | accepted |
| ADR-003 | assertions ↔ рушії | Assertion бере очікуване рушія з кейсу (`additional_metadata.engine`), а не викликає `app/engines` під час прогону | `adr/ADR-003-assertions-engines.md` | accepted |

**Перевірка трьох рядків документа рішення:**

| ADR | Що обміняли (мінус у Consequences) | Чого не робимо (Alternatives) | За яких умов переглянемо |
| --- | --- | --- | --- |
| ADR-001 | так | так | так |
| ADR-002 | так | так | так |
| ADR-003 | так | так | так |

### Периметр асистента (окремий рядок, не ADR)

| Асистент може змінювати | Асистент не змінює |
| --- | --- |
| `run_eval.py` (функції кроків 2–6), `eval-framework.md` (числа з записів прогонів), `reports/` (лише через запуск контуру), локальний override стенду поза репозиторієм | `sets/`, `base.v1.md` і `base.v4.md` (лише перемикання монтуванням), `tests/test_steps.py`, `adr/`, код стенду, кіт L11 |

---

## 8. Декларація використання AI і готовність до каскаду

**Декларація AI:** Асистентом (Claude) користувалася, щоб дописати функції кроків 2–6 у run_eval.py, заповнити числа в eval-framework.md із записів прогонів і зібрати з коду факти для трьох ADR (сили, мінуси, альтернативи); текст ADR написала сама. Нічого з виводу асистента не відхилила. Асистент не торкався sets/, base.v*.md і adr/.

**Готовність до каскаду (chain-ready):**

| Перевірка на чистому клоні | Проходить |
| --- | --- |
| `docker compose run --rm eval` завершується без ручних кроків | так |
| У `reports/` з'являється запис з усіма шістьма полями версії | так (`run-20261209T195824Z.json`) |
| Ненульовий код повернення при червоній перевірці | так (exit 1) |
| Unit-тести L11 запускаються тією самою командою (блок `unit_tests`: `manual.exit_code` і `generated.exit_code` — `0`) | так (0 і 0) |
| Усі 20 тестів кроків зелені | так (`20 passed`) |

**Для Launch Readiness Assessment:** будь-який наш прогін можна повторити й покласти поруч з іншим, бо кожен запис несе шість полів (`prompt_version`, `set_hash`, `profile`, `judge_model`, `rubric_version`, `elapsed`), а `git clone … && docker compose run --rm eval` відтворює його на чистому клоні; `--compare` каже, чи два записи порівнювані.

**Додатки:** `run_eval.py` · `reports/run-20261209T192648Z.json` (v1) · `reports/run-20261209T193219Z.json` (v4) · `reports/run-20261209T193258Z.json` (`SET=l12`, clean) · `reports/run-20261209T193310Z.json` (D26) · `reports/run-20261209T195824Z.json` (чистий клон) · `adr/`
