# Runbook: Daily Fuel Price Extract

What to check, and what to do when the daily pipeline fails.

## How it runs

| Item | Detail |
|---|---|
| Workflow | `.github/workflows/daily_extract.yml` ("Daily fuel price extract") |
| Schedule | 3 times a day: 02:17, 10:17, 18:17 UTC (1:17 pm, 9:17 pm, 5:17 am Sydney in summer). GitHub may start runs hours late or skip one; the next run covers it |
| Steps | 1. `scripts/extract_prices.py` loads `raw.api_stations`, `raw.api_prices`. 2. `dbt source freshness`. 3. `dbt build` rebuilds `staging` and `reporting` and runs all tests |
| BigQuery | Project location `australia-southeast1`; datasets `raw`, `staging`, `reporting` |
| Secrets | `FUEL_API_KEY`, `FUEL_API_SECRET`, `GCP_PROJECT_ID`, `GCP_SA_KEY` |
| Alerts | GitHub emails the repo owner when a run fails |

## Routine check (weekly, 2 minutes)

```bash
gh run list --workflow=daily_extract.yml --limit 7
```
Runs should show green ticks and the `schedule` event, roughly 3 a day (some may be hours late).

```sql
SELECT snapshot_date, COUNT(*) AS price_rows
FROM `raw.api_prices`
WHERE snapshot_date >= DATE_SUB(CURRENT_DATE('Australia/Sydney'), INTERVAL 7 DAY)
GROUP BY snapshot_date
ORDER BY snapshot_date;
```
There should be one row per day, each with about 10,500 prices.

## When a run fails

1. Open the failed run: **Actions** tab, or `gh run list --workflow=daily_extract.yml --limit 3`.
2. Find the failing lines: open the run on GitHub → **extract** → expand the failed step. (Or `gh run view <run-id> --log | grep -E "PASS|FAIL|removed|Done|Error"`; the CLI doesn't return logs for every run, so use the website if it prints nothing.)
3. Use the table below to find the cause.
4. Fix it, then re-run: `gh workflow run daily_extract.yml`. Re-running is safe: today's rows are replaced, never duplicated.

| Where it failed | Likely cause | Fix |
|---|---|---|
| **Install packages** | Package version problem | Check `requirements.txt` installs locally; update and push |
| **Log in to Google Cloud** | `GCP_SA_KEY` missing, wrong or deleted | Create a new key, update the secret (see below) |
| `401` / `403` from the API | API key or secret wrong or expired | Check the app on api.nsw.gov.au, update the secrets |
| `500` / `503` / timeout from the API | API outage | Wait, then re-run manually the same evening |
| `429` from the API | Too many calls | Check nothing else is using the key; re-run later |
| `FAIL` in pre-load checks | API returned unusual data | Read which check failed. **Nothing was loaded.** Investigate before re-running |
| `KeyError: 'GCP_PROJECT_ID'` | Secret missing or misnamed | `gh secret list`, then re-add it |
| `403 Access Denied` from BigQuery | Service account roles changed | Check it has BigQuery Data Editor and BigQuery Job User |
| **Build and test models**: `ERROR` on a model | SQL or data problem in a dbt model | Run `dbt build` locally to reproduce. Fix the model, push, re-run |
| **Build and test models**: `FAIL` on a test | Structural data problem (duplicate keys, missing values, broken join) | Find the failing rows: `dbt test --select <test_name> --store-failures`. **Raw data is already loaded**; only staging/reporting are affected until fixed |
| `WARN` in the build log | Content check (new fuel code, price out of range, missing suburb) | Doesn't fail the run. Review weekly; fix data or adjust the test (e.g. add a suburb correction) |
| **Check source freshness**: `WARN` on `fuel_price_history` | Over 45 days since the last history load | Load the next monthly history file |

## dbt warnings currently expected

| Warning | Reason |
|---|---|
| `not_null_stg_api_stations_suburb` (2) | Avonside and Rockley addresses have no street, and no known suburb to match. Both regional |

## Missed days

- The API only returns **current** prices, so a missed day can't be re-run later. Re-running the next day creates the next day's snapshot.
- Re-run **before midnight Sydney time** to keep the snapshot for that date.
- The monthly history files still contain every price change, so the gap only affects the daily snapshot table.
- Record missed days here:

| Date | Reason |
|---|---|
| | |

## Pause or resume the schedule

```bash
gh workflow disable daily_extract.yml   # pause
gh workflow enable daily_extract.yml    # resume
```
GitHub pauses schedules in public repos after **60 days with no commits** and emails first. Resume with the enable command, or push any commit.

## Update credentials

**API key or secret** (after regenerating on api.nsw.gov.au):
1. Update `.env`.
2. Re-run the matching `gh secret set` command, e.g.:
   ```bash
   gh secret set FUEL_API_KEY --body "$(grep '^FUEL_API_KEY=' .env | cut -d= -f2-)"
   ```

**Service account key:**
1. Google Cloud console → **IAM & Admin** → **Service Accounts** → `fuel-pipeline-loader` → **Keys** → create a new JSON key.
2. Move it to `~/.config/gcp/fuel-pipeline-key.json` and run `chmod 600` on it.
3. Update the secret:
   ```bash
   python -c "import json, sys; print(json.dumps(json.load(open(sys.argv[1]))))" ~/.config/gcp/fuel-pipeline-key.json | gh secret set GCP_SA_KEY
   ```
4. Run the workflow manually to test, then **delete the old key** in the console.

## Known behaviour

- **Daylight saving:** run times move an hour between summer and winter, because cron uses UTC.
- **Late or skipped runs:** in the first week (26 Nov – 3 Dec 2026), GitHub started scheduled runs 2–13 hours late and skipped one. Running 3 times a day means a late or missing run is covered by the next.
- **Which snapshot a day keeps:** each run deletes and reloads that Sydney day's rows, so a date keeps its **last** run of the day.
- **Station count changes daily** (e.g. 3,282 → 3,290). This is normal: stations open, close or start or stop reporting.
- **Delete-then-append:** if a run fails after deleting today's rows but before loading, today has no rows until the next successful run. Re-run manually.
