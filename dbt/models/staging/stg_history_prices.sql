-- Cleaned price changes from the monthly history files.
-- One row = one price change at one station for one fuel type.
-- Covers all of NSW: the Greater Sydney filter happens in reporting.

with source as (

    select * from {{ source('raw', 'fuel_price_history') }}

),

renamed as (

    -- Consistent snake_case names; tidy spaces; standardise case
    select
        -- Collapse repeated spaces, so "Shell Reddy  Express" and
        -- "Shell Reddy Express" give the same station_key
        regexp_replace(trim(ServiceStationName), r'\s+', ' ')   as station_name,
        regexp_replace(trim(Address), r'\s+', ' ')              as address,
        upper(trim(Suburb))        as suburb,
        trim(Postcode)             as postcode,
        regexp_replace(trim(Brand), r'\s+', ' ')                as brand,
        upper(trim(FuelCode))      as fuel_code,
        PriceUpdatedDate           as price_updated_at,   -- Sydney local time
        Price                      as price_cpl,          -- cents per litre
        source_file,
        loaded_at
    from source

),

deduplicated as (

    -- Remove exact duplicate rows (18 in the 24 in-scope files)
    select distinct * from renamed

),

final as (

    select
        -- History files have no station code, so build one from name + address
        to_hex(md5(concat(lower(d.station_name), '|', lower(d.address)))) as station_key,
        d.station_name,
        d.address,
        -- Fix known misspellings (suburb_corrections seed)
        coalesce(c.correct_spelling, d.suburb) as suburb,
        d.postcode,
        d.brand,
        d.fuel_code,
        d.price_updated_at,
        date(d.price_updated_at) as price_date,
        d.price_cpl,

        -- Flags (rows are kept, never deleted)
        d.fuel_code in ('E10', 'U91', 'P95', 'P98', 'DL', 'PDL')
            and d.price_cpl < 100      as is_outlier,   -- likely typo, e.g. 55.9 for 155.9
        d.fuel_code != 'EV'            as is_fuel,      -- EV is charging, not fuel

        d.source_file,
        d.loaded_at
    from deduplicated as d
    left join {{ ref('suburb_corrections') }} as c
        on c.wrong_spelling = d.suburb

)

select * from final
