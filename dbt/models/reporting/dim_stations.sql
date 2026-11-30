-- Station dimension: one row per station from the FuelCheck API.
-- Adds Greater Sydney and SA4 region from the postcode seed, and whether the
-- station currently sells fuel (some API "stations" are EV chargers only).
-- Keeps all of NSW, with a flag; the fact tables filter to Greater Sydney.

with stations as (

    select * from {{ ref('stg_api_stations') }}

),

sydney_postcodes as (

    select * from {{ ref('greater_sydney_postcodes') }}

),

current_fuel as (

    -- How many fuel types each station has in the latest snapshot (EV excluded)
    select
        station_code,
        count(distinct fuel_code) as fuel_types_available
    from {{ ref('stg_api_prices') }}
    where is_current and is_fuel
    group by station_code

),

final as (

    select
        s.station_code,
        s.station_name,
        s.brand,
        s.address,
        s.suburb,
        s.postcode,
        p.sa4_name,
        p.postcode is not null                       as is_greater_sydney,
        coalesce(f.fuel_types_available, 0)          as fuel_types_available,
        coalesce(f.fuel_types_available, 0) > 0      as has_fuel,   -- false = EV only / no prices
        s.is_adblue_available,
        s.is_active,
        s.first_seen_snapshot,
        s.last_seen_snapshot
    from stations as s
    left join sydney_postcodes as p
        on p.postcode = s.postcode
    left join current_fuel as f
        on f.station_code = s.station_code

)

select * from final
