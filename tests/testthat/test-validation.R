test_that("validation catches invalid items", {
  # A plain list without stac_item class is an unknown type
  invalid_item <- list(type = "Feature", id = "test")
  result <- validate_stac(invalid_item)
  expect_false(result$valid)
  expect_gt(length(result$errors), 0)
})

test_that("validation catches invalid bbox", {
  # The constructor rejects a bad bbox up front, so mutate a valid item
  item <- stac_item(
    id = "test-invalid-bbox",
    geometry = list(type = "Point", coordinates = c(-104.5, 40.5)),
    bbox = c(-105, 40, -104, 41),
    datetime = "2023-06-15T17:30:00Z",
    properties = list()
  )
  item$bbox <- c(10, 20, 5, 15) # south > north

  result <- validate_stac(item)
  expect_false(result$valid)
  expect_true(any(grepl("south.*north", result$errors, ignore.case = TRUE)))
})

test_that("validation accepts a bbox crossing the antimeridian", {
  # RFC 7946 section 5.2 represents an antimeridian-crossing bbox with a west
  # value greater than the east value; this is the Fiji example from the RFC.
  item <- stac_item(
    id = "fiji",
    geometry = list(type = "Point", coordinates = c(179, -18)),
    bbox = c(177, -20, -178, -16),
    datetime = "2023-06-15T17:30:00Z"
  )

  expect_true(validate_stac(item)$valid)

  extent <- stac_extent(
    spatial_bbox = list(c(177, -20, -178, -16)),
    temporal_interval = list(list("2020-01-01T00:00:00Z", NULL))
  )
  collection <- stac_collection(
    id = "fiji",
    description = "Straddles the antimeridian",
    license = "MIT",
    extent = extent
  )

  expect_true(validate_stac(collection)$valid)
})

test_that("validation still orders latitude and elevation", {
  expect_error(
    stac_extent(
      spatial_bbox = list(c(0, 20, 1, 10)),
      temporal_interval = list(list("2020-01-01T00:00:00Z", NULL))
    ),
    "south \\(20\\) must be <= north"
  )

  expect_error(
    stac_extent(
      spatial_bbox = list(c(0, 0, 100, 1, 1, 50)),
      temporal_interval = list(list("2020-01-01T00:00:00Z", NULL))
    ),
    "min elevation \\(100\\) must be <= max elevation"
  )
})

test_that("validation catches missing datetime", {
  expect_error(
    stac_item(
      id = "test-no-datetime",
      geometry = list(type = "Point", coordinates = c(-104.5, 40.5)),
      bbox = c(-105, 40, -104, 41),
      datetime = NULL,
      properties = list()
    ),
    "datetime"
  )
})


test_that("validation catches malformed asset dictionaries after mutation", {
  asset <- stac_asset("./a.tif")
  item <- stac_item(
    id = "scene",
    geometry = NULL,
    datetime = "2024-01-01T00:00:00Z",
    assets = list(data = asset)
  )

  item$assets <- unname(item$assets)
  result <- validate_stac(item)
  expect_false(result$valid)
  expect_match(result$errors, "non-empty key")

  extent <- stac_extent(
    spatial_bbox = list(c(0, 0, 1, 1)),
    temporal_interval = list(list(NULL, NULL))
  )
  collection <- stac_collection(
    id = "collection",
    description = "Collection",
    license = "CC0-1.0",
    extent = extent,
    assets = list(data = asset)
  )
  collection$assets <- setNames(list(asset, asset), c("data", "data"))

  result <- validate_stac(collection)
  expect_false(result$valid)
  expect_match(result$errors, "unique keys")
})

