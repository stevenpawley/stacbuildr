test_that("an extent prints its overall bbox and interval", {
  local_reproducible_output(unicode = FALSE)
  ext <- stac_extent(
    list(c(-180, -90, 180, 90)),
    list(list("2013-01-01T00:00:00Z", NULL))
  )
  out <- capture.output(print(ext))

  expect_identical(out[[1]], "<STAC Extent>")
  expect_true(any(grepl(
    "bbox         : [-180, -90, 180, 90]",
    out,
    fixed = TRUE
  )))
  expect_true(any(grepl("2013-01-01T00:00:00Z / ..", out, fixed = TRUE)))
  # no S3 internals
  expect_false(any(grepl("@ spatial", out, fixed = TRUE)))
})

test_that("extra bboxes and intervals are counted", {
  local_reproducible_output(unicode = FALSE)
  ext <- stac_extent(
    list(c(-180, -90, 180, 90), c(-10, -10, 10, 10)),
    list(
      list("2013-01-01T00:00:00Z", NULL),
      list("2020-01-01T00:00:00Z", "2021-01-01T00:00:00Z")
    )
  )
  out <- capture.output(print(ext))

  expect_true(any(grepl("sub-regions  : 1", out, fixed = TRUE)))
  expect_true(any(grepl("sub-periods  : 1", out, fixed = TRUE)))
})

test_that("spatial and temporal halves hold their entries as plain lists", {
  local_reproducible_output(unicode = FALSE)
  ext <- stac_extent(
    list(c(-180, -90, 180, 90), c(-10, -10, 10, 10)),
    list(
      list("2013-01-01T00:00:00Z", NULL),
      list("2020-01-01T00:00:00Z", "2021-01-01T00:00:00Z")
    )
  )

  expect_identical(ext$spatial$bbox[[2]], c(-10, -10, 10, 10))
  expect_identical(
    ext$temporal$interval[[2]],
    list("2020-01-01T00:00:00Z", "2021-01-01T00:00:00Z")
  )
})

test_that("geometry coordinates are summarised by position count", {
  local_reproducible_output(unicode = FALSE)

  poly <- stac_geometry(
    type = "Polygon",
    coordinates = list(list(c(0, 0), c(1, 0), c(1, 1), c(0, 0)))
  )
  out <- capture.output(print(poly))
  expect_identical(out[[1]], "<Geometry>")
  expect_true(any(grepl("Polygon", out, fixed = TRUE)))
  expect_true(any(grepl("4 positions", out, fixed = TRUE)))

  pt <- stac_geometry(type = "Point", coordinates = c(-105, 40))
  out <- capture.output(print(pt))
  expect_true(any(grepl("[-105, 40]", out, fixed = TRUE)))
})
