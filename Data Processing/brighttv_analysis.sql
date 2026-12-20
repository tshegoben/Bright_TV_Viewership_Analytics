-- =====================================================================
-- BrightTV Viewership Analytics  |  Databricks SQL
-- Junior Data Analyst workflow: RAW -> CLEAN -> INSIGHTS
-- Assumed raw tables (already loaded): user_profiles, viewership
--   user_profiles: UserID, Name, Surname, Email, Gender, Race, Age, Province, Social_Media_Handle
--   viewership   : UserID, Channel2, RecordDate2, Duration_2   (+ the duplicate "userid" column, ignored)
-- Period covered: Jan-Mar 2016. Source timestamps are UTC -> converted to SA time (UTC+2, no DST).
-- =====================================================================


-- =====================================================================
-- PART 1: CLEANING
-- =====================================================================

-- ---- 1.1 Clean user profiles ---------------------------------------
-- Fixes: 'None' / blank text -> 'Unknown'; Age 0 and Age > 100 are invalid -> NULL;
--        tidy labels; drop personal fields (name, email, handle) - not needed for analysis.
-- @@CLEAN
CREATE OR REPLACE TABLE users_clean AS
SELECT
    UserID AS user_id,
    CASE WHEN Gender IS NULL OR TRIM(Gender) IN ('', 'None') THEN 'Unknown'
         WHEN LOWER(TRIM(Gender)) = 'male'   THEN 'Male'
         ELSE 'Female' END AS gender,
    CASE WHEN Race IS NULL OR TRIM(Race) IN ('', 'None') THEN 'Unknown'
         WHEN TRIM(Race) = 'indian_asian' THEN 'Indian/Asian'
         ELSE UPPER(SUBSTR(TRIM(Race), 1, 1)) || SUBSTR(TRIM(Race), 2) END AS race,
    CASE WHEN Province IS NULL OR TRIM(Province) IN ('', 'None') THEN 'Unknown'
         WHEN TRIM(Province) = 'Kwazulu Natal' THEN 'KwaZulu-Natal'
         ELSE TRIM(Province) END AS province,
    CASE WHEN Age BETWEEN 1 AND 100 THEN Age END AS age,
    CASE WHEN Age NOT BETWEEN 1 AND 100 THEN 'Unknown'
         WHEN Age < 18 THEN 'Under 18'
         WHEN Age <= 24 THEN '18-24'
         WHEN Age <= 34 THEN '25-34'
         WHEN Age <= 44 THEN '35-44'
         WHEN Age <= 54 THEN '45-54'
         ELSE '55+' END AS age_group
FROM user_profiles;


-- ---- 1.2 Clean viewership --------------------------------------------
-- Fixes: remove exact duplicate rows (DISTINCT); ignore the conflicting 2nd user-id column;
--        fix channel spelling; remove 'Break in transmission' (not content);
--        convert UTC -> SA time; parse HH:MM:SS(.fff) into seconds;
--        add date parts + time-of-day bucket + zero-duration flag; keep analysis window 1 Jan - 31 Mar.
-- NOTE: 29 Feb 2016 has only 3 sessions (a data gap, not real demand) -> excluded from day-level comparisons below.
-- @@CLEAN
CREATE OR REPLACE TABLE viewership_clean AS
WITH dedup AS (
    SELECT DISTINCT UserID, Channel2, RecordDate2, Duration_2
    FROM viewership
    WHERE Channel2 <> 'Break in transmission'
),
sa AS (
    SELECT
        UserID AS user_id,
        CASE WHEN LOWER(Channel2) = 'supersport live events' THEN 'Supersport Live Events'
             WHEN LOWER(Channel2) = 'sawsee'                 THEN 'SawSee'
             ELSE TRIM(Channel2) END AS channel,
        RecordDate2 + INTERVAL 2 HOURS AS sa_time,
        CAST(SUBSTR(Duration_2, 1, 2) AS INT) * 3600
          + CAST(SUBSTR(Duration_2, 4, 2) AS INT) * 60
          + CAST(SUBSTR(Duration_2, 7) AS DOUBLE) AS duration_sec
    FROM dedup
)
SELECT
    user_id,
    channel,
    sa_time,
    CAST(sa_time AS DATE)             AS sa_date,
    DAYNAME(sa_time)                  AS day_name,
    CASE WHEN DAYNAME(sa_time) IN ('Saturday', 'Sunday') THEN 'Weekend' ELSE 'Weekday' END AS day_type,
    MONTHNAME(sa_time)                AS month_name,
    HOUR(sa_time)                     AS sa_hour,
    CASE WHEN HOUR(sa_time) < 6  THEN '1. Late Night (00-05)'
         WHEN HOUR(sa_time) < 12 THEN '2. Morning (06-11)'
         WHEN HOUR(sa_time) < 18 THEN '3. Afternoon (12-17)'
         ELSE                         '4. Evening (18-23)' END AS time_bucket,
    duration_sec,
    ROUND(duration_sec / 60.0, 2)     AS duration_min,
    CASE WHEN duration_sec = 0 THEN 1 ELSE 0 END AS is_zero_duration
