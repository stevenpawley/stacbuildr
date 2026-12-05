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
  expect_identical(
    stacbuildr:::as_stac_datetime(half),
    "1970-01-01T00:00:00.5Z"
  )

  ms <- as.POSIXct(1.25, origin = "1970-01-01", tz = "UTC")
  expect_identical(stacbuildr:::as_stac_datetime(ms), "1970-01-01T00:00:01.25Z")

  # whole seconds get no fraction
  expect_identical(
    stacbuildr:::as_stac_datetime(as.POSIXct(
      60,
      origin = "1970-01-01",
      tz = "UTC"
    )),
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
  expect_error(
    stacbuildr:::as_stac_datetime("2023-01-01T00:00:00+02:00"),
    "RFC 3339"
  )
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

test_that("datetime comparison normalizes fractions and UTC spelling", {
  key <- stacbuildr:::parse_stac_datetime
  expect_identical(
    key("2024-06-01T00:00:00.09Z") < key("2024-06-01T00:00:00.1+00:00"),
    TRUE
  )
  expect_identical(
    key("2024-06-01t00:00:00.10Z") == key("2024-06-01 00:00:00.100+00:00"),
    TRUE
  )
  expect_identical(
    key("2024-06-01T00:00:00Z") == key("2024-06-01T00:00:00.000+00:00"),
    TRUE
  )
})

test_that("datetime comparison orders leap seconds within their minute", {
  key <- stacbuildr:::parse_stac_datetime
  stamps <- c(
    "2016-12-31T23:59:59.999Z",
    "2016-12-31T23:59:60Z",
    "2016-12-31T23:59:60.01+00:00",
    "2016-12-31T23:59:60.1Z",
    "2017-01-01T00:00:00Z"
  )
  for (i in seq_len(length(stamps) - 1L)) {
    expect_identical(
      key(stamps[i]) < key(stamps[i + 1L]),
      TRUE,
      info = stamps[i]
    )
  }
})

test_that("constructors and validation reject precisely reversed fractions", {
  start <- "2024-06-01T00:00:00.1Z"
  end <- paste0("2024-06-01T00:00:00.1", strrep("0", 80L), "1+00:00")
  make_item <- function(start, end) {
    stac_item(
      id = "range",
      geometry = NULL,
      start_datetime = start,
      end_datetime = end
    )
  }
  make_extent <- function(start, end) {
    stac_extent(
      spatial_bbox = list(c(0, 0, 1, 1)),
      temporal_interval = list(list(start, end))
    )
  }

  item <- make_item(start, end)
  extent <- make_extent(start, end)
  collection <- stac_collection(
    id = "range",
    description = "Time range",
    license = "MIT",
    extent = extent
  )
  expect_identical(item$properties$start_datetime, start)
  expect_identical(item$properties$end_datetime, end)
  expect_identical(extent$temporal$interval[[1]], list(start, end))
  expect_identical(validate_stac(item)$valid, TRUE)
  expect_identical(validate_stac(collection)$valid, TRUE)

  expect_condition(make_item(end, start), "must be >=", class = "rlang_error")
  expect_condition(make_extent(end, start), "must be >=", class = "rlang_error")

  item$properties$start_datetime <- end
  item$properties$end_datetime <- start
  collection$extent$temporal$interval[[1]] <- list(end, start)
  for (object in list(item, collection)) {
    result <- validate_stac(object)
    expect_identical(result$valid, FALSE)
    expect_match(result$errors, "must not be before", fixed = TRUE)
  }
})
