-- Fails if any station + fuel appears more than once in fct_current_prices
select
    station_code,
    fuel_code,
    count(*) as row_count
from {{ ref('fct_current_prices') }}
group by station_code, fuel_code
having count(*) > 1
