# as_stac_datetime() coerces R date/time objects to RFC 3339 UTC strings, which
# is how datetimes are stored internally everywhere in the package.

test_that("as_stac_datetime passes valid RFC 3339 UTC strings through", {
  expect_identical(
    stacbuildr:::as_stac_datetime("2023-06-15T17:30:00Z"),
    "2023-06-15T17:30:00Z"
  )
  expect_identical(
    stacbuildr:::as_stac_datetime("2023-06-15T17:30:00.25Z"),
    "2023-06-15T17:30:00.25Z"
  )
  expect_null(stacbuildr:::as_stac_datetime(NULL))
})

test_that("as_stac_datetime converts POSIXct to UTC honouring its timezone", {
  withr::local_timezone("America/New_York")
  local_noon <- as.POSIXct("2024-06-01 12:00:00", tz = "America/New_York")
  # New York is UTC-4 in June, so local noon is 16:00Z
  expect_identical(
    stacbuildr:::as_stac_datetime(local_noon),
    "2024-06-01T16:00:00Z"
  )

  utc <- as.POSIXct("2024-06-01 00:00:00", tz = "UTC")
  expect_identical(stacbuildr:::as_stac_datetime(utc), "2024-06-01T00:00:00Z")
})

test_that("as_stac_datetime keeps fractional seconds and trims zeros", {
  half <- as.POSIXct(0.5, origin = "1970-01-01", tz = "UTC")
  expect_identical(stacbuildr:::as_stac_datetime(half), "1970-01-01T00:00:00.5Z")

  ms <- as.POSIXct(1.25, origin = "1970-01-01", tz = "UTC")
  expect_identical(stacbuildr:::as_stac_datetime(ms), "1970-01-01T00:00:01.25Z")

  # whole seconds get no fraction
  expect_identical(
    stacbuildr:::as_stac_datetime(as.POSIXct(60, origin = "1970-01-01", tz = "UTC")),
    "1970-01-01T00:01:00Z"
  )
})

test_that("as_stac_datetime converts Date to midnight UTC and POSIXlt", {
  expect_identical(
    stacbuildr:::as_stac_datetime(as.Date("2024-06-01")),
    "2024-06-01T00:00:00Z"
  )
  lt <- as.POSIXlt("2024-06-01 08:30:00", tz = "UTC")
  expect_identical(stacbuildr:::as_stac_datetime(lt), "2024-06-01T08:30:00Z")
})

test_that("as_stac_datetime handles NA and rejects bad input", {
  na <- as.POSIXct(NA, origin = "1970-01-01", tz = "UTC")
  expect_identical(stacbuildr:::as_stac_datetime(na), NA_character_)
  expect_error(stacbuildr:::as_stac_datetime("not-a-date"), "RFC 3339")
  expect_error(stacbuildr:::as_stac_datetime("2023-01-01T00:00:00+02:00"), "RFC 3339")
  expect_error(stacbuildr:::as_stac_datetime(42), "RFC 3339")
})

test_that("stac_item accepts POSIXct and Date datetimes and stores strings", {
  item <- stac_item(
    id = "dt",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = as.POSIXct("2024-06-01 12:00:00", tz = "UTC")
  )
  expect_identical(item$properties$datetime, "2024-06-01T12:00:00Z")
  expect_true(validate_stac(item)$valid)

  item <- stac_item(
    id = "range",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    start_datetime = as.Date("2020-01-01"),
    end_datetime = as.POSIXct("2020-12-31 23:59:59", tz = "UTC")
  )
  expect_identical(item$properties$start_datetime, "2020-01-01T00:00:00Z")
  expect_identical(item$properties$end_datetime, "2020-12-31T23:59:59Z")
  expect_null(item$properties$datetime)
  expect_true(validate_stac(item)$valid)

  # still rejects invalid strings at construction
  expect_error(
    stac_item(
      id = "bad",
      geometry = list(type = "Point", coordinates = c(0, 0)),
      bbox = c(0, 0, 0, 0),
      datetime = "not-a-date"
    ),
    "RFC 3339"
  )
})

test_that("stac_extent accepts POSIXct/Date interval endpoints", {
  extent <- stac_extent(
    spatial_bbox = list(c(0, 0, 1, 1)),
    temporal_interval = list(list(
      as.POSIXct("2020-06-01 12:00:00", tz = "UTC"),
      NULL
    ))
  )
  expect_identical(
    extent$temporal$interval[[1]][[1]],
    "2020-06-01T12:00:00Z"
  )
  expect_null(extent$temporal$interval[[1]][[2]])

  # reversed range still errors, compared as instants
  expect_error(
    stac_extent(
      spatial_bbox = list(c(0, 0, 1, 1)),
      temporal_interval = list(list(
        as.Date("2021-01-01"),
        as.Date("2020-01-01")
      ))
    ),
    "must be >= start"
  )
})

test_that("search_items accepts R date/time objects as the datetime query", {
  catalog <- search_test_catalog()

  # length-1 POSIXct: an instant
  expect_setequal(
    result_ids(search_items(
      catalog,
      datetime = as.POSIXct("2020-06-01 00:00:00", tz = "UTC")
    )),
    "a1"
  )

  # length-2 with NA open end
  expect_setequal(
    result_ids(search_items(
      catalog,
      datetime = c(as.POSIXct("2022-01-01", tz = "UTC"), NA)
    )),
    "b1"
  )

  # Date range
  expect_setequal(
    result_ids(search_items(
      catalog,
      datetime = c(as.Date("2021-01-01"), as.Date("2021-12-31"))
    )),
    "a2"
  )

  expect_error(
    search_items(catalog, datetime = c(NA, NA)),
    "at least one non-NA"
  )
  expect_error(
    search_items(catalog, datetime = as.POSIXct(c(1, 2, 3), origin = "1970-01-01", tz = "UTC")),
    "length 1"
  )
})