FROM sa
WHERE CAST(sa_time AS DATE) BETWEEN DATE '2016-01-01' AND DATE '2016-03-31';   -- drops 5 sessions that spill into 1 Apr after the +2h shift


-- ---- 1.3 Combined table for analysis ---------------------------------
-- LEFT JOIN keeps every session even if a profile is missing.
-- @@CLEAN
CREATE OR REPLACE TABLE viewing_enriched AS
SELECT v.*, u.gender, u.race, u.province, u.age, u.age_group
FROM viewership_clean v
LEFT JOIN users_clean u ON v.user_id = u.user_id;


-- ---- 1.4 Quality checks (run after cleaning) -------------------------
-- @@Q Check: row counts raw vs clean
SELECT 'raw viewership' AS tbl, COUNT(*) AS row_count FROM viewership
UNION ALL SELECT 'clean viewership', COUNT(*) FROM viewership_clean
UNION ALL SELECT 'raw users', COUNT(*) FROM user_profiles
UNION ALL SELECT 'clean users', COUNT(*) FROM users_clean;

-- @@Q Check: sessions with no matching profile (expect 0)
SELECT COUNT(*) AS sessions_without_profile FROM viewing_enriched WHERE gender IS NULL;


-- =====================================================================
-- PART 2: INSIGHTS  (all simple GROUP BY queries)
-- =====================================================================

-- ---------- A. HEADLINE NUMBERS ---------------------------------------
-- @@Q A1 Headline KPIs
SELECT
    COUNT(*)                                   AS total_sessions,
    COUNT(DISTINCT user_id)                    AS active_viewers,
    ROUND(SUM(duration_sec) / 3600.0, 1)       AS total_hours_watched,
    ROUND(AVG(duration_min), 1)                AS avg_session_min,
    ROUND(MEDIAN(duration_min), 1)             AS median_session_min,
    ROUND(COUNT(*) * 1.0 / COUNT(DISTINCT user_id), 1) AS sessions_per_viewer
FROM viewership_clean;

-- @@Q A2 Registered users who never watched (growth / re-activation pool)
SELECT
    COUNT(*)                                                       AS registered_users,
    SUM(CASE WHEN user_id IN (SELECT user_id FROM viewership_clean) THEN 1 ELSE 0 END) AS users_who_watched,
    SUM(CASE WHEN user_id NOT IN (SELECT user_id FROM viewership_clean) THEN 1 ELSE 0 END) AS users_never_watched
FROM users_clean;


