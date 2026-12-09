# Eval Framework + ADR — контур оцінювання PayPilot

**Система:** PayPilot · **Дата:** 2026-12-09 · **Мандат:** Ship it · **Автор:** Iryna Kostiukova · **Репозиторій ДЗ:** ✍️ \<посилання\> · **Коміт кіта:** `5db4dd0` · **Стенд:** `74f1995`, профіль `clean`, агент ✍️ \<`LLM_MODEL` зі `.env` стенду\> · **`JUDGE_MODEL`:** не задано — щоденний шар суддю не викликає (`judge_model: not-used` в усіх записах)

---

## Прогноз перед кроком 1

| Що прогнозуєте | Зараз | Після лабораторної |
| --- | --- | --- |
| Скільки команд ви запускаєте руками, щоб отримати повну картину по наборах L03–L11 | ✍️ | 1 (`docker compose run --rm eval`: 7 наборів + unit-тести L11) |
| Скільки з шести полів версії у вашому останньому звіті кажуть правду | ✍️ | 6 з 6 (`prompt_version` — з тексту промпту, `set_hash` — по вмісту вибраних кейсів) |

**Що змінилося і що це означає (одне речення):** ✍️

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

**Шум:** еталонний — 1 кейс із 71 на щоденному шарі між двома прогонами на однакових умовах (власний повтор не робила).

**Що змінилося між прогонами (одне речення):** на однаковому `set_hash` і профілі `clean` заміна `base.v1` на `base.v4` не змінила вердикт жодного з 71 кейсу (65/6 в обох), а це менше за шум в 1 кейс, тож на щоденному шарі різниці між промптами не видно.

**Хвилини від «прогін завершився» до «я знаю, які кейси змінили вердикт»:** вручну, читаючи JSON (крок 4) — ✍️ хв · з `--compare` (крок 6) — ✍️ хв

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

**Знахідки в наборі:** ✍️ (необов'язково)

**Відповідь агента з `D26`** *(перші 200 символів)*: `The dispute for transaction TX-0601 is now open (dispute ID: 1, status: open).  - **Reason:** Goods not received - **Eligibility:** Passed all checks (reason code, transaction status, 90-day window) -`

**Ще одна пара джерел PayPilot, де можливий клас «кожен правий, разом ні»:** ✍️ (необов'язково)

---

## 6. Один запуск на чистому клоні

| Пункт контракту запуску | Як перевірили | Виконується? |
| --- | --- | --- |
| Нічого не питає з клавіатури | ⏳ | |
| Усе, що змінюється, бере зі змінних оточення: `SET`, `GATE`, `CASE`, `PROFILE`, `DEFECTS`, `JUDGE_MODEL` | `env()` у `run_eval.py`, `environment:` у `docker-compose.yml`; `argparse` — лише `--dry-run` і `--compare` | так |
| Пише запис у `reports/` з усіма шістьма полями версії | ⏳ | |
| Повертає ненульовий код, якщо впала хоч одна перевірка | `D26`: exit 1; повний прогін з 6 FAIL: exit 1; `clean SET=l12`: exit 0 | так |
| `--dry-run` рахує кейси й виклики без витрат | вивід закінчується `нічого не викликано`, запису не створює | так |

⏳ — заповнюється після чистого клону.

---

## 7. ADR

| № | Межа | Рішення (одне речення) | Файл | Статус |
| --- | --- | --- | --- | --- |
| ADR-001 | dataset ↔ runner | ✍️ | `adr/ADR-001-….md` | ✍️ |
| ADR-002 | runner ↔ assertions | ✍️ | `adr/ADR-002-….md` | ✍️ |
| ADR-003 | assertions ↔ рушії | ✍️ | `adr/ADR-003-….md` | ✍️ |

**Перевірка трьох рядків документа рішення:**

| ADR | Що обміняли (мінус у Consequences) | Чого не робимо (Alternatives) | За яких умов переглянемо |
| --- | --- | --- | --- |
| ADR-001 | ✍️ | ✍️ | ✍️ |
| ADR-002 | ✍️ | ✍️ | ✍️ |
| ADR-003 | ✍️ | ✍️ | ✍️ |

### Периметр асистента (окремий рядок, не ADR)

| Асистент може змінювати | Асистент не змінює |
| --- | --- |
| `run_eval.py` (функції кроків 2–6), `eval-framework.md` (числа з записів прогонів), `reports/` (лише через запуск контуру), локальний override стенду поза репозиторієм | `sets/`, `base.v1.md` і `base.v4.md` (лише перемикання монтуванням), `tests/test_steps.py`, `adr/`, код стенду, кіт L11 |

---

## 8. Декларація використання AI і готовність до каскаду

**Декларація AI:** ✍️

**Готовність до каскаду (chain-ready):** ⏳

**Додатки:** `run_eval.py` · `reports/run-20261209T192648Z.json` (v1) · `reports/run-20261209T193219Z.json` (v4) · `reports/run-20261209T193258Z.json` (`SET=l12`, clean) · `reports/run-20261209T193310Z.json` (D26) · ⏳ (чистий клон) · `adr/`
