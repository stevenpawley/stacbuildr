# Tests for the extension registry (R/extension-registry.R): the single
# table of schema versions the package declares, and the helpers that read it.
# The per-extension test files already assert the exact URIs that
# add_*_extension() declares, so they pin the behaviour this refactor must
# preserve; these tests pin the registry mechanics themselves.

test_that("registry covers the bundled extensions with well-formed entries", {
  expect_setequal(
    names(stac_extension_registry),
    c(
      "classification",
      "datacube",
      "eo",
      "pointcloud",
      "projection",
      "raster",
      "scientific",
      "table",
      "vector"
    )
  )

  for (name in names(stac_extension_registry)) {
    entry <- stac_extension_registry[[name]]
    expect_match(entry$version, "^v[0-9]+\\.[0-9]+\\.[0-9]+$")

    uri <- extension_schema_uri(name)
    expect_equal(
      uri,
      paste0(
        "https://stac-extensions.github.io/",
        name,
        "/",
        entry$version,
        "/schema.json"
      )
    )

    # The print helpers parse URIs back into name + version; registry URIs
    # must round-trip through them
    expect_equal(stac_extension_names(uri), name)
    expect_equal(stac_extension_versions(uri), entry$version)
  }
})


test_that("extension_schema_uri precedence: argument, then option, then registry", {
  expect_equal(
    extension_schema_uri("eo"),
    "https://stac-extensions.github.io/eo/v1.1.0/schema.json"
  )
  expect_equal(
    extension_schema_uri("eo", version = "v9.9.9"),
    "https://stac-extensions.github.io/eo/v9.9.9/schema.json"
  )

  withr::local_options(stacbuildr.extension_versions = c(eo = "v3.0.0"))
  expect_equal(
    extension_schema_uri("eo"),
    "https://stac-extensions.github.io/eo/v3.0.0/schema.json"
  )
  # An explicit argument beats the option
  expect_equal(
    extension_schema_uri("eo", version = "v9.9.9"),
    "https://stac-extensions.github.io/eo/v9.9.9/schema.json"
  )
  # The option is per-extension; other extensions keep their registry default
  expect_equal(
    extension_schema_uri("raster"),
    "https://stac-extensions.github.io/raster/v1.1.0/schema.json"
  )
})


test_that("extension_schema_uri rejects unknown extension names", {
  expect_error(extension_schema_uri("nope"), "Unknown stacbuildr extension")
})


test_that("add_stac_extension declares the URI once, on items and collections", {
  item <- stac_item(
    id = "i1",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2020-01-01T00:00:00Z"
  )

  item <- add_stac_extension(item, "eo")
  expect_equal(item$stac_extensions, extension_schema_uri("eo"))

  # Declaring the same extension twice does not duplicate the URI
  item <- add_stac_extension(item, "eo")
  expect_length(item$stac_extensions, 1L)

  # Collections carry stac_extensions too (item- and collection-level extensions need this)
  collection <- stac_collection(
    id = "col",
    description = "d",
    license = "CC-BY-4.0",
    extent = stac_extent(
      spatial_bbox = list(c(-1, -1, 1, 1)),
      temporal_interval = list(list("2020-01-01T00:00:00Z", NULL))
    )
  )
  collection <- add_stac_extension(collection, "scientific")
  expect_equal(collection$stac_extensions, extension_schema_uri("scientific"))
})


test_that("EO and Raster writers pin v1.1 without changing other overrides", {
  withr::local_options(
    stacbuildr.extension_versions = c(
      eo = "v2.0.0",
      raster = "v2.0.0",
      scientific = "v9.9.9"
    )
  )

  item <- stac_item(
    id = "i1",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    datetime = "2020-01-01T00:00:00Z"
  ) |>
    add_asset("data", href = "./data.tif") |>
    add_eo_extension(cloud_cover = 5) |>
    add_raster_extension(list(raster_band(data_type = "uint16")), "data") |>
    add_scientific_extension(citation = "Example citation")

  expect_identical(
    item$stac_extensions,
    c(
      "https://stac-extensions.github.io/eo/v1.1.0/schema.json",
      "https://stac-extensions.github.io/raster/v1.1.0/schema.json",
      "https://stac-extensions.github.io/scientific/v9.9.9/schema.json"
    )
  )
})


test_that("band writers canonicalize matching declarations, not other URIs", {
  eo_uri <- extension_schema_uri("eo", "v1.1.0")
  raster_uri <- extension_schema_uri("raster", "v1.1.0")
  other_uri <- "https://example.com/eo/v2.0.0/schema.json#"
  item <- stac_item(
    id = "i1",
    geometry = NULL,
    datetime = "2020-01-01T00:00:00Z",
    stac_extensions = c(
      paste0(eo_uri, "#"),
      other_uri,
      eo_uri,
      paste0(raster_uri, "#")
    )
  ) |>
    add_asset("data", href = "./data.tif") |>
    add_eo_extension(cloud_cover = 5) |>
    add_raster_extension(list(raster_band(data_type = "uint16")), "data")

  expect_identical(item$stac_extensions, c(eo_uri, other_uri, raster_uri))
})


test_that("legacy EO and Raster declarations and fields round-trip without migration", {
  eo_uri <- extension_schema_uri("eo", "v2.0.0")
  raster_uri <- paste0(extension_schema_uri("raster", "v2.0.0"), "#")
  bands <- list(list(
    name = "B02",
    `eo:common_name` = "blue",
    `raster:scale` = 0.2
  ))
  item <- stac_item(
    id = "legacy",
    geometry = NULL,
    datetime = "2020-01-01T00:00:00Z",
    stac_extensions = c(eo_uri, raster_uri)
  ) |>
    add_asset("data", href = "./data.tif", bands = bands)

  dir <- withr::local_tempdir()
  original <- file.path(dir, "original.json")
  rewritten <- file.path(dir, "rewritten.json")
  write_item(item, original)
  restored <- read_stac(original)
  write_item(restored, rewritten)

  expect_identical(restored$stac_extensions, c(eo_uri, raster_uri))
  expect_identical(restored$assets$data$extra_fields$bands, bands)
  expect_identical(readLines(original), readLines(rewritten))

  eo_error <- expect_error(
    add_eo_extension(restored, cloud_cover = 5),
    "conflicting eo declarations"
  )
  expect_match(
    conditionMessage(eo_error),
    "Migrate the eo fields",
    fixed = TRUE
  )
  raster_error <- expect_error(
    add_raster_extension(restored, list(raster_band(scale = 3)), "data"),
    "conflicting raster declarations"
  )
  expect_match(
    conditionMessage(raster_error),
    "Migrate the raster fields",
    fixed = TRUE
  )
  expect_identical(restored$stac_extensions, c(eo_uri, raster_uri))
  expect_identical(restored$assets$data$extra_fields$bands, bands)
})