-- @@Q A3 Do incomplete profiles watch? (placeholder = no gender, province or valid age)
SELECT CASE WHEN gender = 'Unknown' AND province = 'Unknown' AND age IS NULL
            THEN 'Placeholder profile' ELSE 'Complete profile' END AS profile_type,
       COUNT(*) AS users,
       SUM(CASE WHEN user_id IN (SELECT user_id FROM viewership_clean) THEN 1 ELSE 0 END) AS users_who_watched,
       ROUND(100.0 * SUM(CASE WHEN user_id IN (SELECT user_id FROM viewership_clean) THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_who_watched
FROM users_clean
GROUP BY 1;


-- ---------- B. WHO ARE THE USERS? -------------------------------------
-- @@Q B1 Users by province
SELECT province, COUNT(*) AS users,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_users
FROM users_clean GROUP BY province ORDER BY users DESC;

-- @@Q B2 Users by age group
SELECT age_group, COUNT(*) AS users,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_users
FROM users_clean GROUP BY age_group ORDER BY age_group;

-- @@Q B3 Users by gender
SELECT gender, COUNT(*) AS users,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_users
FROM users_clean GROUP BY gender ORDER BY users DESC;

-- @@Q B4 Users by race
SELECT race, COUNT(*) AS users,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_users
FROM users_clean GROUP BY race ORDER BY users DESC;


-- ---------- C. WHAT DO THEY WATCH? ------------------------------------
-- @@Q C1 Channel performance
SELECT channel,
       COUNT(*)                              AS sessions,
       COUNT(DISTINCT user_id)               AS viewers,
       ROUND(SUM(duration_sec) / 3600.0, 1)  AS hours_watched,
       ROUND(100.0 * SUM(duration_sec) / SUM(SUM(duration_sec)) OVER (), 1) AS pct_of_watch_time,
       ROUND(AVG(CASE WHEN duration_sec > 0 THEN duration_min END), 1)    AS avg_min_per_session
FROM viewership_clean
GROUP BY channel
ORDER BY hours_watched DESC;


-- ---------- D. WHEN DO THEY WATCH? ------------------------------------
-- @@Q D1 Month trend
SELECT month_name, COUNT(*) AS sessions, COUNT(DISTINCT user_id) AS viewers,
       ROUND(SUM(duration_sec) / 3600.0, 1) AS hours_watched
FROM viewership_clean
GROUP BY month_name
ORDER BY MIN(sa_date);

-- @@Q D1b Channel by month (hours) - shows event-driven content
SELECT channel, month_name, ROUND(SUM(duration_sec) / 3600.0, 1) AS hours_watched
FROM viewership_clean
WHERE channel IN ('ICC Cricket World Cup 2011', 'Supersport Live Events', 'Channel O', 'Trace TV')
GROUP BY channel, month_name, MONTH(sa_date)
ORDER BY channel, MONTH(sa_date);

-- @@Q D1c New viewers per month (month a viewer first appears)
WITH first_seen AS (
    SELECT user_id, MIN(sa_date) AS first_date FROM viewership_clean GROUP BY user_id
)
SELECT MONTHNAME(first_date) AS first_viewed_month, COUNT(*) AS new_viewers
FROM first_seen
GROUP BY MONTHNAME(first_date), MONTH(first_date)
ORDER BY MONTH(first_date);

-- @@Q D2 Day of week (average per calendar day, so Mondays vs Sundays compare fairly)
WITH daily AS (
    SELECT sa_date, day_name, COUNT(*) AS sessions, SUM(duration_sec) / 3600.0 AS hours
    FROM viewership_clean
    WHERE sa_date <> DATE '2016-02-29'            -- data gap day
    GROUP BY sa_date, day_name
)
SELECT day_name,
       COUNT(*)                   AS days_in_data,
       ROUND(AVG(sessions), 0)    AS avg_sessions_per_day,
       ROUND(AVG(hours), 1)       AS avg_hours_per_day
FROM daily
GROUP BY day_name
ORDER BY avg_sessions_per_day DESC;

-- @@Q D3 Time of day bucket
SELECT time_bucket, COUNT(*) AS sessions,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_sessions,
       ROUND(SUM(duration_sec) / 3600.0, 1) AS hours_watched
FROM viewership_clean
GROUP BY time_bucket
ORDER BY time_bucket;

-- @@Q D4 Hour of day (SA time)
SELECT sa_hour, COUNT(*) AS sessions, ROUND(SUM(duration_sec) / 3600.0, 1) AS hours_watched
FROM viewership_clean
GROUP BY sa_hour
ORDER BY sa_hour;

-- @@Q D5 Weekday vs weekend
SELECT day_type, COUNT(*) AS sessions, ROUND(SUM(duration_sec) / 3600.0, 1) AS hours_watched,
       COUNT(DISTINCT sa_date) AS days_in_data,
       ROUND(COUNT(*) * 1.0 / COUNT(DISTINCT sa_date), 0) AS avg_sessions_per_day
FROM viewership_clean
WHERE sa_date <> DATE '2016-02-29'                -- data gap day
GROUP BY day_type;


-- ---------- E. WHAT INFLUENCES CONSUMPTION? ---------------------------
-- @@Q E1 Consumption by province (per viewer, so big provinces don't dominate)
SELECT province, COUNT(DISTINCT user_id) AS viewers, COUNT(*) AS sessions,
       ROUND(COUNT(*) * 1.0 / COUNT(DISTINCT user_id), 1)             AS sessions_per_viewer,
       ROUND(SUM(duration_sec) / 3600.0 / COUNT(DISTINCT user_id), 2) AS hours_per_viewer
FROM viewing_enriched
GROUP BY province
ORDER BY hours_per_viewer DESC;

-- @@Q E2 Consumption by age group
SELECT age_group, COUNT(DISTINCT user_id) AS viewers, COUNT(*) AS sessions,
       ROUND(COUNT(*) * 1.0 / COUNT(DISTINCT user_id), 1)             AS sessions_per_viewer,
       ROUND(SUM(duration_sec) / 3600.0 / COUNT(DISTINCT user_id), 2) AS hours_per_viewer
FROM viewing_enriched
GROUP BY age_group
ORDER BY age_group;

-- @@Q E3 Consumption by gender
SELECT gender, COUNT(DISTINCT user_id) AS viewers, COUNT(*) AS sessions,
       ROUND(COUNT(*) * 1.0 / COUNT(DISTINCT user_id), 1)             AS sessions_per_viewer,
       ROUND(SUM(duration_sec) / 3600.0 / COUNT(DISTINCT user_id), 2) AS hours_per_viewer
FROM viewing_enriched
GROUP BY gender
ORDER BY hours_per_viewer DESC;

-- @@Q E4 Top channel for each age group (what each segment prefers)
WITH ranked AS (
    SELECT age_group, channel, ROUND(SUM(duration_sec) / 3600.0, 1) AS hours,
           ROW_NUMBER() OVER (PARTITION BY age_group ORDER BY SUM(duration_sec) DESC) AS rnk
    FROM viewing_enriched
    GROUP BY age_group, channel
)
SELECT age_group, channel, hours FROM ranked WHERE rnk <= 3 ORDER BY age_group, rnk;


-- ---------- F. LOW-CONSUMPTION DAYS -> CONTENT RECOMMENDATIONS --------
-- @@Q F1 Ten lowest-consumption calendar days
SELECT sa_date, day_name, COUNT(*) AS sessions, ROUND(SUM(duration_sec) / 3600.0, 1) AS hours_watched
FROM viewership_clean
WHERE sa_date <> DATE '2016-02-29'                -- data gap day
GROUP BY sa_date, day_name
ORDER BY sessions ASC
LIMIT 10;

-- @@Q F2 Channel mix on Mondays (weakest day) vs other days - where is the gap?
SELECT channel,
       ROUND(100.0 * SUM(CASE WHEN day_name = 'Monday' THEN 1 ELSE 0 END)
             / SUM(SUM(CASE WHEN day_name = 'Monday' THEN 1 ELSE 0 END)) OVER (), 1) AS pct_of_monday_sessions,
       ROUND(100.0 * SUM(CASE WHEN day_name <> 'Monday' THEN 1 ELSE 0 END)
             / SUM(SUM(CASE WHEN day_name <> 'Monday' THEN 1 ELSE 0 END)) OVER (), 1) AS pct_of_other_days
FROM viewership_clean
WHERE sa_date <> DATE '2016-02-29'                -- data gap day
GROUP BY channel
ORDER BY pct_of_monday_sessions - pct_of_other_days;

-- @@Q F3 How engaged are viewers? (sessions per viewer, whole period)
WITH user_sessions AS (
    SELECT user_id, COUNT(*) AS sessions FROM viewership_clean GROUP BY user_id
)
SELECT CASE WHEN us.sessions = 1 THEN '1 session'
            WHEN us.sessions <= 3 THEN '2-3 sessions'
            WHEN us.sessions <= 10 THEN '4-10 sessions'
            ELSE '11+ sessions' END AS viewer_tier,
       COUNT(*) AS viewers
FROM user_sessions us
GROUP BY 1
ORDER BY MIN(us.sessions);
