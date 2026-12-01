-- Daily fuel prices for Greater Sydney, from the history files.
-- One row = one station + one fuel type + one day, with the price in effect that day.
--
-- History records price CHANGES, so days without a change have no rows.
-- This model fills those days with the last known price ("fill forward").

with changes as (

    -- Real fuel prices only: outliers (likely typos) are left out here,
    -- so a typo can never become a day's price
    select station_key, fuel_code, price_updated_at, price_date, price_cpl
    from {{ ref('stg_history_prices') }}
    where is_fuel and not is_outlier

),

daily_changes as (

    -- Step 1: one row per station + fuel + day that had at least one change
    select
        station_key,
        fuel_code,
        price_date,
        -- Closing price: the price with the latest update time that day
        max_by(price_cpl, price_updated_at) as closing_price,
        min(price_cpl) as day_min_price,
        max(price_cpl) as day_max_price,
        count(*)       as changes_that_day
    from changes
    group by station_key, fuel_code, price_date

),

calendar as (

    -- Step 2: one row per day, from the first to the last day in the history
    select price_date
    from unnest(generate_date_array(
        (select min(price_date) from changes),
        (select max(price_date) from changes)
    )) as price_date

),

ranked_details as (

    -- Each station's latest name, brand, suburb and postcode in the history
    select
        station_key, station_name, brand, suburb, postcode,
        row_number() over (partition by station_key order by price_updated_at desc) as recency_rank
    from {{ ref('stg_history_prices') }}

),

sydney_stations as (

    -- Keep Greater Sydney stations only (postcode seed); add SA4 region
    select
        d.station_key, d.station_name, d.brand, d.suburb, d.postcode,
        p.sa4_name
    from ranked_details as d
    join {{ ref('greater_sydney_postcodes') }} as p
        on p.postcode = d.postcode
    where d.recency_rank = 1

),

first_change as (

    -- The first day each station + fuel has a known price
    select station_key, fuel_code, min(price_date) as first_price_date
    from daily_changes
    group by station_key, fuel_code

),

spine as (

    -- Step 3: every Sydney station + fuel gets every day from its first known price
    select f.station_key, f.fuel_code, c.price_date
    from first_change as f
    join sydney_stations as s
        on s.station_key = f.station_key
    join calendar as c
        on c.price_date >= f.first_price_date

),

filled as (

    -- Step 4: fill forward. For each station + fuel, take the most recent
    -- non-blank closing price up to and including that day
    select
        sp.station_key,
        sp.fuel_code,
        sp.price_date,
        last_value(dc.closing_price ignore nulls) over w  as price_cpl,
        last_value(dc.price_date ignore nulls) over w     as last_change_date,
        dc.day_min_price,
        dc.day_max_price,
        coalesce(dc.changes_that_day, 0)                  as changes_that_day
    from spine as sp
    left join daily_changes as dc
        on  dc.station_key = sp.station_key
        and dc.fuel_code   = sp.fuel_code
        and dc.price_date  = sp.price_date
    window w as (
        partition by sp.station_key, sp.fuel_code   -- separately for each station + fuel
        order by sp.price_date                       -- in date order
        rows between unbounded preceding and current row
    )

),

with_age as (

    select
        *,
        date_diff(price_date, last_change_date, day) as days_since_change
    from filled

),

with_station_age as (

    -- Days since the STATION changed any fuel: the smallest age across its fuels that day
    select
        *,
        min(days_since_change) over (partition by station_key, price_date) as station_days_since_change
    from with_age

),

final as (

    -- Step 5: add station details and day of week; flag stale prices
    select
        f.station_key,
        s.station_name,
        s.brand,
        s.suburb,
        s.postcode,
        s.sa4_name,
        f.fuel_code,
        f.price_date,
        format_date('%a', f.price_date)                        as day_of_week,         -- Mon, Tue...
        cast(format_date('%u', f.price_date) as int64)        as day_of_week_number,  -- 1 = Monday ... 7 = Sunday
        f.price_cpl,
        f.day_min_price,     -- blank on days with no change
        f.day_max_price,
        f.changes_that_day,
        f.days_since_change,
        f.station_days_since_change,
        -- Stale if the station has stopped reporting (no change to ANY fuel for 7+ days)
        -- or this fuel hasn't changed for over 60 days (e.g. no longer sold).
        -- 60 chosen after testing 30/60/90: keeps most valid diesel prices.
        f.station_days_since_change > 7 or f.days_since_change > 60   as is_stale
    from with_station_age as f
    join sydney_stations as s
        on s.station_key = f.station_key

)

select * from final
