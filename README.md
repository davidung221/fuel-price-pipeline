# NSW Fuel Price Pipeline

An automated data pipeline that collects NSW fuel prices daily, models them in BigQuery with dbt, and answers a practical question:

> **When and where should Greater Sydney drivers and small fleet businesses buy fuel, and how much does it save?**

## Questions

- Which day of the week is cheapest in Greater Sydney?
- How long is the price cycle, and when does it hit its low point?
- Which suburbs, areas and brands are consistently cheapest?
- Does diesel follow the same pattern as petrol?
- How much can a driver save per tank, and a small fleet per month?
- Where is fuel cheapest right now? (live dashboard page, updated daily)

## Data sources

| Source | Use | Format |
|---|---|---|
| [FuelCheck price history](https://data.nsw.gov.au/data/dataset/fuel-check) (NSW Fair Trading) | Every price change, Nov 2024 – Oct 2026 | Monthly XLSX/CSV files |
| [FuelCheck API](https://api.nsw.gov.au/Product/Index/22) (API NSW) | Current prices, collected daily | JSON API |
| [ABS ASGS allocation files](https://www.abs.gov.au/statistics/standards/australian-statistical-geography-standard-asgs-edition-3/jul2021-jun2026/access-and-downloads/allocation-files) (Edition 3, 2021) | Greater Sydney postcodes and SA4 regions | XLSX |

FuelCheck data is licensed under Creative Commons Attribution Share-Alike 3.0 Australia. ABS data is licensed under Creative Commons Attribution 4.0.

## Pipeline

```
History files (XLSX/CSV) --> Python: profile, combine, load --> raw.fuel_price_history
FuelCheck API            --> Python: extract, check, load   --> raw.api_stations, raw.api_prices
                                                                   |
                                                                   v
                                            dbt: staging (clean) --> reporting (business-ready)
                                                                   |
                                                                   v
                                                           Power BI (planned)

GitHub Actions runs the extract + dbt build 3 times a day (usual final run around 9 pm Sydney time)
```

| Stage | Tool | Status |
|---|---|---|
| Extract | Python (`requests`, `pandas`) | ✅ |
| Load | Google BigQuery (`raw` → `staging` → `reporting`) | ✅ |
| Schedule | GitHub Actions (daily) | ✅ |
| Transform + test | dbt (6 models, 2 seeds, 45 tests) | ✅ |
| Visualise | Power BI | ⬜ |

<!-- Add a screenshot of the dbt lineage graph here: docs/images/dbt_lineage.png -->
![dbt lineage graph](docs/images/dbt_lineage.png)

## BigQuery tables

All in `australia-southeast1` (Sydney).

| Layer | Table | One row = |
|---|---|---|
| raw | `fuel_price_history` | A price change from the history files (2.1M rows) |
| raw | `api_stations` | A station on a snapshot date (~3,300 a day) |
| raw | `api_prices` | A station + fuel price on a snapshot date (~10,500 a day) |
| staging | `stg_history_prices` | A cleaned price change (history) |
| staging | `stg_api_prices` | A cleaned price change (API snapshots grouped into changes) |
| staging | `stg_api_stations` | A station, with suburb and postcode split from the address |
| staging | `greater_sydney_postcodes` (seed) | A Greater Sydney postcode, with its SA4 region (257 rows) |
| staging | `suburb_corrections` (seed) | A suburb misspelling and its fix |
| reporting | `dim_stations` | A station (all NSW, flagged for Greater Sydney) |
| reporting | `fct_daily_prices` | A Greater Sydney station + fuel + day, price filled forward (3.6M rows) |
| reporting | `fct_current_prices` | A Greater Sydney station + fuel, as of the latest snapshot |

Column details, data quality results and modelling decisions: [`docs/data_notes.md`](docs/data_notes.md). Operating and fixing the pipeline: [`docs/runbook.md`](docs/runbook.md).

## Repository structure

```
.github/workflows/
  daily_extract.yml          Daily run: extract, freshness check, dbt build
scripts/
  read_history.py            Read any history file (CSV/XLSX, either header layout)
  profile_history.py         Data quality profile of every history file
  combine_history.py         Combine 24 in-scope months into one Parquet file
  load_history_to_bq.py      Load the combined history into BigQuery
  fuel_api.py                Shared FuelCheck API functions (token, requests)
  test_api.py                First API connection test
  profile_api.py             Field-by-field profile of the API response
  extract_prices.py          Daily extract: API -> checks -> BigQuery
  test_bigquery.py           BigQuery connection test
  build_sydney_postcodes.py  Build the Greater Sydney postcode seed from ABS files
dbt/
  models/staging/            Cleaned models + sources
  models/reporting/          dim_stations, fct_daily_prices, fct_current_prices
  seeds/                     Greater Sydney postcodes, suburb corrections
  tests/                     Custom SQL tests
  macros/                    Dataset naming
docs/
  data_notes.md              Data dictionary, quality checks, decisions
  runbook.md                 What to do when a run fails
  history_profile.csv        Profile results for the history files
data/                        Local data files (not committed)
```

## Key decisions

- **Scope: Greater Sydney, 24 months** (Nov 2024 – Oct 2026), using the official ABS Greater Sydney boundary.
- **Raw stays as received.** All cleaning happens in dbt `staging`, so rules can change without reloading data.
- **Flag, don't delete.** Suspicious prices are flagged (e.g. petrol under 100 c/L) and excluded from reporting, never removed from raw.
- **Time zones standardised:** history files use Sydney time, the API uses UTC; staging converts everything to Sydney time.
- **Fill forward:** history records price *changes*, so each price is carried forward to give a true price per station per day.
- **Stale prices judged per station:** a price is stale if the station hasn't updated any fuel for 7+ days, or this fuel for 60+ days. A per-fuel 7-day rule wrongly discarded half the diesel data.
- **Checks at every stage:** Python checks before loading; dbt tests after every build. Structural tests stop the pipeline, content tests warn.

## Known limitations

- A daily API snapshot captures each station's latest price at that time; multiple changes in one day are only in the monthly history files.
- History files arrive monthly, so `fct_daily_prices` lags by up to about 5 weeks.
- Rebranded stations get a new history `station_key`, so their price history is split in two.
- EV charging entries have almost no real prices (900 of 902 are 0), so EV is excluded.
- The first days of history (1–3 Nov 2024) have fewer stations while prices "warm up"; analysis starts from 4 Nov 2024.
- GitHub can start scheduled runs hours late or skip them, so the pipeline runs 3 times a day; each date keeps its last snapshot of the day. Run times also shift an hour with daylight saving (GitHub schedules use UTC).
