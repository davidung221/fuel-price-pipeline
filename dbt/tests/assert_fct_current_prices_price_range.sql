-- Warns if a usable current price is outside a realistic range (cents per litre).
-- LPG and E85 can be much cheaper than petrol, so they have a lower minimum.
{{ config(severity='warn') }}

select station_code, station_name, fuel_code, price_cpl
from {{ ref('fct_current_prices') }}
where is_usable
  and (
        (fuel_code in ('LPG', 'E85')     and price_cpl not between 50 and 500)
     or (fuel_code not in ('LPG', 'E85') and price_cpl not between 100 and 500)
  )
