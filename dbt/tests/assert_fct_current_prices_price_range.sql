-- Warns if a usable current price is outside a realistic range (cents per litre).
-- LPG is normally cheaper, so it has its own range.
{{ config(severity='warn') }}

select station_code, station_name, fuel_code, price_cpl
from {{ ref('fct_current_prices') }}
where is_usable
  and (
        (fuel_code = 'LPG'  and price_cpl not between 50 and 300)
     or (fuel_code != 'LPG' and price_cpl not between 100 and 500)
  )
