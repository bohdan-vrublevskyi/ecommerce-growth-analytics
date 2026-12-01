# E-commerce Growth Analytics

## Про проєкт

Аналіз поведінки користувачів інтернет-магазину Google Merchandise Store на основі подієвих даних GA4.

Мета проєкту — визначити основні втрати конверсії, дослідити утримання користувачів, порівняти канали залучення та сформувати бізнес-рекомендації.

## Дані та інструменти

- **Джерело:** Google Analytics 4 Sample E-commerce Dataset.
- **Період:** 01.11.2020 – 31.01.2021.
- **Обсяг:** 270 154 користувачі, 360 129 сесій.
- **Інструменти:** BigQuery, GoogleSQL, Google Data Studio (formerly Looker Studio).

## Етапи аналізу

1. **Data Quality** — дослідження структури GA4, перевірка пропусків, дублікатів та ідентифікаторів.
2. **Data Modeling** — підготовка аналітичної таблиці подій.
3. **Funnel Analysis** — послідовна воронка покупок, конверсії, drop-off, сегментація за пристроями, країнами та каналами.
4. **Cohort & Retention Analysis** — тижневі когорти, повернення користувачів, аналіз повторних сесій і покупок.
5. **Marketing & Revenue Analytics** — порівняння каналів залучення, дедуплікація транзакцій, розрахунок Revenue, AOV, ARPU та ARPPU.
6. **Data Visualization** — інтерактивний дашборд у Data Studio.

## Основні результати

| Метрика | Значення |
|---|---:|
| Users | 270 154 |
| Sessions | 360 129 |
| Transactions | 4 466 |
| Revenue | $308 830 |
| Purchase CR | 1,64% |
| AOV | $69,15 |
| ARPU | $1,14 |
| ARPPU | $83,18 |
| View to Purchase CR | 3,61% |
| Week 1 Retention | 3,78% |
| Week 4 Retention | 0,90% |

## Ключові висновки

- 81,33% сесій із переглядом товару не доходять до додавання в кошик — це найбільша втрата конверсії у воронці.
- Weekly Retention знижується з 3,78% на першому тижні до 0,90% на четвертому.
- Користувачі з кількома сесіями становлять 17,53% аудиторії, але 75,61% покупців.
- Google Organic генерує 31,97% виручки. Google CPC має на 13,8% вищий AOV за аналогічної Purchase CR.
- Дедуплікація та виключення транзакцій із невалідними ID зменшили розрахункову виручку на 14,73%.

Детальні висновки, рекомендації та обмеження наведено у [Business Findings](reports/business_findings.md).

## Dashboard

[Відкрити інтерактивний дашборд у Data Studio](https://datastudio.google.com/reporting/646fba1c-20a2-48de-9d5c-c5bade3f5647/page/e8QEG)

### Conversion Funnel

![Conversion Funnel](dashboard/screenshots/01_conversion_funnel.png)

### Conversion Breakdown

![Conversion Breakdown](dashboard/screenshots/02_conversion_breakdown.png)

### Retention Analysis

![Retention Analysis](dashboard/screenshots/03_retention_analysis.png)

### Marketing & Revenue Overview

![Marketing & Revenue Overview](dashboard/screenshots/04_marketing_revenue.png)

## SQL

| Файл | Призначення |
|---|---|
| [01_data_quality.sql](sql/01_data_quality.sql) | Перевірка якості вихідних даних |
| [02_events_model.sql](sql/02_events_model.sql) | Підготовка аналітичної таблиці подій |
| [03_purchase_funnel.sql](sql/03_purchase_funnel.sql) | Воронка покупок та сегментація |
| [04_cohort_retention.sql](sql/04_cohort_retention.sql) | Когортний аналіз та retention |
| [05_acquisition.sql](sql/05_acquisition.sql) | Аналіз каналів залучення |
| [06_revenue_analysis.sql](sql/06_revenue_analysis.sql) | Аналіз виручки та монетизації |
| [07_dashboard_data.sql](sql/07_dashboard_data.sql) | Підготовка даних для дашборду |

## Методологія

- Користувач ідентифікується за `user_pseudo_id`, сесія — за комбінацією `user_pseudo_id` та `ga_session_id`.
- Воронка побудована на рівні сесій із дотриманням послідовності подій. View to Purchase CR — частка сесій із переглядом товару, що пройшли всі етапи воронки до покупки.
- Когорти формуються за тижнем першого зафіксованого `first_visit`. Retention враховує будь-яку активність після початку першого візиту, включно з ним. У матриці `0` означає відсутність активності, `NULL` — неповний період спостереження. Weighted Retention розраховується за повними тижнями, а порівняння фіксованих когорт — за однаковим набором когорт на тижнях 1, 2 і 4.
- Канали залучення визначаються за first-user source/medium: для воронки — з подій `view_item` у межах сесії, для аналізу залучення та виручки — з першої зафіксованої події користувача.
- Purchase CR — частка користувачів із подією `purchase` серед усіх користувачів, незалежно від валідності ID транзакції.
- Revenue розраховується за валідними транзакціями після дедуплікації за парою `(user_pseudo_id, transaction_id)`. Для кожної пари береться максимальна виручка. Відсутні, порожні та `(not set)` ID виключаються після перевірки з урахуванням пробілів.
- AOV — Revenue на дедупліковану валідну транзакцію, ARPU — на користувача, ARPPU — на користувача з валідною транзакцією.

## Відтворення результатів

1. Створити проєкт у Google Cloud та відкрити BigQuery.
2. Створити dataset `analytics` у локації US.
3. Замінити `your-project-id` у SQL-файлах на ідентифікатор власного проєкту.
4. Послідовно виконати SQL-файли від 01 до 07. Кожен зі скриптів `03_purchase_funnel.sql`, `04_cohort_retention.sql` і `06_revenue_analysis.sql` запускати цілком як один скрипт BigQuery, щоб наступні запити мали доступ до створених у ньому тимчасових таблиць.

Джерело даних:

`bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`

Проєкт реалізовано з використанням BigQuery Sandbox без підключення платного білінгу. Необхідно враховувати обмеження Sandbox, зокрема автоматичне видалення створених таблиць через 60 днів.

## Обмеження аналізу

- Вихідні дані знеособлені та частково змінені.
- Період спостереження обмежений трьома місяцями.
- Відсутність рекламних витрат не дозволяє розрахувати CAC, ROAS та ROMI.
- Аналіз source/medium не є повноцінною маркетинговою атрибуцією.
- Виявлені закономірності не доводять причинно-наслідкових зв'язків.