# How do New Yorkers use Citi Bike? A SQL analysis

A team data management project for **BANA 279: Business Data Management** (UC Irvine, MS in Business Analytics, Fall 2026, Morning Group 6).

## The business question

Citi Bike is New York City's bike-share system. **Who rides, when and where, and which stations need more docks or more bikes moved in the morning?**

![Rides per month, 2013-2018: ridership is seasonal and casual riders are the swing](chart_seasonality_slide.png)

*One of my slides: monthly rides by rider type, written in SQL (query U1).*

## Data

Google BigQuery's free public dataset `bigquery-public-data.new_york_citibike`:

- **citibike_trips:** one row per ride, about **53 million rides** from July 2013 to May 2018
- **citibike_stations:** today's station list, with the number of docks at each station

Most questions focus on one full year, **June 2017 to May 2018 (about 17 million rides)**.

## What we did

1. **Checked and cleaned the data with SQL.** For example, we found that some trips seem to end before they start. They all happen on the nights the clocks go back for daylight saving time, so we used the recorded trip length instead of calculating it.
2. **Designed a proper database.** We drew an entity-relationship diagram (ERD), turned it into relational tables and normalized it to **3NF**, checking keys and dependencies with SQL.
3. **Answered business questions with SQL**, using GROUP BY, JOINs (inner, left, full outer), subqueries and window functions.

## Key findings

- **Two very different kinds of riders.** Subscribers (89% of rides) commute: they peak at 8 a.m. and 5–6 p.m. on weekdays and ride about **12 minutes**. Casual customers ride on weekend afternoons for about **25 minutes**, and 22% of their rides go over 30 minutes.
- **Strong seasons.** The busiest month (Oct 2017) had about 1.9 million rides; the quietest (Jan 2018) about 0.7 million.
- **A few stations carry the load.** The busiest 37% of stations handle about 77% of all departures. Pershing Square North (next to Grand Central) is #1, with about 450 departures a day.
- **Some stations are too small.** Great Jones St had about **3,290 departures per dock per year**, a strong case for adding docks.
- **Bikes pile up in Midtown every morning.** On weekday mornings, stations like E 7 St & Avenue A lose about 58 bikes, while W 52 St & 6 Ave gains about 124. Bikes need to be moved back to the residential areas.

## Files

| File | What it is |
|---|---|
| `BANA279_Team 6_queries.sql` | All the SQL, with the business question and result written above each query |
| `BANA279_Team 6_ERD_Relational_Models_Normalization-2.pdf` | ERD, relational model and 3NF normalization |
| `BANA279_Team 6_Metadata.xlsx` | Data dictionary: what each column means |
| `BANA279_Team 6_Slides.pptx` | Presentation slides |

## How to run

Open the [BigQuery console](https://console.cloud.google.com/bigquery) (a free sandbox account works) and paste one query at a time. Each query notes how much data it reads.

## Tools

SQL · Google BigQuery · database design (ERD, 3NF) · Excel · PowerPoint

## Team

Crescent Zhang · Evan Lerman · Khushboo Sinha · Wendy Gonzalez

**My part:** the dependency analysis and 3NF normalization (database design), and the rider analysis queries U1–U3 (seasonality, time of day, ride length).
