-- Current fuel prices for Greater Sydney, from the latest API snapshot.
-- One row = one station + one fuel type, as it stands now.
-- Answers "where is fuel cheapest today?"

with current_prices as (

    -- Latest snapshot only; fuel only (EV entries are almost all 0)
    select * from {{ ref('stg_api_prices') }}
    where is_current and is_fuel

),

stations as (

    -- Active Greater Sydney fuel stations
    select * from {{ ref('dim_stations') }}
    where is_greater_sydney and has_fuel and is_active

),

with_station_age as (

    select
        p.*,
        -- Days since the STATION last changed any fuel (smallest age across its fuels)
        min(p.price_age_days) over (partition by p.station_code) as station_days_since_change
    from current_prices as p
    join stations as s
        on s.station_code = p.station_code

),

flagged as (

    select
        *,
        -- Same two-part rule as fct_daily_prices
        station_days_since_change > 7 or price_age_days > 30          as is_stale,
        not (station_days_since_change > 7 or price_age_days > 30)
            and not is_outlier                                        as is_usable
    from with_station_age

),

with_average as (

    select
        *,
        -- Sydney average for this fuel, from usable prices only
        avg(if(is_usable, price_cpl, null)) over (partition by fuel_code) as sydney_avg_price_cpl
    from flagged

),

final as (

    select
        a.station_code,
        s.station_name,
        s.brand,
        s.address,
        s.suburb,
        s.postcode,
        s.sa4_name,
        a.fuel_code,
        a.price_cpl,
        a.price_updated_at,
        a.price_age_days,
        a.station_days_since_change,
        a.is_stale,
        a.is_outlier,
        a.is_usable,                                    -- use these rows for "cheapest now"
        round(a.sydney_avg_price_cpl, 1)                as sydney_avg_price_cpl,
        round(a.price_cpl - a.sydney_avg_price_cpl, 1)  as price_vs_sydney_avg_cpl,  -- negative = cheaper
        a.last_seen_snapshot                            as snapshot_date
    from with_average as a
    join stations as s
        on s.station_code = a.station_code

)

select * from final
