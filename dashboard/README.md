# MetroEats dashboard

Business question: where should MetroEats act first to protect its revenue?

| File | What it is |
|---|---|
| `MetroEats_Dashboard.twbx` | the Tableau dashboard, with its data extract packaged inside |
| `metroeats_tableau_dashboard.png` | screenshot of the dashboard |

The workbook reads `data/dashboard/metroeats_star.csv`, the result of
`sql/KwakuKyeiManu_ProjectMilestone4_DashboardExtract.sql`, which joins
fct_order_line to dim_date, dim_time_of_day, dim_restaurant and
dim_order_profile on their surrogate keys. With no filters it shows 83,144.88
delivered net sales, 2,303 delivered orders, 13,764.00 commission and 12.5% of
commission from partners who left, matching check D1.

Open it in Tableau Desktop or the free Tableau Reader. The City, Cuisine and
Activity Status filters apply to every sheet.
