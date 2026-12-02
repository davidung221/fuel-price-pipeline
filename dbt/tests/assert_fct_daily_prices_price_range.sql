-- Warns if a daily price is outside a realistic range (cents per litre).
-- Outliers are already excluded from this table, so this catches anything new.
{{ config(severity='warn') }}

select station_key, station_name, fuel_code, price_date, price_cpl
from {{ ref('fct_daily_prices') }}
where (fuel_code = 'LPG'  and price_cpl not between 50 and 300)
   or (fuel_code != 'LPG' and price_cpl not between 100 and 500)
