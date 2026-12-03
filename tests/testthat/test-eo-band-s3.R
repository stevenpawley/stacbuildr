test_that("eo_band returns a plain list in the band's JSON form", {
  band <- eo_band(
    name = "B4",
    common_name = "red",
    center_wavelength = 0.665,
    nodata = 0
  )

  expect_type(band, "list")
  expect_false(inherits(band, "stac_object"))
  expect_equal(band$name, "B4")
  expect_equal(band$common_name, "red")
  expect_equal(band$center_wavelength, 0.665)
  expect_equal(band$nodata, 0)
})

test_that("EO bands are stored as their plain JSON form", {
  item <- stac_item(
    id = "eo",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2023-01-01T00:00:00Z"
  ) |>
    add_asset("B4", href = "./B4.tif") |>
    add_eo_extension(bands = list(eo_band("B4", "red")), asset_key = "B4") |>
    add_eo_extension(bands = list(eo_band("B4", "red")))

  # Extension sub-objects live in the item as the plain lists that serialise
  # to the same JSON a reader gets back, so a round-trip needs no class
  # reconstruction.
  expect_identical(item$properties$`eo:bands`[[1]], eo_band("B4", "red"))
  expect_named(item$properties$`eo:bands`[[1]], c("name", "common_name"))

  json <- jsonlite::fromJSON(
    jsonlite::toJSON(as.list(item), auto_unbox = TRUE),
    simplifyVector = FALSE
  )
  expect_named(json$properties$`eo:bands`[[1]], c("name", "common_name"))
})
