-- Fails if any station + fuel + day appears more than once in fct_daily_prices
select
    station_key,
    fuel_code,
    price_date,
    count(*) as row_count
from {{ ref('fct_daily_prices') }}
group by station_key, fuel_code, price_date
having count(*) > 1
