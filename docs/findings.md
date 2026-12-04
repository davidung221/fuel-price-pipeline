# Findings: When and Where to Buy Fuel in Greater Sydney

_Last updated: 4 Dec 2026_

## Ground rules

These apply to every finding unless stated otherwise.

| Rule | Value |
|---|---|
| Area | Greater Sydney (ABS GCCSA boundary), active fuel stations |
| Period | **4 Nov 2024 – 25 Oct 2026: 103 full weeks** (Mon–Sun). Frozen, so findings don't shift as new months load |
| Tables | `reporting.fct_daily_prices` (history), `reporting.fct_current_prices` (now) |
| Fuels in focus | **U91** (regular petrol), **P98** (premium petrol), **DL** (diesel) |
| Prices used | Not stale (station updated any fuel within 7 days, and this fuel within 60 days); outliers excluded |
| Daily price | Closing price (last change of the day), filled forward |
| Sydney average | Simple average across stations for that fuel and day |
| SQL | `dbt/analyses/`. Run with `dbt show --select <name>` |

## Audience and scope

- **Drivers** of private cars.
- **Small fleets of light commercial vehicles** (utes, vans) that refuel at normal retail stations.
- **Out of scope: heavy trucks.** They mostly refuel at depots or truck stops on negotiated or bulk diesel prices, not posted pump prices.

## How savings are shown

From assumption-free to most assumed:

| Level | Calculation | Assumption |
|---|---|---|
| 1. Cents per litre | Price gap from the data | None |
| 2. Per tank | 50 L × gap | 50 L car tank |
| 3. Per vehicle per month | 163 L × gap | ABS average fuel use for a light commercial vehicle |
| 4. Per fleet | Vehicles × level 3 | Chosen by the viewer (dashboard slider) |

**163 L a month:** ABS Survey of Motor Vehicle Use, 12 months to 30 June 2020 (final release): light commercial vehicles averaged 15,300 km a year at 12.8 L/100 km ≈ 1,958 L a year ≈ 163 L a month (own calculation). Caveat: the period overlapped COVID lockdowns, and it's an average across all utes and vans.

---

## Q1. Which day of the week is cheapest?

_Analysis: `q1_cheapest_day_of_week.sql`_

**Method:** each day's Sydney average price compared with the average of its own week, so long-term price changes don't affect the result. Full weeks only.

**Result:** _to do_

**Finding:** _to do_

## Q2. How long is the price cycle, and when is the low point?

_to do_

## Q3. Which suburbs, areas and brands are consistently cheapest?

Suburbs need at least 3 active stations (131 suburbs, 59% of stations). Also ranked: SA4 areas and individual stations (minimum 180 non-stale days).

_to do_

## Q4. Does diesel follow the same pattern as petrol?

_to do_

## Q5. How much can a driver or fleet save?

_to do_

## Q6. Where is fuel cheapest right now?

_to do_

## Open data questions

- Why history row counts roughly double from March 2026.
- Why some API prices are over 300 c/L while the history has none.

## Limitations

- Snapshot and history limitations: see `README.md`.
- Savings are **potential** savings: drivers and fleets can't always choose when or where to refuel.
