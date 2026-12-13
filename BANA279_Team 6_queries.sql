-- ======================================================================================
-- BANA 279 · Section A Team 6 · NYC Citi Bike · all SQL used in our presentation
-- Crescent Zhang, Evan Lerman, Khushboo Sinha, Wendy Gonzalez
--
-- Data: BigQuery public dataset bigquery-public-data.new_york_citibike
--       (citibike_trips: one row per ride, 2013-07 to 2018-05; citibike_stations: today's station list)
-- How to run: paste one query at a time into the BigQuery console (a free sandbox project is enough).
--             Each query is independent. Bytes processed are listed so nobody runs out of the 1 TB monthly quota.
-- Shared rules (all queries unless a note says otherwise):
--   valid rows       starttime IS NOT NULL (5,828,994 rows are empty)
--   analysis window  starttime >= DATETIME '2017-06-01' AND starttime < DATETIME '2018-06-01' (16,951,030 rides)
--   trip length      use tripduration, never stoptime - starttime; for averages keep tripduration BETWEEN 60 AND 10800
--   age              Subscribers only, birth_year >= 1930
--   stations         GROUP BY station ID and show MAX(station name); the stations table can only be joined on name
-- Results in the comments were produced on 2026-11-20 (D0-D3 and M1 on 2026-11-23, D4-D5 on 2026-12-04) in BigQuery project bana279-citibike.
-- ======================================================================================


-- ===== PART 0 · DATA CLEANING (shown on the data-cleaning slide; not counted toward the 5 required queries) ====

-- V1  The lacrimes_t approach from class: compute the trip length ourselves, sort ascending, look at the negatives. All years.
--     Result: the 20 most negative values (-3,487 to -3,256 s) all start in the 1 a.m. hour on 2015-11-01 or 2017-11-05,
--     the nights the clocks fell back. Times are local without a time zone, so we use tripduration, not stoptime - starttime.
--     Bytes processed: 1.19 GB
SELECT starttime, stoptime, tripduration,
       DATETIME_DIFF(stoptime, starttime, SECOND) AS derived_seconds
FROM `bigquery-public-data.new_york_citibike.citibike_trips`
WHERE starttime IS NOT NULL
ORDER BY derived_seconds ASC
LIMIT 20;

-- V2  Funnel and validity checks in the analysis window (Jun 2017 - May 2018).
--     Result: 16,951,030 rides; Subscriber 15,146,532 (89.4%), Customer 1,804,498 (10.6%); 16,919,401 (99.8%) last 60 s - 3 h;
--     31,629 over 3 h (4,474 over a day); 0 under 60 s (Citi Bike removes them before publishing); 49 end before they start;
--     281 computed lengths off by exactly 1 h; birth year missing 1,177,595 (6.9%), before 1930 11,990;
--     gender unknown 1,679,198 (9.9%); 76.3% of start station names exist in today's station list.
--     Bytes processed: 4.33 GB
SELECT
  COUNT(*) AS window_trips,
  COUNTIF(t.usertype = 'Subscriber') AS subscriber,
  COUNTIF(t.usertype = 'Customer') AS customer,
  COUNTIF(t.usertype IS NULL OR t.usertype NOT IN ('Subscriber', 'Customer')) AS usertype_other,
  COUNTIF(t.start_station_id IS NULL OR t.end_station_id IS NULL) AS missing_station,
  COUNTIF(t.tripduration < 60) AS dur_under_60s,
  COUNTIF(t.tripduration > 10800) AS dur_over_3h,
  COUNTIF(t.tripduration > 86400) AS dur_over_1d,
  COUNTIF(t.tripduration BETWEEN 60 AND 10800) AS dur_ok,
  COUNTIF(t.stoptime < t.starttime) AS stop_before_start,
  COUNTIF(ABS(DATETIME_DIFF(t.stoptime, t.starttime, SECOND) - t.tripduration) > 1) AS dur_mismatch,
  COUNTIF(ABS(ABS(DATETIME_DIFF(t.stoptime, t.starttime, SECOND) - t.tripduration) - 3600) <= 1) AS dur_mismatch_1h,
  COUNTIF(t.birth_year IS NULL) AS no_birth_year,
  COUNTIF(t.birth_year < 1930) AS birth_before_1930,
  COUNTIF(EXTRACT(YEAR FROM t.starttime) - t.birth_year > 90) AS age_over_90,
  COUNTIF(t.gender = 'unknown') AS gender_unknown,
  COUNTIF(t.usertype = 'Customer' AND t.birth_year IS NULL) AS customer_no_birth_year,
  COUNTIF(t.usertype = 'Customer' AND t.gender = 'unknown') AS customer_gender_unknown,
  COUNTIF(t.usertype = 'Subscriber' AND t.birth_year >= 1930) AS subscriber_age_usable,
  COUNTIF(t.start_station_id = t.end_station_id) AS round_trips,
  COUNTIF(t.tripduration BETWEEN 60 AND 10800 AND t.start_station_id <> t.end_station_id) AS r1_base,
  COUNTIF(s.name IS NOT NULL) AS start_name_in_stations
FROM `bigquery-public-data.new_york_citibike.citibike_trips` AS t
LEFT JOIN (
  SELECT DISTINCT name
  FROM `bigquery-public-data.new_york_citibike.citibike_stations`
) AS s
  ON t.start_station_name = s.name
WHERE t.starttime >= DATETIME '2017-06-01' AND t.starttime < DATETIME '2018-06-01';

-- V3  Why does stoptime - starttime differ from tripduration? By year, all years.
--     Result: 1,678,814 rows differ by more than 1 s: 1,677,884 are 2015 rows off by 2-59 s, 775 are off by exactly 1 hour,
--     155 others. 119 rows end before they start (70 in 2015, 49 in 2017).
--     Bytes processed: 1.19 GB
SELECT yr,
       COUNT(*) AS trips,
       COUNTIF(ABS(d) <= 1) AS within_1s,
       COUNTIF(ABS(ABS(d) - 3600) <= 1) AS off_by_1h,
       COUNTIF(d BETWEEN 2 AND 59) AS stop_later_2_59s,
       COUNTIF(d BETWEEN -59 AND -2) AS stop_earlier_2_59s,
       COUNTIF(d >= 60 AND ABS(d - 3600) > 1) AS stop_later_60s_plus,
       COUNTIF(d <= -60 AND ABS(d + 3600) > 1) AS stop_earlier_60s_plus,
       COUNTIF(stoptime < starttime) AS stop_before_start
FROM (
  SELECT EXTRACT(YEAR FROM starttime) AS yr, starttime, stoptime,
         DATETIME_DIFF(stoptime, starttime, SECOND) - tripduration AS d
  FROM `bigquery-public-data.new_york_citibike.citibike_trips`
  WHERE starttime IS NOT NULL
)
GROUP BY yr
ORDER BY yr;

-- V4  Which 2015 months store times without seconds?
--     Result: Jan, Feb, Mar and Jun 2015 (1,765,527 rides) have every start and stop time on the minute; they hold all
--     1,677,884 of 2015's 2-59 s mismatches.
--     Bytes processed: 1.19 GB
SELECT FORMAT_DATETIME('%Y-%m', starttime) AS ym,
       COUNT(*) AS trips,
       COUNTIF(EXTRACT(SECOND FROM starttime) = 0 AND EXTRACT(SECOND FROM stoptime) = 0) AS both_on_the_minute,
       COUNTIF(ABS(DATETIME_DIFF(stoptime, starttime, SECOND) - tripduration) BETWEEN 2 AND 59) AS off_2_59s
FROM `bigquery-public-data.new_york_citibike.citibike_trips`
WHERE starttime >= DATETIME '2015-01-01' AND starttime < DATETIME '2016-01-01'
GROUP BY ym
ORDER BY ym;

-- V5  When do the end-before-start trips happen?
--     Result: all 119 start in the 1 a.m. hour of 2015-11-01 (70) or 2017-11-05 (49): daylight-saving fall-back nights.
--     Bytes processed: 810.37 MB
SELECT DATE(starttime) AS start_date,
       EXTRACT(HOUR FROM starttime) AS start_hour,
       COUNT(*) AS trips,
       MIN(DATETIME_DIFF(stoptime, starttime, SECOND)) AS most_negative_seconds
FROM `bigquery-public-data.new_york_citibike.citibike_trips`
WHERE stoptime < starttime
GROUP BY start_date, start_hour
ORDER BY trips DESC
LIMIT 20;

-- V6  Were stations renamed inside the analysis window?
--     Result: 817 start station IDs, 826 names; 10 IDs used two names (213,135 rides, 1.3%). So we group by station ID.
--     Bytes processed: 1.85 GB
WITH pairs AS (
  SELECT start_station_id AS id, start_station_name AS name, COUNT(*) AS trips
  FROM `bigquery-public-data.new_york_citibike.citibike_trips`
  WHERE starttime >= DATETIME '2017-06-01' AND starttime < DATETIME '2018-06-01'
  GROUP BY id, name
)
SELECT
  (SELECT COUNT(DISTINCT id) FROM pairs) AS start_ids,
  (SELECT COUNT(DISTINCT name) FROM pairs) AS start_names,
  (SELECT COUNT(*) FROM pairs) AS id_name_pairs,
  (SELECT COUNT(*) FROM (SELECT id FROM pairs GROUP BY id HAVING COUNT(*) > 1)) AS ids_with_2plus_names,
  (SELECT COUNT(*) FROM (SELECT name FROM pairs GROUP BY name HAVING COUNT(*) > 1)) AS names_with_2plus_ids,
  (SELECT IFNULL(SUM(trips), 0) FROM pairs WHERE id IN (SELECT id FROM pairs GROUP BY id HAVING COUNT(*) > 1)) AS trips_at_renamed_ids;


-- ===== PART 1 · USER ANALYSIS ==============================================================

-- U1  Business question: how many rides per month for each user type? How big is the seasonal swing? (all months, for the trend)
--     Result: 53 months (2016-10 to 2017-03 are missing). Busiest month 2017-10 with 1,897,592 rides; quietest month in the
--     window 2018-01 with 718,994. Customers are 15.1% of rides in Jul 2017 but 3.1% in Jan 2018.
--     Bytes processed: 1,012.28 MB
SELECT EXTRACT(YEAR FROM starttime) AS yr,
       EXTRACT(MONTH FROM starttime) AS mon,
       usertype,
       COUNT(*) AS rides
FROM `bigquery-public-data.new_york_citibike.citibike_trips`
WHERE starttime IS NOT NULL
GROUP BY yr, mon, usertype
ORDER BY yr, mon, usertype;

-- U2  Business question: at what hours do Subscribers and Customers ride on weekdays and weekends?
--     Result: Subscribers on weekdays peak at 8 a.m. and 5-6 p.m. (commuting); on weekends at 1-4 p.m. Customers peak at
--     2-4 p.m. on both. Weekend share of rides: Subscribers 21.2%, Customers 45.5% (all users 23.8%).
--     Bytes processed: 1,012.28 MB
SELECT usertype,
       CASE WHEN EXTRACT(DAYOFWEEK FROM starttime) IN (1, 7) THEN 'Weekend' ELSE 'Weekday' END AS day_type,
       EXTRACT(HOUR FROM starttime) AS hour_of_day,
       COUNT(*) AS rides
FROM `bigquery-public-data.new_york_citibike.citibike_trips`
WHERE starttime >= DATETIME '2017-06-01' AND starttime < DATETIME '2018-06-01'
GROUP BY usertype, day_type, hour_of_day
ORDER BY usertype, day_type, hour_of_day;

-- U3  Business question: how long does each user type ride, and what share goes over 30 minutes?
--     Result: Customers 24.9 min on average, 21.7% over 30 min; Subscribers 12.3 min, 5.8% over 30 min (rides of 1 min - 3 h).
--     Bytes processed: 1.38 GB
SELECT usertype,
       COUNT(*) AS rides,
       ROUND(AVG(tripduration) / 60, 1) AS avg_minutes,
       ROUND(100 * SUM(CASE WHEN tripduration > 1800 THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_over_30_min
FROM `bigquery-public-data.new_york_citibike.citibike_trips`
WHERE starttime >= DATETIME '2017-06-01' AND starttime < DATETIME '2018-06-01'
  AND tripduration BETWEEN 60 AND 10800
GROUP BY usertype
ORDER BY avg_minutes DESC;


-- ===== PART 2 · ROUTES AND STATIONS ========================================================

-- R1  Business question: what are the 10 busiest routes (no round trips), and who rides them? Grouped by station ID.
--     Result: #1 E 7 St & Avenue A -> Cooper Square (ID 3263, renamed during the year) 8,205 rides, 4.4 min, 0.9% Customers.
--     #2 Central Park S & 6 Ave -> 5 Ave & E 88 St 6,178 rides, 24.2 min, 88.4% Customers, 41.6% on weekends.
--     The top 10 together are 51,525 rides, only 0.31% of all non-round trips.
--     Bytes processed: 4.29 GB
SELECT start_station_id,
       end_station_id,
       MAX(start_station_name) AS start_station,
       MAX(end_station_name) AS end_station,
       COUNT(*) AS rides,
       ROUND(AVG(tripduration) / 60, 1) AS avg_minutes,
       ROUND(100 * SUM(CASE WHEN usertype = 'Customer' THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_customer,
       ROUND(100 * SUM(CASE WHEN EXTRACT(DAYOFWEEK FROM starttime) IN (1, 7) THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_weekend
FROM `bigquery-public-data.new_york_citibike.citibike_trips`
WHERE starttime >= DATETIME '2017-06-01' AND starttime < DATETIME '2018-06-01'
  AND tripduration BETWEEN 60 AND 10800
  AND start_station_id <> end_station_id
GROUP BY start_station_id, end_station_id
ORDER BY rides DESC
LIMIT 10;

-- R2  [JOIN] Business question: which busy stations have the most departures per dock? (dock-expansion candidates)
--     Result: Great Jones St 3,290 departures per dock per year (23 docks), Pier 40 - Hudson River Park 2,385 (23 docks),
--     Cleveland Pl & Spring St 2,288 (33), E 23 St & 1 Ave 1,968 (27). Docks are today's (stations table as of 2026-11-19);
--     joining on name covers 64 of the 87 busy stations (S1).
--     Bytes processed: 1.45 GB
SELECT t.start_station_name AS station,
       COUNT(*) AS departures,
       s.capacity AS current_capacity,
       ROUND(COUNT(*) / NULLIF(s.capacity, 0), 0) AS departures_per_dock
FROM `bigquery-public-data.new_york_citibike.citibike_trips` AS t
INNER JOIN (
  SELECT name, MAX(capacity) AS capacity
  FROM `bigquery-public-data.new_york_citibike.citibike_stations`
  GROUP BY name
) AS s
  ON t.start_station_name = s.name
WHERE t.starttime >= DATETIME '2017-06-01' AND t.starttime < DATETIME '2018-06-01'
GROUP BY station, current_capacity
HAVING COUNT(*) >= 50000
ORDER BY departures_per_dock DESC
LIMIT 10;

-- R3  [Subquery] Business question: which stations have more departures than the average station? Grouped by station ID.
--     Result: 299 of 817 stations are above the average of 20,748 departures and carry 76.4% of all departures.
--     #1 Pershing Square North with 163,962 (about 449 a day), 1.5 times #2.
--     Bytes processed: 1.85 GB
SELECT start_station_id,
       MAX(start_station_name) AS station,
       COUNT(*) AS departures,
       COUNT(*) OVER () AS n_above_avg
FROM `bigquery-public-data.new_york_citibike.citibike_trips`
WHERE starttime >= DATETIME '2017-06-01' AND starttime < DATETIME '2018-06-01'
GROUP BY start_station_id
HAVING COUNT(*) > (
  SELECT AVG(departures)
  FROM (
    SELECT start_station_id, COUNT(*) AS departures
    FROM `bigquery-public-data.new_york_citibike.citibike_trips`
    WHERE starttime >= DATETIME '2017-06-01' AND starttime < DATETIME '2018-06-01'
    GROUP BY start_station_id
  )
)
ORDER BY departures DESC;

-- R4  [FULL OUTER JOIN + subqueries] Business question: on weekday mornings, which stations lose the most bikes?
--     Departures counted by starttime, arrivals by stoptime, Mon-Fri 7:00-9:59. Grouped by station ID.
--     Result: #1 E 7 St & Avenue A -15,203 for the year (about -58 per weekday morning over 261 weekdays).
--     Bytes processed: 3.7 GB
SELECT COALESCE(d.station_id, a.station_id) AS station_id,
       COALESCE(d.station, a.station) AS station,
       IFNULL(d.departures, 0) AS departures,
       IFNULL(a.arrivals, 0) AS arrivals,
       IFNULL(a.arrivals, 0) - IFNULL(d.departures, 0) AS net_flow
FROM (
  SELECT start_station_id AS station_id, MAX(start_station_name) AS station, COUNT(*) AS departures
  FROM `bigquery-public-data.new_york_citibike.citibike_trips`
  WHERE starttime >= DATETIME '2017-06-01' AND starttime < DATETIME '2018-06-01'
    AND EXTRACT(DAYOFWEEK FROM starttime) BETWEEN 2 AND 6
    AND EXTRACT(HOUR FROM starttime) BETWEEN 7 AND 9
  GROUP BY station_id
) AS d
FULL OUTER JOIN (
  SELECT end_station_id AS station_id, MAX(end_station_name) AS station, COUNT(*) AS arrivals
  FROM `bigquery-public-data.new_york_citibike.citibike_trips`
  WHERE stoptime >= DATETIME '2017-06-01' AND stoptime < DATETIME '2018-06-01'
    AND EXTRACT(DAYOFWEEK FROM stoptime) BETWEEN 2 AND 6
    AND EXTRACT(HOUR FROM stoptime) BETWEEN 7 AND 9
  GROUP BY station_id
) AS a
  ON d.station_id = a.station_id
ORDER BY net_flow ASC
LIMIT 15;

-- R4b  Same as R4, other end: which stations gain the most bikes on weekday mornings?
--     Result: #1 W 52 St & 6 Ave +32,396 (about +124 per weekday morning).
--     Bytes processed: 3.7 GB
SELECT COALESCE(d.station_id, a.station_id) AS station_id,
       COALESCE(d.station, a.station) AS station,
       IFNULL(d.departures, 0) AS departures,
       IFNULL(a.arrivals, 0) AS arrivals,
       IFNULL(a.arrivals, 0) - IFNULL(d.departures, 0) AS net_flow
FROM (
  SELECT start_station_id AS station_id, MAX(start_station_name) AS station, COUNT(*) AS departures
  FROM `bigquery-public-data.new_york_citibike.citibike_trips`
  WHERE starttime >= DATETIME '2017-06-01' AND starttime < DATETIME '2018-06-01'
    AND EXTRACT(DAYOFWEEK FROM starttime) BETWEEN 2 AND 6
    AND EXTRACT(HOUR FROM starttime) BETWEEN 7 AND 9
  GROUP BY station_id
) AS d
FULL OUTER JOIN (
  SELECT end_station_id AS station_id, MAX(end_station_name) AS station, COUNT(*) AS arrivals
  FROM `bigquery-public-data.new_york_citibike.citibike_trips`
  WHERE stoptime >= DATETIME '2017-06-01' AND stoptime < DATETIME '2018-06-01'
    AND EXTRACT(DAYOFWEEK FROM stoptime) BETWEEN 2 AND 6
    AND EXTRACT(HOUR FROM stoptime) BETWEEN 7 AND 9
  GROUP BY station_id
) AS a
  ON d.station_id = a.station_id
ORDER BY net_flow DESC
LIMIT 15;


-- ===== PART 3 · SUPPORTING CHECKS (numbers quoted on the slides) ===========================

-- S1  For R2: how many busy stations can be matched to today's station list by name?
--     Result: 87 busy stations, 64 matched (73.6%), covering 71.0% of their departures.
--     Bytes processed: 1.45 GB
WITH busy AS (
  SELECT start_station_name AS station, COUNT(*) AS departures
  FROM `bigquery-public-data.new_york_citibike.citibike_trips`
  WHERE starttime >= DATETIME '2017-06-01' AND starttime < DATETIME '2018-06-01'
  GROUP BY station
  HAVING COUNT(*) >= 50000
),
names AS (
  SELECT DISTINCT name
  FROM `bigquery-public-data.new_york_citibike.citibike_stations`
)
SELECT COUNT(*) AS busy_stations,
       COUNTIF(n.name IS NOT NULL) AS matched_stations,
       SUM(b.departures) AS busy_departures,
       SUM(IF(n.name IS NOT NULL, b.departures, 0)) AS matched_departures,
       STRING_AGG(IF(n.name IS NULL, b.station, NULL), '; ' ORDER BY b.departures DESC) AS unmatched_busy_stations
FROM busy AS b
LEFT JOIN names AS n
  ON b.station = n.name;

-- S2  For R2: the 15 busiest departure stations with a LEFT JOIN, to see which ones an INNER JOIN would drop.
--     Result: 7 of the 15 have no station with the same name today (capacity NULL), including #1 Pershing Square North.
--     Bytes processed: 1.45 GB
SELECT t.start_station_name AS station,
       COUNT(*) AS departures,
       s.capacity AS current_capacity,
       ROUND(COUNT(*) / NULLIF(s.capacity, 0), 0) AS departures_per_dock
FROM `bigquery-public-data.new_york_citibike.citibike_trips` AS t
LEFT JOIN (
  SELECT name, MAX(capacity) AS capacity
  FROM `bigquery-public-data.new_york_citibike.citibike_stations`
  GROUP BY name
) AS s
  ON t.start_station_name = s.name
WHERE t.starttime >= DATETIME '2017-06-01' AND t.starttime < DATETIME '2018-06-01'
GROUP BY station, current_capacity
ORDER BY departures DESC
LIMIT 15;

-- S3  When was the stations table captured?
--     Result: 2,519 stations, last_reported up to 2026-11-19 23:58:39 UTC, 75,209 docks, 26 stations with 0 docks.
--     Bytes processed: 39.36 KB
SELECT COUNT(*) AS stations,
       MIN(last_reported) AS min_last_reported,
       MAX(last_reported) AS max_last_reported,
       SUM(capacity) AS docks,
       COUNTIF(capacity = 0) AS zero_capacity_stations
FROM `bigquery-public-data.new_york_citibike.citibike_stations`;

-- S4  How does today's list spell the East Village stations?
--     Result: 'Avenue A' in 2017-18 is 'Ave A' today (e.g., E 7 St & Ave A, 45 docks), one reason name matching misses stations.
--     Bytes processed: 75.92 KB
SELECT name, capacity
FROM `bigquery-public-data.new_york_citibike.citibike_stations`
WHERE REGEXP_CONTAINS(name, r'^E (2|4|7|9|10|12|13) St ')
   OR REGEXP_CONTAINS(name, r'(?i)(FDR|Great Jones|Pershing|Broadway & E 22|Grand Army|Chambers)')
ORDER BY name;

-- S5  For R4 and the recommendations: today's docks at the stations named on the slides, plus LIKE searches (as in class)
--     for busy 2017-18 names that are missing from today's list.
--     Result: 26 rows, e.g. W 52 St & 6 Ave 59 docks, E 47 St & Park Ave 81, Broadway & Battery Pl 52, 8 Ave & W 31 St 97,
--     Columbus Ave & W 72 St 67, 12 Ave & W 40 St 76. E 7 St & Avenue A, Broadway & E 22 St, Grand Army Plaza & Central Park S
--     and E 20 St & FDR Drive have no station with the same name today (E 7 St & Avenue A is now E 7 St & Ave A, see S4).
--     Bytes processed: 117.53 KB
SELECT name, short_name, capacity, region_id
FROM `bigquery-public-data.new_york_citibike.citibike_stations`
WHERE name IN (
    '1 Ave & E 16 St',
    '1 Ave & E 78 St',
    '12 Ave & W 40 St',
    '6 Ave & Canal St',
    '8 Ave & W 31 St',
    '8 Ave & W 33 St',
    'Broadway & Battery Pl',
    'Broadway & E 14 St',
    'Broadway & E 22 St',
    'Carmine St & 6 Ave',
    'Columbus Ave & W 72 St',
    'DeKalb Ave & Hudson Ave',
    'E 10 St & Avenue A',
    'E 12 St & Avenue B',
    'E 13 St & Avenue A',
    'E 17 St & Broadway',
    'E 2 St & Avenue B',
    'E 20 St & FDR Drive',
    'E 24 St & Park Ave S',
    'E 4 St & 2 Ave',
    'E 47 St & Park Ave',
    'E 51 St & Lexington Ave',
    'E 55 St & 3 Ave',
    'E 7 St & Avenue A',
    'E 9 St & Avenue C',
    'Grand Army Plaza & Central Park S',
    'Lafayette St & E 8 St',
    'Pershing Square North',
    'W 20 St & 11 Ave',
    'W 21 St & 6 Ave',
    'W 38 St & 8 Ave',
    'W 41 St & 8 Ave',
    'W 42 St & Dyer Ave',
    'W 43 St & 6 Ave',
    'W 44 St & 5 Ave',
    'W 52 St & 5 Ave',
    'W 52 St & 6 Ave',
    'W 76 St & Columbus Ave',
    'West St & Chambers St'
  )
   OR name LIKE '%Pershing%'
   OR name LIKE '%Chambers%'
   OR name LIKE '%E 22 St%'
ORDER BY name;


-- ===== PART 4 · STAGE 2 STRUCTURE CHECKS AND MAP DATA ==============================================

-- D0  Stage 2: the actual columns and data types of both tables (INFORMATION_SCHEMA, no table scan)
--     Result: citibike_trips has 16 columns and no declared primary key (customer_plan is empty in every row);
--     citibike_stations has 18 columns, station_id STRING NOT NULL.
--     Bytes processed: 10 MB
SELECT table_name, ordinal_position, column_name, data_type, is_nullable
FROM `bigquery-public-data.new_york_citibike.INFORMATION_SCHEMA.COLUMNS`
ORDER BY table_name, ordinal_position;

-- D1  Stage 2 dependency check: does a station ID determine its name and coordinates? Does a name determine the ID?
--     Start and end stations together; all valid trips and the analysis window.
--     Result: all years 927 station IDs, 50 used 2+ names and 55 had 2+ coordinate pairs; in the window 857 IDs, 12 and 6.
--     967 names, 15 used by 2+ IDs (1 in the window). Station ID -> name and coordinates holds only at a point in time:
--     a transitive dependency in trips, and names need validity dates in the 3NF design.
--     Bytes processed: 4.88 GB
WITH s AS (
  SELECT starttime >= DATETIME '2017-06-01' AND starttime < DATETIME '2018-06-01' AS in_window,
         start_station_id AS id, start_station_name AS name,
         CONCAT(CAST(start_station_latitude AS STRING), ',', CAST(start_station_longitude AS STRING)) AS coord
  FROM `bigquery-public-data.new_york_citibike.citibike_trips`
  WHERE starttime IS NOT NULL
  UNION ALL
  SELECT starttime >= DATETIME '2017-06-01' AND starttime < DATETIME '2018-06-01' AS in_window,
         end_station_id, end_station_name,
         CONCAT(CAST(end_station_latitude AS STRING), ',', CAST(end_station_longitude AS STRING))
  FROM `bigquery-public-data.new_york_citibike.citibike_trips`
  WHERE starttime IS NOT NULL
),
per_id AS (
  SELECT id,
         COUNT(DISTINCT name) AS names_all,
         COUNT(DISTINCT coord) AS coords_all,
         COUNT(DISTINCT IF(in_window, name, NULL)) AS names_win,
         COUNT(DISTINCT IF(in_window, coord, NULL)) AS coords_win,
         COUNTIF(in_window) AS rows_win
  FROM s
  GROUP BY id
),
per_name AS (
  SELECT name,
         COUNT(DISTINCT id) AS ids_all,
         COUNT(DISTINCT IF(in_window, id, NULL)) AS ids_win
  FROM s
  GROUP BY name
)
SELECT (SELECT COUNT(*) FROM per_id) AS station_ids_all,
       (SELECT COUNTIF(names_all > 1) FROM per_id) AS ids_with_2plus_names_all,
       (SELECT COUNTIF(coords_all > 1) FROM per_id) AS ids_with_2plus_coords_all,
       (SELECT COUNTIF(rows_win > 0) FROM per_id) AS station_ids_win,
       (SELECT COUNTIF(names_win > 1) FROM per_id) AS ids_with_2plus_names_win,
       (SELECT COUNTIF(coords_win > 1) FROM per_id) AS ids_with_2plus_coords_win,
       (SELECT COUNT(*) FROM per_name) AS station_names_all,
       (SELECT COUNTIF(ids_all > 1) FROM per_name) AS names_with_2plus_ids_all,
       (SELECT COUNTIF(ids_win > 1) FROM per_name) AS names_with_2plus_ids_win;

-- D2  Stage 2 key check: is (bikeid, starttime) unique? Are the duplicates the same trip twice or different trips?
--     Result: 53,108,709 key groups; 12 duplicated keys (24 rows), none in the window; 5 are the same trip recorded twice,
--     7 are different trips sharing a key. So the 3NF design adds a surrogate trip_id.
--     Bytes processed: 1.58 GB (BigQuery estimate; the saved run was served from cache)
WITH g AS (
  SELECT bikeid, starttime,
         starttime >= DATETIME '2017-06-01' AND starttime < DATETIME '2018-06-01' AS in_window,
         COUNT(*) AS n,
         COUNT(DISTINCT stoptime) AS stoptimes,
         COUNT(DISTINCT end_station_id) AS end_stations
  FROM `bigquery-public-data.new_york_citibike.citibike_trips`
  WHERE starttime IS NOT NULL
  GROUP BY bikeid, starttime, in_window
)
SELECT COUNT(*) AS key_groups,
       COUNTIF(n > 1) AS duplicate_groups_all,
       SUM(IF(n > 1, n, 0)) AS rows_in_duplicate_groups_all,
       COUNTIF(n > 1 AND in_window) AS duplicate_groups_win,
       COUNTIF(n > 1 AND stoptimes = 1 AND end_stations = 1) AS dup_groups_same_end,
       COUNTIF(n > 1 AND (stoptimes > 1 OR end_stations > 1)) AS dup_groups_different_end
FROM g;

-- D3  Stage 2 key check on today's stations table: candidate keys and the capacity rule
--     Result: 2,519 stations; station_id and short_name are both unique (candidate keys); 2,518 distinct names, so name is
--     not a key; 4 regions; bikes + docks (usable and broken) equal capacity at 1,680 stations and exceed it at 72;
--     2,431 stations are installed, renting and returning.
--     Bytes processed: 324.68 KB
SELECT COUNT(*) AS stations,
       COUNT(DISTINCT station_id) AS distinct_station_id,
       COUNT(DISTINCT name) AS distinct_name,
       COUNT(DISTINCT short_name) AS distinct_short_name,
       COUNTIF(short_name IS NULL) AS short_name_null,
       COUNT(DISTINCT region_id) AS regions,
       COUNT(DISTINCT CONCAT(CAST(latitude AS STRING), ',', CAST(longitude AS STRING))) AS distinct_coords,
       COUNTIF(num_bikes_available + num_bikes_disabled + num_docks_available + num_docks_disabled = capacity) AS parts_equal_capacity,
       COUNTIF(num_bikes_available + num_bikes_disabled + num_docks_available + num_docks_disabled > capacity) AS parts_above_capacity,
       COUNTIF(is_installed AND is_renting AND is_returning) AS fully_active
FROM `bigquery-public-data.new_york_citibike.citibike_stations`;

-- D4a  Foreign-key check from class (2026-12-03), by station ID, step 1: distinct start station IDs in citibike_trips
--     (child table), all years.
--     Result: 881 station IDs (INT64).
--     Bytes processed: 405.19 MB
SELECT COUNT(DISTINCT start_station_id) AS trip_station_ids
FROM `bigquery-public-data.new_york_citibike.citibike_trips`;

-- D4b  Foreign-key check by station ID, step 2: distinct station IDs in today's citibike_stations (parent table)
--     Result: 2,520 station IDs (STRING). The table is a daily snapshot: D3 counted 2,519 on 2026-11-23.
--     Bytes processed: 81.7 KB
SELECT COUNT(DISTINCT station_id) AS station_ids
FROM `bigquery-public-data.new_york_citibike.citibike_stations`;

-- D4c  Foreign-key check by station ID, step 3: distinct trip station IDs that find a station after the JOIN
--     (the key types differ, INT64 vs STRING, so the trip ID is cast to STRING).
--     Result: 0. Not one trip station ID exists in today's table, so start_station_id cannot be a foreign key to it.
--     Bytes processed: 405.27 MB
SELECT COUNT(DISTINCT t.start_station_id) AS matched_station_ids
FROM `bigquery-public-data.new_york_citibike.citibike_trips` AS t
JOIN `bigquery-public-data.new_york_citibike.citibike_stations` AS s
  ON CAST(t.start_station_id AS STRING) = s.station_id;

-- D5a  The same check by station name, step 1: distinct start station names in citibike_trips (child table), all years.
--     Result: 918 names.
--     Bytes processed: 1.06 GB
SELECT COUNT(DISTINCT start_station_name) AS trip_station_names
FROM `bigquery-public-data.new_york_citibike.citibike_trips`;

-- D5b  Foreign-key check by station name, step 2: distinct names in today's citibike_stations (parent table)
--     Result: 2,519 names for 2,520 stations.
--     Bytes processed: 56.27 KB
SELECT COUNT(DISTINCT name) AS station_names
FROM `bigquery-public-data.new_york_citibike.citibike_stations`;

-- D5c  Foreign-key check by station name, step 3: distinct trip station names that find a station with the same name
--     Result: 652 of 918 names (71.0%), covering 76.3% of the rides in our window (V2). So R2 joins on name, and the 3NF
--     design adds a STATION table that maps each 2013-18 station ID to today's station.
--     Bytes processed: 1.06 GB
SELECT COUNT(DISTINCT t.start_station_name) AS matched_station_names
FROM `bigquery-public-data.new_york_citibike.citibike_trips` AS t
JOIN `bigquery-public-data.new_york_citibike.citibike_stations` AS s
  ON t.start_station_name = s.name;

-- M1  For the map and the concentration chart: every start station in the window with departures and average coordinates
--     Result: 817 stations; the busiest 10% carry 33.1% of departures and the busiest 37% carry 76.8%; 17 depot or test
--     stations with 1,430 trips are left off the map.
--     Bytes processed: 2.64 GB
SELECT start_station_id AS station_id,
       MAX(start_station_name) AS station,
       COUNT(*) AS departures,
       ROUND(AVG(start_station_latitude), 6) AS latitude,
       ROUND(AVG(start_station_longitude), 6) AS longitude
FROM `bigquery-public-data.new_york_citibike.citibike_trips`
WHERE starttime >= DATETIME '2017-06-01' AND starttime < DATETIME '2018-06-01'
GROUP BY station_id
ORDER BY departures DESC;

-- M2  For the map: R4 for every station (weekday mornings, grouped by station ID), so both ends can be read from one run.
--     Result: 816 stations; 505 lose bikes, 309 gain bikes, 2 break even. Per morning = yearly net flow / 261 weekdays.
--     Bytes processed: 3.7 GB
SELECT COALESCE(d.station_id, a.station_id) AS station_id,
       COALESCE(d.station, a.station) AS station,
       IFNULL(d.departures, 0) AS departures,
       IFNULL(a.arrivals, 0) AS arrivals,
       IFNULL(a.arrivals, 0) - IFNULL(d.departures, 0) AS net_flow,
       COUNT(*) OVER () AS n_rows
FROM (
  SELECT start_station_id AS station_id, MAX(start_station_name) AS station, COUNT(*) AS departures
  FROM `bigquery-public-data.new_york_citibike.citibike_trips`
  WHERE starttime >= DATETIME '2017-06-01' AND starttime < DATETIME '2018-06-01'
    AND EXTRACT(DAYOFWEEK FROM starttime) BETWEEN 2 AND 6
    AND EXTRACT(HOUR FROM starttime) BETWEEN 7 AND 9
  GROUP BY station_id
) AS d
FULL OUTER JOIN (
  SELECT end_station_id AS station_id, MAX(end_station_name) AS station, COUNT(*) AS arrivals
  FROM `bigquery-public-data.new_york_citibike.citibike_trips`
  WHERE stoptime >= DATETIME '2017-06-01' AND stoptime < DATETIME '2018-06-01'
    AND EXTRACT(DAYOFWEEK FROM stoptime) BETWEEN 2 AND 6
    AND EXTRACT(HOUR FROM stoptime) BETWEEN 7 AND 9
  GROUP BY station_id
) AS a
  ON d.station_id = a.station_id
ORDER BY net_flow ASC;
