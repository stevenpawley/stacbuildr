eo_test_item <- function() {
  stac_item(
    id = "eo-test",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2023-06-15T00:00:00Z"
  )
}

test_that("EO item bands require a valid asset band array", {
  bands <- list(eo_band("B4", "red"))
  item <- eo_test_item()
  expect_condition(
    add_eo_extension(item, bands = bands),
    "only if an asset has valid",
    class = "rlang_error"
  )

  item <- add_asset(item, "thumbnail", href = "./thumbnail.png")
  expect_condition(
    add_eo_extension(item, bands = bands),
    "only if an asset has valid",
    class = "rlang_error"
  )

  item <- add_asset(item, "data", href = "./data.tif", `eo:bands` = bands)
  item <- add_eo_extension(item, bands = list(summary = bands[[1]]))
  expect_identical(item$properties$`eo:bands`, bands)
  expect_identical(item$assets$data$extra_fields$`eo:bands`, bands)
  expect_null(item$assets$thumbnail$extra_fields$`eo:bands`)
})

test_that("malformed EO asset bands do not permit item bands", {
  valid <- list(name = "B4", common_name = "red")
  invalid <- list(
    list(),
    list(list()),
    list(B4 = valid),
    list(valid, list(common_name = "rededge071")),
    list(list(name = "B4", common_name = NULL)),
    list(list(description = "")),
    list(list(solar_illumination = -1))
  )
  for (bands in invalid) {
    item <- add_asset(
      eo_test_item(),
      "data",
      href = "./data.tif",
      `eo:bands` = bands
    )
    expect_condition(
      add_eo_extension(item, bands = list(valid)),
      "only if an asset has valid",
      class = "rlang_error"
    )
  }
})

test_that("EO cover estimates do not require an asset", {
  item <- add_eo_extension(eo_test_item(), cloud_cover = 10, snow_cover = 0)
  expect_identical(item$properties$`eo:cloud_cover`, 10)
  expect_identical(item$properties$`eo:snow_cover`, 0)
  expect_null(item$properties$`eo:bands`)
})

test_that("EO scalar fields reject arrays and nonfinite cover estimates", {
  expect_condition(
    eo_band(name = matrix("B4")),
    "scalar",
    class = "rlang_error"
  )
  expect_condition(
    eo_band(center_wavelength = matrix(1)),
    "scalar",
    class = "rlang_error"
  )
  expect_condition(
    add_eo_extension(eo_test_item(), cloud_cover = Inf),
    "cloud_cover",
    class = "rlang_error"
  )
  expect_condition(
    add_eo_extension(eo_test_item(), snow_cover = c(1, 2)),
    "snow_cover",
    class = "rlang_error"
  )
  expect_identical(eo_band(name = c(label = "B4")), list(name = "B4"))
})

test_that("EO band arrays and objects cannot be empty", {
  item <- add_asset(eo_test_item(), "data", href = "./data.tif")
  for (key in list(NULL, "data")) {
    expect_condition(
      add_eo_extension(item, bands = list(), asset_key = key),
      "at least one EO band object",
      class = "rlang_error"
    )
    expect_condition(
      add_eo_extension(item, bands = list(list(name = NULL)), asset_key = key),
      "at least one field",
      class = "rlang_error"
    )
  }
  expect_condition(eo_band(), "at least one field", class = "rlang_error")

  band <- list(nodata = 0)
  item <- add_eo_extension(item, bands = list(band), asset_key = "data")
  expect_identical(eo_band(nodata = 0), band)
  expect_identical(item$assets$data$extra_fields$`eo:bands`, list(band))
})

test_that("EO common_name must be in the EO v1.1 enum", {
  expect_identical(
    eo_band(common_name = "yellow"),
    list(common_name = "yellow")
  )
  for (name in c("rededge071", "rededge075", "rededge078", "invalid")) {
    expect_condition(
      eo_band(common_name = name),
      "common_name",
      class = "rlang_error"
    )
  }

  item <- add_asset(eo_test_item(), "data", href = "./data.tif")
  expect_condition(
    add_eo_extension(
      item,
      bands = list(list(common_name = "nir01")),
      asset_key = "data"
    ),
    "common_name",
    class = "rlang_error"
  )
})

test_that("EO presets use v1.1 common names without losing band metadata", {
  common_names <- function(bands) {
    vapply(
      bands,
      function(band) band$common_name %||% NA_character_,
      character(1)
    )
  }
  expect_identical(common_names(sentinel2_msi_bands())[5:7], rep("rededge", 3))
  expect_identical(
    common_names(planetscope_bands())[3:5],
    c("green", "green", "yellow")
  )

  wv3 <- worldview3_bands()
  expect_identical(common_names(wv3)[5], "yellow")
  expect_identical(
    common_names(wv3)[8:17],
    c("nir08", "nir09", NA, rep("swir16", 3), rep("swir22", 3), NA)
  )
  expect_identical(
    wv3[[10]],
    eo_band("B09", center_wavelength = 1.210, full_width_half_max = 0.030)
  )
  expect_identical(
    wv3[[17]],
    eo_band("B16", center_wavelength = 2.330, full_width_half_max = 0.070)
  )

  expect_length(landsat_oli_bands(include_thermal = TRUE), 11)
  expect_length(skysat_bands(), 5)
})