test_that("validation rejects non-finite geometry coordinates", {
  # JSON cannot represent NA/NaN/Inf: they serialise to null, which the
  # official schema rejects, so the offline validator must reject them too
  for (bad in list(c(NA, 40), c(NaN, 40), c(Inf, 40), c(-105, NA))) {
    item <- stac_item(
      id = "na-coord",
      geometry = list(type = "Point", coordinates = c(-105, 40)),
      bbox = c(-105, 40, -104, 41),
      datetime = "2023-06-15T17:30:00Z"
    )
    item$geometry$coordinates <- bad
    result <- validate_stac(item)
    expect_false(result$valid)
    expect_true(any(grepl("position", result$errors)))
  }
})

test_that("validation reports a clean error for a malformed geometry type", {
  item <- stac_item(
    id = "type-vector",
    geometry = list(type = "Point", coordinates = c(-105, 40)),
    bbox = c(-105, 40, -104, 41),
    datetime = "2023-06-15T17:30:00Z"
  )
  # a length-2 type must be a validation error, not an R condition crash
  item$geometry$type <- c("Point", "Circle")
  expect_no_error(result <- validate_stac(item))
  expect_false(result$valid)
  expect_true(any(grepl("single string 'type'", result$errors)))

  item$geometry$type <- 42
  result <- validate_stac(item)
  expect_false(result$valid)
})

test_that("validation requires bbox to contain the geometry", {
  item <- stac_item(
    id = "bbox-mismatch",
    geometry = list(type = "Point", coordinates = c(50, 50)),
    bbox = c(0, 0, 1, 1),
    datetime = "2023-06-15T17:30:00Z"
  )
  result <- validate_stac(item)
  expect_false(result$valid)
  expect_true(any(grepl("bbox.*does not contain", result$errors)))
})

test_that("validation handles links with NULL rel or href without crashing", {
  item <- stac_item(
    id = "links",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2023-06-15T17:30:00Z"
  )
  link <- stac_link(rel = "self", href = "https://example.com/x.json")
  link$rel <- NULL
  item$links <- list(link)
  expect_no_error(result <- validate_stac(item))
  expect_false(result$valid)
  expect_true(any(grepl("'rel'", result$errors)))

  link <- stac_link(rel = "self", href = "https://example.com/x.json")
  link$href <- NULL
  item$links <- list(link)
  result <- validate_stac(item)
  expect_false(result$valid)
  expect_true(any(grepl("'href'", result$errors)))
})

test_that("validation rejects hrefs with whitespace or control characters", {
  item <- stac_item(
    id = "href",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2023-06-15T17:30:00Z",
    assets = list(data = stac_asset("./ok.tif"))
  )
  item$assets$data$href <- "ht tp://bad url"
  result <- validate_stac(item)
  expect_false(result$valid)
  expect_true(any(grepl("IRI-reference", result$errors)))
})

test_that("validation checks RFC 3339 UTC datetimes in item properties", {
  mk <- function() {
    stac_item(
      id = "dt",
      geometry = list(type = "Point", coordinates = c(0, 0)),
      bbox = c(0, 0, 0, 0),
      datetime = "2023-06-15T17:30:00Z"
    )
  }
  valid <- c(
    "2023-06-15T17:30:00Z",
    "2023-06-15T17:30:00+00:00",
    "2023-06-15T17:30:00.123Z",
    "2020-02-29T00:00:00Z", # leap day
    "2023-06-15T17:30:60Z" # leap second
  )
  invalid <- c(
    "not-a-date",
    "2023-06-15 17:30:00", # no timezone
    "2023-06-15T17:30:00+02:00", # STAC requires UTC (Z or +00:00)
    "2023-06-15T17:30:00z", # schema pattern requires uppercase Z
    "2023-02-30T00:00:00Z", # impossible date
    "2023-13-01T00:00:00Z",
    "2023-06-15T24:00:00Z",
    "2023-6-5T7:3:0Z"
  )
  for (d in valid) {
    item <- mk()
    item$properties$datetime <- d
    expect_true(validate_stac(item)$valid, info = d)
  }
  for (d in invalid) {
    item <- mk()
    item$properties$datetime <- d
    result <- validate_stac(item)
    expect_false(result$valid, info = d)
    expect_true(any(grepl("RFC 3339", result$errors)), info = d)
  }
})

