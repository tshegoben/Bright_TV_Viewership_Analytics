# Bright_TV_Viewership_Analytics
BrightTV Viewership Analytics: Case Study

Insights to help BrightTV's Customer Value Management (CVM) team grow its subscription base this financial year.

Period analysed: 1 January to 31 March 2016 (SA time)
Tools: Databricks SQL, Databricks dashboards, PowerPoint

1. Business problem

BrightTV's CEO wants to grow the subscriber base. The brief asks for a 20-minute presentation that answers four questions:

What are the user and usage trends?
What factors influence consumption?
What content should be recommended on low-consumption days?
What initiatives would grow the user base further?
2. Data

Two Excel files were provided:

File	Contents	Rows
User_Profiles.xlsx	UserID, name, surname, email, gender, race, age, province, social media handle	5,375
Viewership.xlsx	UserID, channel, record date (UTC), session duration	10,000

Consumption is recorded per session: one row for every session a subscriber has. Timestamps are in UTC and were converted to SA time (UTC+2, no daylight saving).

The raw files contain personal data (names, emails, social handles) and are not included in this repository. The cleaned tables below contain no personal fields.

3. Approach
Excel files -> CSV -> Databricks raw tables -> SQL cleaning -> clean tables -> insight queries -> dashboard + presentation
Load: convert the Excel files to CSV and load them into Databricks as user_profiles and viewership.
Profile: check nulls, duplicates, ID mismatches, outliers and join coverage.
Clean: fix the issues in the table below.
Transform: SA time, duration in seconds, day and hour, time-of-day bucket, joined table.
Query: 24 simple GROUP BY queries (see the SQL file).
Present: Databricks dashboard and a PowerPoint presentation.
Data quality issues found and fixed
Issue	Action
Two user-ID columns (UserID, userid) disagree on 485 rows	Used UserID, which matches the profile table 100%; ignored userid
5 exact duplicate sessions	Removed with SELECT DISTINCT
66 "Break in transmission" rows (not content)	Excluded
Inconsistent channel names (SuperSport/Supersport, SawSee/Sawsee)	Standardised
Timestamps in UTC	Converted to SA time (+2 hours)
About 920 placeholder profiles (every field "None", age 0)	Labelled Unknown and flagged as incomplete
Impossible ages (111 to 114) and age 0	Set to NULL; age_group = Unknown
About 860 zero-second sessions	Kept and flagged; excluded only from average-minutes
5 sessions fall on 1 April after the +2h shift	Dropped; the window is 1 Jan to 31 Mar
29 Feb 2016 has only 3 sessions (a data gap)	Kept in the table; excluded from day-level comparisons
Name, surname, email, social handle	Dropped from the clean tables (not needed)

Result: 10,000 raw sessions became 9,924 clean sessions.

4. Key findings

Usage

4,372 active viewers (81% of 5,375 registered users) watched 1,521 hours across 9,924 sessions.
The median session is 1.8 minutes (mean 9.2), so a few long sessions skew the average.
51% of viewers watched only once, and 1,000 registered users (19%) never watched.
The top 10% of viewers account for about 59% of watch time.

Content

The ICC Cricket World Cup channel and Supersport Live Events together take 48% of watch time.
Cricket had 0 hours in January, 62 in February and 350 in March. Without it, hours still grew 68% from January to March.
New viewers rose from about 1,200 a month in January and February to 2,004 in March.

Timing

Afternoon and evening are prime time: 71% of sessions start between 12:00 and 23:59.
Monday is the weakest day at 79 sessions a day against 128 on Friday (-38%).
Cricket and Supersport Live Events are 18% of Monday sessions versus 33% on other days.

Audience

73% of users are male, 10% female and 17% unknown. 32% live in Gauteng, and the 25 to 34 age group is the largest.
Complete profiles are far more likely to watch than placeholder profiles (94% vs 19%).
5. Recommendations
Programme sport on Mondays: replays, cricket recaps and highlights, and feature the music and news channels that Monday viewers over-index on.
Convert one-time viewers: event reminders to the 2,247 single-session viewers and 1,000 dormant users.
Fix onboarding: prompt profile completion and set a first-week viewing goal.
Event-led acquisition: pre-announce big tournaments and offer free previews, since live events pull in new viewers.
Broaden the audience: test content bundles for women (10% of users) and 18 to 24s outside Gauteng.
6. Repository contents
.
├── README.md
├── sql/
│   └── brighttv_analysis.sql              # cleaning and all 24 insight queries
├── data/
│   ├── users_clean.csv                    # one row per user, no personal fields
│   ├── viewership_clean.csv               # one row per session
│   └── viewing_enriched.csv               # sessions joined to user attributes
├── results/
│   └── BrightTV_Insights_Results.xlsx     # query outputs and cleaning log
└── presentation/
    ├── BrightTV_Presentation.pptx         # 13 slides, 20-minute talk with speaker notes
    ├── BrightTV_Data_Flow_Diagram.pptx    # architecture and data flow
    ├── BrightTV_Process_Methodology.pptx  # process and metric definitions
    └── BrightTV_Gantt_Chart.pptx          # 10-working-day project plan
7. How to reproduce
Load the two source files into Databricks as user_profiles and viewership. The SQL expects the viewership columns UserID, Channel2, RecordDate2 and Duration_2 (HH:MM:SS, with optional fractional seconds).
Run sql/brighttv_analysis.sql from top to bottom. The three CREATE OR REPLACE TABLE statements build users_clean, viewership_clean and viewing_enriched.
Run the insight queries (sections A to F) and use them as dashboard datasets. For dashboard filters on month, channel or province, build the chart datasets from viewing_enriched.

Dashboard datasets used: A1, A2, A3, B1, B2, B3, C1, D1, D1b, D1c, D2, D4, F2, F3.

8. Assumptions and limitations
Three months of data from one growing quarter: trends are directional, and part of any weekday gap is trend rather than habit.
The dataset has no subscription start, cancel or payment dates, so churn cannot be measured.
About 17% of profile fields are Unknown, so demographic cuts understate the smaller groups.
Zero-second sessions are kept in session counts but excluded from average session length.
The channel is labelled "ICC Cricket World Cup 2011" in the source although the data is from 2016. The label is kept as supplied and should be confirmed with the data owner.
The SQL was tested in DuckDB with portable functions (DAYNAME, MONTHNAME, HOUR, SUBSTR, INTERVAL). Run it once in your own Databricks workspace to confirm.
Databricks column names are case-insensitive, so the duplicate userid column may need renaming on load. The queries use UserID only.
9. Next steps
Publish the Databricks dashboard (Overview, Users, Content, Timing) and schedule the cleaning SQL to refresh daily.
Pilot Monday sport highlights for four weeks and compare against the baseline.
Launch a first-watch reminder to the 1,000 dormant users.
Add subscription dates, programme schedule and genre, and device data to analyse churn and content fit.
