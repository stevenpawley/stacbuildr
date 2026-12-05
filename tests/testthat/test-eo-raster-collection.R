band_test_collection <- function(stac_extensions = NULL) {
  stac_collection(
    id = "scenes",
    description = "Example scenes",
    license = "CC-BY-4.0",
    extent = stac_extent(
      spatial_bbox = list(c(-1, -1, 1, 1)),
      temporal_interval = list(list("2020-01-01T00:00:00Z", NULL))
    ),
    stac_extensions = stac_extensions
  )
}

band_test_item <- function(id, stac_extensions = NULL) {
  stac_item(
    id = id,
    geometry = NULL,
    datetime = "2020-01-01T00:00:00Z",
    stac_extensions = stac_extensions
  )
}

test_that("item assets declare the copied band extensions and preserve band order", {
  withr::local_options(
    stacbuildr.extension_versions = c(
      eo = "v2.0.0",
      raster = "v2.0.0"
    )
  )
  eo_uri <- extension_schema_uri("eo", "v1.1.0")
  raster_uri <- extension_schema_uri("raster", "v1.1.0")
  other_uri <- "https://example.com/other/v1.0.0/schema.json"
  item <- band_test_item("one") |>
    add_asset("data", href = "./data.tif", roles = "data") |>
    add_eo_extension(
      bands = list(eo_band("B4", "red"), eo_band("B3", "green")),
      asset_key = "data"
    ) |>
    add_raster_extension(
      bands = list(
        raster_band(
          data_type = "uint16",
          statistics = raster_statistics(mean = 3)
        ),
        raster_band(
          data_type = "uint8",
          statistics = raster_statistics(mean = 7)
        )
      ),
      asset_key = "data"
    )
  collection <- band_test_collection(c(other_uri, paste0(eo_uri, "#"))) |>
    add_item(item) |>
    add_item_assets() |>
    add_item_assets()

  json <- jsonlite::fromJSON(stac_to_json(collection), simplifyVector = FALSE)
  definition <- json$item_assets$data
  expect_identical(json$stac_extensions, list(other_uri, eo_uri, raster_uri))
  expect_identical(definition$roles, list("data"))
  expect_null(definition$href)
  expect_identical(
    definition$`eo:bands`,
    list(
      list(name = "B4", common_name = "red"),
      list(name = "B3", common_name = "green")
    )
  )
  expect_identical(
    definition$`raster:bands`,
    list(
      list(data_type = "uint16", scale = 1L, offset = 0L),
      list(data_type = "uint8", scale = 1L, offset = 0L)
    )
  )
})

test_that("stripping statistics omits raster:bands when a band would be empty", {
  bands <- list(
    raster_band(
      statistics = raster_statistics(mean = 3),
      scale = NULL,
      offset = NULL
    ),
    raster_band(data_type = "uint8")
  )
  item <- band_test_item("one") |>
    add_asset("data", href = "./data.tif", title = "Image", roles = "data") |>
    add_raster_extension(bands, "data")
  collection <- band_test_collection() |>
    add_item(item)
  expect_snapshot(collection <- add_item_assets(collection))

  definition <- as.list(collection)$item_assets$data
  expect_named(definition, c("title", "roles"))
  expect_null(collection$stac_extensions)
  expect_identical(
    attr(collection, "stac_items")[[
      1L
    ]]$assets$data$extra_fields$`raster:bands`,
    bands
  )
})

test_that("item assets use the first source's explicit schema for each key", {
  eo_uri <- extension_schema_uri("eo", "v2.0.0")
  raster_uri <- extension_schema_uri("raster", "v2.0.0")
  bands <- list(list(
    name = "B4",
    `eo:common_name` = "red",
    `raster:scale` = 0.1
  ))
  first <- band_test_item("first", c(eo_uri, paste0(raster_uri, "#"))) |>
    add_asset("data", href = "./first.tif", roles = "data", bands = bands)
  second <- band_test_item("second") |>
    add_asset("data", href = "./second.tif", roles = "data") |>
    add_eo_extension(bands = list(eo_band("B4", "red")), asset_key = "data")

  collection <- band_test_collection() |>
    add_item(list(first, second)) |>
    add_item_assets()
  expect_identical(collection$stac_extensions, c(eo_uri, raster_uri))
  expect_identical(as.list(collection)$item_assets$data$bands, bands)
})

test_that("only known asset fields get an inferred v1.1 declaration", {
  withr::local_options(stacbuildr.extension_versions = c(eo = "v2.0.0"))
  inferred <- band_test_item("inferred") |>
    add_asset("data", href = "./data.tif", roles = "data", `eo:cloud_cover` = 5)
  collection <- band_test_collection() |>
    add_item(inferred) |>
    add_item_assets()
  expect_identical(
    collection$stac_extensions,
    extension_schema_uri("eo", "v1.1.0")
  )

  nested <- band_test_item("nested") |>
    add_asset(
      "data",
      href = "./data.tif",
      bands = list(list(`eo:common_name` = "red"))
    )
  expect_error(
    add_item_assets(add_item(band_test_collection(), nested)),
    "Cannot use the eo v1.1 schema",
    fixed = TRUE
  )

  direct <- band_test_item("direct") |>
    add_asset("data", href = "./data.tif", `raster:scale` = 0.1)
  expect_error(
    add_item_assets(add_item(band_test_collection(), direct)),
    "Cannot use the raster v1.1 schema",
    fixed = TRUE
  )
})

test_that("item assets reject competing extension versions instead of mixing them", {
  eo_v1 <- extension_schema_uri("eo", "v1.1.0")
  eo_v2 <- extension_schema_uri("eo", "v2.0.0")
  first <- band_test_item("first", eo_v1) |>
    add_asset("first", href = "./first.tif", `eo:cloud_cover` = 5)
  second <- band_test_item("second", eo_v2) |>
    add_asset("second", href = "./second.tif", `eo:cloud_cover` = 5)
  expect_error(
    add_item_assets(add_item(band_test_collection(eo_v2), first)),
    "conflicting eo declarations"
  )
  expect_error(
    add_item_assets(add_item(band_test_collection(), list(first, second))),
    "conflicting eo declarations"
  )

  second$stac_extensions <- c(eo_v1, eo_v2)
  expect_error(
    add_item_assets(add_item(band_test_collection(), second)),
    "Source item .* has conflicting eo declarations"
  )
})