test_that("validation enforces the datetime / start_datetime / end_datetime rules", {
  # schema rule: 'datetime' key required; null only with both start and end
  item <- stac_item(
    id = "range",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = NULL,
    start_datetime = "2020-01-01T00:00:00Z",
    end_datetime = "2020-12-31T00:00:00Z"
  )
  expect_true(validate_stac(item)$valid)

  # start/end without the datetime key at all is invalid
  item$properties <- list(
    start_datetime = "2020-01-01T00:00:00Z",
    end_datetime = "2020-12-31T00:00:00Z"
  )
  result <- validate_stac(item)
  expect_false(result$valid)
  expect_true(any(grepl("properties\\$datetime.*required", result$errors)))

  # null datetime without start/end is invalid
  item$properties <- list(datetime = NULL)
  result <- validate_stac(item)
  expect_false(result$valid)

  # a range that ends before it starts is invalid
  item$properties <- list(
    datetime = NULL,
    start_datetime = "2021-01-01T00:00:00Z",
    end_datetime = "2020-01-01T00:00:00Z"
  )
  result <- validate_stac(item)
  expect_false(result$valid)
  expect_true(any(grepl("must not be before", result$errors)))
})

test_that("validation checks stac_version shape and warns on untargeted versions", {
  item <- stac_item(
    id = "v",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2023-06-15T17:30:00Z"
  )
  item$stac_version <- 42
  expect_false(validate_stac(item)$valid)

  item$stac_version <- "not-a-version"
  expect_false(validate_stac(item)$valid)

  item$stac_version <- "1.0.0"
  result <- validate_stac(item)
  expect_true(result$valid)
  expect_length(result$warnings, 1)
  expect_match(result$warnings, "1.0.0")
})

test_that("validation checks collection extent intervals and bbox list", {
  extent <- stac_extent(
    spatial_bbox = list(c(0, 0, 1, 1)),
    temporal_interval = list(list("2020-01-01T00:00:00Z", NULL))
  )
  mk <- function() {
    stac_collection(
      id = "c",
      description = "d",
      license = "MIT",
      extent = extent
    )
  }

  col <- mk()
  col$extent$spatial$bbox <- list()
  result <- validate_stac(col)
  expect_false(result$valid)
  expect_true(any(grepl("at least one bbox", result$errors)))

  col <- mk()
  col$extent$temporal$interval <- list(list("not-a-date", NULL))
  result <- validate_stac(col)
  expect_false(result$valid)
  expect_true(any(grepl("RFC 3339", result$errors)))

  col <- mk()
  col$extent$temporal$interval <- list(list(
    "2021-01-01T00:00:00Z",
    "2020-01-01T00:00:00Z"
  ))
  result <- validate_stac(col)
  expect_false(result$valid)
  expect_true(any(grepl("must not be before", result$errors)))

  # open-ended and valid closed intervals still pass
  col <- mk()
  expect_true(validate_stac(col)$valid)
  col$extent$temporal$interval <- list(list(
    "2020-01-01T00:00:00Z",
    "2021-01-01T00:00:00Z"
  ))
  expect_true(validate_stac(col)$valid)
})

test_that("suppress_unknown_format_warnings muffles ajv unknown-format warnings", {
  expect_silent(
    suppress_unknown_format_warnings(
      warning(
        'unknown format "iri" ignored in schema at path "#/properties/href"'
      )
    )
  )
})

test_that("suppress_unknown_format_warnings lets other warnings through", {
  expect_warning(
    suppress_unknown_format_warnings(warning("something actually wrong")),
    "something actually wrong"
  )
})

test_that("suppress_unknown_format_warnings returns the expression value", {
  expect_equal(suppress_unknown_format_warnings(41 + 1), 42)
})
