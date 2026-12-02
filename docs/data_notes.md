# Data Notes: NSW Fuel Price Pipeline

_Last updated: 2 Dec 2026_

## Source

| Item | Detail |
|---|---|
| Dataset | [FuelCheck price history](https://data.nsw.gov.au/data/dataset/fuel-check) (NSW Fair Trading, via Data.NSW) |
| Licence | Creative Commons Attribution Share-Alike 3.0 Australia |
| Coverage | Aug 2016 onwards, one file per month |
| Published | Monthly, usually early the following month |
| Downloaded | 34 files, Jan 2024 – Oct 2026 (via the Data.NSW CKAN API) |

## Scope decision

- **Using:** Nov 2024 – Oct 2026 (24 months). Jan–Oct 2024 files are kept but filtered out at load.
- **Why:** the project asks when and where to buy fuel *now*. 24 months covers every season twice and many price cycles.
- **Excluded:** 2016–2023. Older files use different layouts and add cleaning effort without much value for current buying decisions.

## Structure

One row = one price change at one station for one fuel type. It is **not** a daily price per station.

| Column | Meaning | Notes |
|---|---|---|
| `ServiceStationName` | Station name | |
| `Address` | Street address | |
| `Suburb` | Suburb | Check for inconsistent case or spelling |
| `Postcode` | Postcode | Store as text, not number |
| `Brand` | Fuel brand | |
| `FuelCode` | Fuel type code | See fuel codes below |
| `PriceUpdatedDate` | When the price changed | Parse as date-time |
| `Price` | Price | Cents per litre |

Verified 19 Nov 2026: all 34 files have exactly these 8 columns.

## Fuel codes

| Code | Fuel | In scope? |
|---|---|---|
| E10 | Ethanol 94 | Yes |
| U91 | Unleaded 91 | Yes |
| P95 | Premium 95 | Yes |
| P98 | Premium 98 | Yes |
| DL | Diesel | Yes (fleets) |
| PDL | Premium diesel | Yes (fleets) |
| LPG | LPG | Optional |
| E85, B20, EV | Other | No |

Verified: the history files have 9 codes (no EV). The API has all 10.

## Format issues found

| # | Issue | Handling |
|---|---|---|
| 1 | **Mixed file types:** 26 XLSX, 8 CSV | Choose the reader by file extension |
| 2 | **Different header rows:** older files have a title in row 1 and headers in row 3; newer files start at row 1 | Detect the header row by finding the first column name |
| 3 | **Inconsistent file names** (e.g. `mar25`, `july2025`, `october2026`; Oct 2026 is XLSX despite the `price_history_checks` name) | Take the month from `PriceUpdatedDate`, not the file name |

## Data quality checks

Profiled 19 Nov 2026 with `scripts/profile_history.py`. Full results: `docs/history_profile.csv`.

| Check | Result |
|---|---|
| Files | 34 (Jan 2024 – Oct 2026), 2,897,626 rows |
| Rows per file | 55k – 155k. Roughly double from Mar 2026 onwards (investigate in analysis) |
| Same columns in all files | Yes |
| Each file covers one month | Yes, after fixing date parsing |
| Bad dates | 0 |
| Blank cells | 0 |
| Duplicate rows | 33 across 5 files. Remove in cleaning |
| Prices over 300 c/L | 0 |
| Prices under 100 c/L | 1,696. Mostly LPG (1,477), which is realistic. 219 in other fuels are likely errors |

**Date formats:** Excel files hold real dates. CSVs use either `2024-07-01 00:04:36` (ISO) or `1/06/2025 0:08` (day-first). `parse_dates` detects which.

**Low price rule:** for E10, U91, P95, P98, DL and PDL, prices under 100 c/L are flagged as outliers. They stay in `raw`, are flagged in `staging` and are excluded from `reporting`. LPG is not flagged.

## FuelCheck API (current prices)

First test on 17 Nov 2026: **3,287 stations, 10,557 prices** in one call to `/FuelPriceCheck/v1/fuel/prices`.

The response has two lists, joined on `prices.stationcode` = `stations.code`.

**`stations`**

| Field | Example | Notes |
|---|---|---|
| `code` | `972` | Join key. Text, not number |
| `name` | United Petroleum Umina | |
| `brand` | United | |
| `address` | 307-313 Ocean Beach Road, UMINA BEACH NSW 2257 | Suburb and postcode are inside the address, not separate fields |
| `location` | latitude, longitude | Not in the history files. Useful for maps |
| `stationid`, `brandid` | | Internal IDs, not needed |
| `isAdBlueAvailable` | False | Useful for diesel fleets |

**`prices`**

| Field | Example | Notes |
|---|---|---|
| `stationcode` | `1` | Join key |
| `fueltype` | `DL` | Same codes as history `FuelCode` |
| `price` | 269.9 | Cents per litre |
| `lastupdated` | 15/11/2026 19:00:27 | Day-first date format |

**API profile (24 Nov 2026, `scripts/profile_api.py`)**

| Check | Result |
|---|---|
| Records | 3,284 stations, 10,532 prices |
| Missing or blank fields | None |
| Prices with no matching station / stations with no prices | 0 / 0 |
| Duplicate station + fuel pairs | 0 |
| Fuel codes | Same 10 as history: B20, DL, E10, E85, EV, LPG, P95, P98, PDL, U91 |
| `code` / `stationid` | Unique per station. Use `code` as the station identifier |
| `name` | Not unique (3,170 names for 3,284 stations). Never join on name |
| `address` | 3,224 unique. Some stations share an address |
| `brand` / `brandid` | 76 each |
| `lastupdated` range | 25 Jun 2018 to 24 Nov 2026. Some "current" prices are years old |
| Time zone of `lastupdated` | UTC (confirmed 24 Nov 2026) |
| Reference data `/lovs` | Returned a 500 server error. Not needed for the core build |

**Handled in staging/reporting** (details under *Modelling decisions* below)
- **EV:** 902 entries, of which 900 are priced 0, most likely meaning "no price reported". Not usable for price comparison, so excluded (`is_fuel = false`). Re-check monthly: if zero prices drop well below the EV count, real EV pricing has started.
- **Stale prices:** handled with a station-level rule (see below).
- **Prices over 300 c/L** appear in the API (max U91 369, DL 381, P98 389, E85 475), but none in the history files. Still to investigate during analysis.

**API vs history files**

| | History files | API |
|---|---|---|
| One row = | A price change | Current price per station per fuel |
| Suburb / postcode | Separate columns | Inside `address` |
| Coordinates | No | Yes |

Each daily API snapshot repeats prices that haven't changed. Keeping only rows where `lastupdated` is new turns snapshots into price changes, matching the history files.

## BigQuery tables

Project location: `australia-southeast1` (Sydney). Datasets: `raw`, `staging`, `reporting`.

| Table | One row = | Loaded by | Load method | Size (first load) |
|---|---|---|---|---|
| `raw.fuel_price_history` | A price change (history files) | `load_history_to_bq.py` | Replace whole table | 2,097,892 rows |
| `raw.api_stations` | A station on a snapshot date | `extract_prices.py` | Delete today's rows, then append | ~3,300 a day |
| `raw.api_prices` | A station + fuel price on a snapshot date | `extract_prices.py` | Delete today's rows, then append | ~10,500 a day |

**Raw rule:** same rows and values as the source. Only tracking columns are added (`source_file`, `snapshot_date`, `loaded_at`), nested `location` is split into `latitude` and `longitude`, and values get proper types. All cleaning happens in `staging`.

**Time zones**
- `fuel_price_history.PriceUpdatedDate`: DATETIME, Sydney local time
- `api_prices.lastupdated`: TIMESTAMP, UTC (confirmed 24 Nov 2026: newest update 05:32 UTC matched a 4:30 pm Sydney run)
- `snapshot_date`: Sydney date of the extract
- Staging converts the API times to Sydney time so both sources match

**Joins:** `api_prices.stationcode` = `api_stations.code`, on the same `snapshot_date`.

## Modelling decisions (dbt)

### Models

| Model | Layer | Built as | One row = |
|---|---|---|---|
| `stg_history_prices` | staging | view | A price change (history), cleaned |
| `stg_api_prices` | staging | view | A price change (API snapshots grouped) |
| `stg_api_stations` | staging | view | A station, latest details |
| `dim_stations` | reporting | table | A station (all NSW, flagged) |
| `fct_daily_prices` | reporting | table | Greater Sydney station + fuel + day |
| `fct_current_prices` | reporting | table | Greater Sydney station + fuel, now |

Staging keeps all of NSW. Reporting facts keep only Greater Sydney.

### Greater Sydney boundary

- Source: ABS ASGS Edition 3 (2021) allocation files `MB_2021_AUST.xlsx` and `POA_2021_AUST.xlsx`, joined on mesh block. Built by `scripts/build_sydney_postcodes.py`.
- Definition: ABS Greater Capital City Statistical Area `1GSYD`, which includes the Central Coast, Blue Mountains, Hawkesbury and Wollondilly, and excludes Newcastle and Wollongong.
- **Rule:** a postcode counts if 50% or more of its mesh blocks are inside.
- Result: **257 postcodes across 15 SA4 regions.**
- Only 9 postcodes straddle the boundary, and none are close to 50%, so the result doesn't depend on the threshold:

| Postcode | Inside | Result |
|---|---|---|
| 2250 | 99.6% | Kept |
| 2785 | 99.1% | Kept |
| 2560 | 98.1% | Kept |
| 2571 | 93.5% | Kept |
| 2259 | 92.8% | Kept |
| 2574 | 87.7% | Kept |
| 2786 | 86.0% | Kept |
| 2787 | 18.8% | Excluded |
| 2330 | 0.2% | Excluded |

### Station identity

- **API:** `station_code` (unique, stable through rebrands).
- **History:** no station code, so `station_key` = hash of cleaned name + address.
- **Space fix:** names like `Shell Reddy  Express` (double space) varied between files. Collapsing repeated spaces merged **61 stations that had been split in two** (2,965 → 2,904 history stations).
- **Rebrands** change the name, so they create a new `station_key`. Brand comparisons are unaffected (each row carries the brand at the time).
- **EV-only sites:** of 1,429 Greater Sydney API "stations", **947** are active fuel stations and **482** have no fuel prices (EV chargers). Facts filter on `is_greater_sydney AND has_fuel`.

### Suburbs (API addresses)

| Method | Stations | How |
|---|---|---|
| After the last comma | 3,265 | `street, SUBURB NSW 2257` |
| Matched | 27 | No comma (e.g. `275 PACIFIC HWY Hornsby NSW 2077`): a known suburb for the same postcode that the address ends with; longest match wins |
| Blank | 2 | Avonside (2628), Rockley (2795): address has no street and no known suburb. Both regional |

- 7 of the 27 matched stations are in Greater Sydney, mostly discount brands (Metro, Astron, OTR). Leaving them blank would have biased suburb rankings.
- **Corrections seed** (`suburb_corrections.csv`): HABBERFIELD → HABERFIELD, LUDDEHHAM → LUDDENHAM, GLENN INNES → GLEN INNES. Found with an `EDIT_DISTANCE` check (≤ 2 letters, same postcode), then confirmed by hand; 3 other flagged pairs were genuinely different suburbs.

### Daily prices (fill forward)

- **Daily price = closing price** (last change of the day), filled forward to days with no change. Day min, max and number of changes are also kept.
- Outliers are excluded **before** calculating, so a typo can't become a day's price.
- **Warm-up:** stations only appear from their first change after 1 Nov 2024. Coverage is low for 1–3 Nov 2024 only (516 stations that partial week vs ~770 after). **Analysis starts 4 Nov 2024.**
- Size: 3.57M rows, 1,153 stations, 5,396 station + fuel pairs.

### Stale rule

A price is **stale** if the station hasn't updated **any** fuel for **more than 7 days**, or **this** fuel hasn't changed for **more than 60 days**.

Why: a per-fuel 7-day rule flagged half of all diesel days, because diesel doesn't follow petrol's weekly price cycle. Tested options (% of days stale):

| Fuel | Per-fuel 7 days | Station rule + 30 | + 60 (chosen) | + 90 | Station rule only |
|---|---|---|---|---|---|
| U91 | 22.3 | 17.4 | 17.1 | 17.1 | 16.9 |
| DL | 50.6 | 34.1 | 31.0 | 30.3 | 27.7 |
| PDL | 36.6 | 16.7 | 13.6 | 13.0 | 12.3 |
| LPG | 87.2 | 68.1 | 53.9 | 44.6 | 7.0 |

- 60 days keeps most valid diesel prices while still catching a fuel that's no longer sold. Petrol is barely affected by the choice.
- Remaining staleness is mainly closed stations and old rebranded keys. LPG prices often don't change for months; LPG isn't in scope.

### Tests

- 45 tests run in every build (nightly in GitHub Actions).
- **Error** (stops the pipeline): unique keys, not null, relationships, one-row-per-key tests.
- **Warn** (logged only): accepted fuel codes, price ranges (100–500 c/L; LPG and E85 50–500), missing suburbs/postcodes.
- Expected warning: the 2 regional stations without a suburb.
