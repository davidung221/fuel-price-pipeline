-- Warns if a daily price is outside a realistic range (cents per litre).
-- Outliers are already excluded from this table, so this catches anything new.
-- LPG and E85 can be much cheaper than petrol, so they have a lower minimum.
{{ config(severity='warn') }}

select station_key, station_name, fuel_code, price_date, price_cpl
from {{ ref('fct_daily_prices') }}
where (fuel_code in ('LPG', 'E85')     and price_cpl not between 50 and 500)
   or (fuel_code not in ('LPG', 'E85') and price_cpl not between 100 and 500)
