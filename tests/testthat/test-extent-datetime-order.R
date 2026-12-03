datetime_extent_item <- function(id, ...) {
  stac_item(
    id = id,
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    ...
  )
}

test_that("extent endpoints are ordered by exact fractional seconds", {
  whole <- "2024-06-01T00:00:00Z"
  fraction <- "2024-06-01T00:00:00.1Z"
  later <- paste0("2024-06-01T00:00:00.1", strrep("0", 20L), "1+00:00")
  items <- list(
    datetime_extent_item("fraction", datetime = fraction),
    datetime_extent_item("whole", datetime = whole),
    datetime_extent_item("later", datetime = later)
  )

  expect_identical(
    extent_from_items(items)$temporal$interval[[1L]],
    list(whole, later)
  )
})

test_that("leap-second interval endpoints precede the next minute", {
  leap <- "2016-12-31T23:59:60Z"
  midnight <- "2017-01-01T00:00:00+00:00"
  items <- list(
    datetime_extent_item("midnight", datetime = midnight),
    datetime_extent_item(
      "leap",
      start_datetime = leap,
      end_datetime = "2016-12-31T23:59:60.25+00:00"
    )
  )

  expect_identical(
    extent_from_items(items)$temporal$interval[[1L]],
    list(leap, midnight)
  )
})

test_that("equivalent datetime spellings produce an open-ended extent", {
  first <- "2024-06-01T00:00:00.100+00:00"
  second <- "2024-06-01T00:00:00.1Z"
  items <- list(
    datetime_extent_item("first", datetime = first),
    datetime_extent_item("second", datetime = second)
  )

  expect_identical(
    extent_from_items(items)$temporal$interval[[1L]],
    list(first, NULL)
  )
  expect_identical(
    extent_from_items(rev(items))$temporal$interval[[1L]],
    list(second, NULL)
  )
})
