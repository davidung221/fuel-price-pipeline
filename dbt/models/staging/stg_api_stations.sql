-- Stations from the daily API snapshots, cleaned.
-- One row = one station, with its details from the latest snapshot it appeared in.
-- Covers all of NSW: the Greater Sydney filter happens in reporting.

with source as (

    select * from {{ source('raw', 'api_stations') }}

),

ranked as (

    select
        *,
        -- 1 = this station's most recent snapshot
        row_number() over (partition by code order by snapshot_date desc) as recency_rank,
        min(snapshot_date) over (partition by code) as first_seen_snapshot,
        max(snapshot_date) over (partition by code) as last_seen_snapshot
    from source

),

latest as (

    -- Keep only each station's most recent details
    select * from ranked
    where recency_rank = 1

),

cleaned as (

    select
        trim(code)                                      as station_code,
        trim(stationid)                                 as station_id,
        trim(brandid)                                   as brand_id,
        -- Collapse repeated spaces ("Shell Reddy  Express" -> "Shell Reddy Express")
        regexp_replace(trim(brand), r'\s+', ' ')        as brand,
        regexp_replace(trim(name), r'\s+', ' ')         as station_name,
        regexp_replace(trim(address), r'\s+', ' ')      as address,
        isAdBlueAvailable                               as is_adblue_available,
        first_seen_snapshot,
        last_seen_snapshot
    from latest

),

parsed as (

    select
        *,
        -- Tidy a copy of the address for splitting (the original is kept for display):
        --   remove a trailing ", AU" and a comma before the state ("Uralla, NSW 2358")
        regexp_replace(
            regexp_replace(address, r'(?i),\s*AU$', ''),
            r'(?i),\s*(NSW|ACT)\s+(\d{4})$', r' \1 \2')                   as address_for_split
    from cleaned

),

split as (

    select
        *,
        regexp_extract(address_for_split, r'(\d{4})$')                    as postcode,
        -- Usual format "street, SUBURB NSW 2257": suburb = text after the last comma
        upper(trim(regexp_extract(address_for_split,
              r'(?i),\s*([^,]+?)(?:\s+(?:NSW|ACT))?\s+\d{4}$')))         as suburb_from_comma,
        -- Address without state and postcode, used for matching below
        upper(trim(regexp_replace(address_for_split,
              r'(?i)\s*(?:NSW|ACT)?\s*\d{4}$', '')))                      as address_before_postcode
    from parsed

),

known_suburbs as (

    -- Suburb + postcode pairs we already know: from addresses that split normally,
    -- and from the history files (which have a separate suburb column).
    -- Uses the history spelling BEFORE corrections, so a misspelt address
    -- (e.g. "Glenn Innes") can still be matched, then corrected below.
    select distinct suburb_from_comma as suburb, postcode
    from split
    where suburb_from_comma is not null

    union distinct

    select distinct upper(trim(Suburb)) as suburb, trim(Postcode) as postcode
    from {{ source('raw', 'fuel_price_history') }}
    where Suburb is not null

),

matched as (

    -- Addresses with no comma (e.g. "275 PACIFIC HWY Hornsby NSW 2077"):
    -- find known suburbs for the same postcode that the address ENDS with.
    -- If several match ("TAMWORTH", "WEST TAMWORTH"), the longest wins.
    select
        s.station_code,
        k.suburb,
        row_number() over (partition by s.station_code
                           order by length(k.suburb) desc) as match_rank
    from split as s
    join known_suburbs as k
        on k.postcode = s.postcode
       and ends_with(concat(' ', s.address_before_postcode), concat(' ', k.suburb))
    where s.suburb_from_comma is null

),

final as (

    select
        s.station_code,
        s.station_id,
        s.brand_id,
        s.brand,
        s.station_name,
        s.address,
        -- Fix known misspellings (suburb_corrections seed)
        coalesce(c.correct_spelling, s.suburb_from_comma, m.suburb)  as suburb,
        c.correct_spelling is not null                  as is_suburb_corrected,
        case
            when s.suburb_from_comma is not null then 'address'
            when m.suburb is not null then 'matched'
        end                                             as suburb_source,  -- how the suburb was found
        s.postcode,
        s.is_adblue_available,
        s.first_seen_snapshot,
        s.last_seen_snapshot,
        -- False if the station has dropped out of the API (e.g. closed)
        s.last_seen_snapshot = (select max(snapshot_date) from source) as is_active

        -- latitude and longitude are left out (kept in raw if ever needed)
    from split as s
    left join matched as m
        on m.station_code = s.station_code
       and m.match_rank = 1
    left join {{ ref('suburb_corrections') }} as c
        on c.wrong_spelling = coalesce(s.suburb_from_comma, m.suburb)

)

select * from final
