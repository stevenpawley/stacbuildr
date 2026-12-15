# Project instructions

## Project goal
- Goal: An R package for creating static STAC catalogs with deep integration
  with the R spatial ecoystem for ease of use and extracting metadata from R
  spatial objects.

## Project facts

- Language: Exclusively R
- Testing: Use testthat for unit testing. Use covr to check coverage. Compare
  the JSON output of the R package with the JSON output of pystac to ensure that
  the R package is producing valid STAC JSON.

## Code style

### Principles
- Readability first. Write flat, linear code that reads top to bottom.
- Inline by default. Define a function only if it is used 2+ times.
- Do not use `source` inside of any R files because this is an R package where
  all functions, either internal or external, are available to all other
  functions in the package.
- Put one short comment above every logical step saying what it does.
- Do not overly protect the code for inputs that are largely fixed. For example,
  do not apply file-exists checks for core inputs to a script. Do still type
  check, but not excessively for simple items. Prefer overall clean-looking code
  that isn't littered with checks for limited gain.
- Prefer data frames, not lists, dicts, or arrays, where appropriate. Vectorize
  column operations. Never loop over rows.
- Name intermediate objects descriptively, not df2 or tmp.

### R-specific Style
- Tidyverse with the native pipe |>.
- One pipe chain = one transformation (one filter, one mutate, or one
  summarise). Assign the result to a new named object before the next step.
- Avoid long print/message statements that go far beyond the 89 character line
  width
- Unlike pystac, objects are not mutable in R, and functions do not modify
  objects in place. Instead, return a new object with the modifications applied.

### R example
Avoid: one long chain, defensive checks, a single-use helper, messaging.

```r
add_revenue <- function(df) mutate(df, revenue = quantity * unit_price)

if (!file.exists("sales.csv")) stop("sales.csv not found")
message("Reading data...")

result <- read_csv("sales.csv") |>
  filter(year(order_date) == 2024) |>
  add_revenue() |>
  group_by(region) |>
  summarise(revenue = sum(revenue))
```

Prefer:

```r
# %% Read raw sales
sales <- read_csv("sales.csv")

# %% Process revenue data
# Keep 2024 orders only
sales_2024 <- sales |>
  filter(year(order_date) == 2024)

# Add revenue per order
sales_revenue <- sales_2024 |>
  mutate(revenue = quantity * unit_price)

# Total revenue by region
revenue_by_region <- sales_revenue |>
  group_by(region) |>
  summarise(revenue = sum(revenue))
```
