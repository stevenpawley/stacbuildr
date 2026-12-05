# Validates serialised output against the official JSON Schemas published at
# schemas.stacspec.org.
#
# The rest of the suite asserts on R objects, which cannot see the class of bug
# that only appears once an object becomes JSON: a length-1 vector unboxed to a
# scalar where the schema wants an array, a list element dropped instead of
# written as null, or a field whose presence depends on a link. These tests
# close that gap by checking the bytes that are actually written.
#
# They need the network, so they skip when it is unavailable. bundle_schema_url()
# caches each schema in the session tempdir, so the downloads happen once.

skip_if_no_schema_validation <- function() {
  skip_if_not_installed("jsonvalidate") # nolint object_usage_linter
  # skip_if_offline() calls check_installed("curl"), which errors rather than
  # skipping, so check for curl first. It also implies skip_on_cran().
  skip_if_not_installed("curl") # nolint object_usage_linter
  skip_if_offline() # nolint object_usage_linter
}

expect_valid_stac <- function(object) {
  result <- validate_stac_schema(object)
  expect_true( # nolint object_usage_linter
    result$valid,
    info = paste0(
      "schema errors: ",
      paste(result$errors, collapse = "; ")
    )
  )
  invisible(result)
}

expect_invalid_stac_extension <- function(object, schema, path) {
  result <- validate_stac_schema(object)
  expect_false(result$valid) # nolint object_usage_linter
  expect_match( # nolint object_usage_linter
    result$errors,
    paste0("[", schema, "] ", path, ":"),
    fixed = TRUE,
    all = FALSE
  )
}

# Validate a written file against the schema for whatever type it declares,
# plus every extension it lists. Checks the writer's own bytes rather than a
# re-serialised object.
expect_valid_stac_file <- function(path) {
  parsed <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  version <- parsed$stac_version %||% "1.1.0"
  base <- paste0("https://schemas.stacspec.org/v", version)
  core <- switch(parsed$type,
    Feature = paste0(base, "/item-spec/json-schema/item.json"),
    Collection = paste0(base, "/collection-spec/json-schema/collection.json"),
    paste0(base, "/catalog-spec/json-schema/catalog.json")
  )

  json <- paste(readLines(path, warn = FALSE), collapse = "\n")
  errors <- run_schema_validation(json, core)
  for (uri in unlist(parsed$stac_extensions %||% list())) {
    errors <- c(errors, run_schema_validation(json, uri))
  }

  expect_true( # nolint object_usage_linter
    length(errors) == 0,
    info = paste0(basename(path), " errors: ", paste(errors, collapse = "; "))
  )
  invisible(errors)
}

test_extent <- function() {
  stac_extent(
    spatial_bbox = list(c(-120, 30, -100, 50)),
    temporal_interval = list(list(
      "2020-01-01T00:00:00Z",
      "2021-01-01T00:00:00Z"
    ))
  )
}

test_item <- function(id = "item-1", ...) {
  stac_item(
    id = id,
    geometry = list(
      type = "Polygon",
      coordinates = list(list(
        c(-120, 30),
        c(-100, 30),
        c(-100, 50),
        c(-120, 50),
        c(-120, 30)
      ))
    ),
    bbox = c(-120, 30, -100, 50),
    datetime = "2020-06-01T00:00:00Z",
    ...
  ) |>
    add_asset(
      "data",
      href = "./data.tif",
      type = "image/tiff; application=geotiff",
      roles = "data"
    )
}

test_that("core objects validate against the published schemas", {
  skip_if_no_schema_validation()

  expect_valid_stac(stac_catalog(id = "c", description = "A catalog"))
  expect_valid_stac(stac_collection(
    id = "col",
    description = "A collection",
    license = "CC-BY-4.0",
    extent = test_extent()
  ))
  expect_valid_stac(test_item())
})

test_that("STAC 1.1 item bands require a core bands field on an asset", {
  skip_if_no_schema_validation()

  item <- test_item()
  expect_identical(item$stac_version, "1.1.0")
  item$properties$bands <- list(list(name = "B4"))

  result <- validate_stac_schema(item, validate_extensions = FALSE)
  expect_identical(result$valid, FALSE)
  expect_match(result$errors, "/properties/bands", fixed = TRUE, all = FALSE)

  # The similarly named EO extension field is not a core bands companion.
  item$assets$data$extra_fields[["eo:bands"]] <- list(list(name = "B4"))
  result <- validate_stac_schema(item, validate_extensions = FALSE)
  expect_identical(result$valid, FALSE)
  expect_match(result$errors, "/properties/bands", fixed = TRUE, all = FALSE)

  # Presence, not a nonempty array, is what the schema's conditional checks.
  item$assets$data$extra_fields$bands <- list()
  json <- stac_to_json(item)
  expect_match(json, '"bands":\\[\\]', all = FALSE)
  expect_identical(
    validate_stac_schema(item, validate_extensions = FALSE)$valid,
    TRUE
  )
})

test_that("the schema permits an empty band object but the spec does not", {
  skip_if_no_schema_validation()

  # Common Metadata prose requires each Band Object to have a property.
  empty_band <- setNames(list(), character())
  for (location in c("asset", "properties")) {
    item <- test_item()
    if (location == "asset") {
      item$assets$data$extra_fields$bands <- list(empty_band)
    } else {
      item$assets$data$extra_fields$bands <- list()
      item$properties$bands <- list(empty_band)
    }

    json <- stac_to_json(item)
    expect_match(json, '"bands":\\[\\{\\}\\]', all = FALSE, info = location)
    expect_identical(
      validate_stac_schema(item, validate_extensions = FALSE)$valid,
      TRUE,
      info = location
    )
    result <- validate_stac(item)
    expect_identical(result$valid, FALSE, info = location)
    expect_match(
      result$errors,
      "bands",
      ignore.case = TRUE,
      all = FALSE,
      info = location
    )
  }
})

test_that("single-valued array fields validate against the published schemas", {
  skip_if_no_schema_validation()

  # One keyword, one provider role and one instrument: each collapses to a
  # JSON scalar under auto_unbox unless deliberately kept as an array
  expect_valid_stac(stac_collection(
    id = "col",
    description = "A collection",
    license = "CC-BY-4.0",
    extent = test_extent(),
    keywords = "dem",
    providers = list(stac_provider("ACME", roles = "host")),
    summaries = stac_summaries(platform = "landsat-8")
  ))

  expect_valid_stac(test_item(instruments = "oli"))
})

test_that("an item with a datetime range validates", {
  skip_if_no_schema_validation()

  # datetime must be present and null, with the range beside it
  expect_valid_stac(stac_item(
    id = "range",
    geometry = list(type = "Point", coordinates = c(0, 0)),
    bbox = c(0, 0, 0, 0),
    start_datetime = "2020-01-01T00:00:00Z",
    end_datetime = "2020-12-31T00:00:00Z"
  ))
})

test_that("an antimeridian bbox validates", {
  skip_if_no_schema_validation()

  expect_valid_stac(stac_item(
    id = "fiji",
    geometry = list(type = "Point", coordinates = c(179, -18)),
    bbox = c(177, -20, -178, -16),
    datetime = "2020-06-01T00:00:00Z"
  ))
})

test_that("each extension validates against its own schema", {
  skip_if_no_schema_validation()

  expect_valid_stac(add_eo_extension(
    test_item(),
    asset_key = "data",
    bands = list(eo_band("B4", "red", center_wavelength = 0.665)),
    cloud_cover = 12
  ))

  expect_valid_stac(add_raster_extension(
    test_item(),
    asset_key = "data",
    bands = list(raster_band(data_type = "uint16", nodata = 0))
  ))

  expect_valid_stac(add_classification_extension(
    test_item(),
    asset_key = "data",
    classes = list(classification_class(value = 1, name = "water"))
  ))

  expect_valid_stac(add_scientific_extension(
    test_item(),
    doi = "10.1234/abcd",
    citation = "A citation"
  ))

  expect_valid_stac(add_table_extension(
    test_item(),
    columns = list(table_column("a", type = "int64")),
    row_count = 10
  ))

  # Single-valued fields in each of these used to collapse to scalars
  expect_valid_stac(add_vector_extension(
    test_item(),
    geometry_types = "Polygon"
  ))

  expect_valid_stac(add_datacube_extension(
    test_item(),
    dimensions = list(b = cube_dimension("bands", values = "B1"))
  ))

  expect_valid_stac(add_pointcloud_extension(
    test_item(),
    count = 81590,
    type = "lidar",
    density = 1.5356,
    schemas = list(pc_schema("X", size = 8, type = "floating")),
    statistics = list(pc_statistic("X", position = 0, minimum = 0, maximum = 1))
  ))

  # pc:count is typed as an integer, so a count past R's integer range must not
  # pick up a decimal point on the way out
  expect_valid_stac(add_pointcloud_extension(
    test_item(),
    count = 5e9,
    type = "lidar"
  ))
})

eo_v11_schema <- "https://stac-extensions.github.io/eo/v1.1.0/schema.json"
raster_v11_schema <-
  "https://stac-extensions.github.io/raster/v1.1.0/schema.json"

test_that("all EO band presets validate on assets against EO v1.1", {
  skip_if_no_schema_validation()

  presets <- list(
    landsat_oli = landsat_oli_bands(),
    landsat_oli_tirs = landsat_oli_bands(include_thermal = TRUE),
    sentinel2_msi = sentinel2_msi_bands(),
    worldview3 = worldview3_bands(),
    skysat = skysat_bands(),
    planetscope = planetscope_bands()
  )
  for (preset in names(presets)) {
    bands <- presets[[preset]]
    item <- add_eo_extension(test_item(preset), bands, asset_key = "data")
    json <- jsonlite::fromJSON(stac_to_json(item), simplifyVector = FALSE)

    expect_identical(json$stac_extensions, list(eo_v11_schema))
    expect_equal(json$assets$data[["eo:bands"]], bands)
    expect_valid_stac(item)
  }
})

test_that("EO cover estimates validate without bands or assets", {
  skip_if_no_schema_validation()

  item <- test_item()
  item$assets <- list()
  item <- add_eo_extension(item, cloud_cover = 0, snow_cover = 100)
  json <- jsonlite::fromJSON(stac_to_json(item), simplifyVector = FALSE)

  expect_identical(json$stac_extensions, list(eo_v11_schema))
  expect_identical(json$properties[["eo:cloud_cover"]], 0L)
  expect_identical(json$properties[["eo:snow_cover"]], 100L)
  expect_null(json$properties[["eo:bands"]])
  expect_valid_stac(item)
})

test_that("EO item band summaries validate when an asset has EO bands", {
  skip_if_no_schema_validation()

  bands <- list(eo_band("B4", "red", center_wavelength = 0.665))
  item <- test_item() |>
    add_asset("thumbnail", href = "./thumbnail.png") |>
    add_eo_extension(bands = bands, asset_key = "data") |>
    add_eo_extension(bands = bands)
  json <- jsonlite::fromJSON(stac_to_json(item), simplifyVector = FALSE)

  expect_identical(json$stac_extensions, list(eo_v11_schema))
  expect_equal(json$assets$data[["eo:bands"]], bands)
  expect_equal(json$properties[["eo:bands"]], bands)
  expect_valid_stac(item)
})

test_that("Raster v1.1 accepts numeric nodata, sentinels, and a histogram", {
  skip_if_no_schema_validation()

  buckets <- c(0L, 4L, 2L)
  item <- add_raster_extension(
    test_item(),
    asset_key = "data",
    bands = list(
      raster_band(
        data_type = "int16",
        nodata = -9999L,
        histogram = raster_histogram(
          count = 3,
          min = 0,
          max = 3,
          buckets = buckets
        )
      ),
      raster_band(data_type = "float32", nodata = NaN),
      raster_band(data_type = "float32", nodata = Inf),
      raster_band(data_type = "float32", nodata = -Inf)
    )
  )
  json <- jsonlite::fromJSON(stac_to_json(item), simplifyVector = FALSE)
  bands <- json$assets$data[["raster:bands"]]

  expect_identical(json$stac_extensions, list(raster_v11_schema))
  expect_identical(
    lapply(bands, \(band) band$nodata),
    list(-9999L, "nan", "inf", "-inf")
  )
  expect_identical(bands[[1]]$histogram$buckets, as.list(buckets))
  expect_valid_stac(item)
})

test_that("a collection with item_assets validates", {
  skip_if_no_schema_validation()

  collection <- stac_collection(
    id = "col",
    description = "A collection",
    license = "CC-BY-4.0",
    extent = test_extent()
  ) |>
    add_item(test_item()) |>
    add_item_assets()

  expect_valid_stac(collection)
})

test_that("collection item_assets validate against both EO and Raster v1.1", {
  skip_if_no_schema_validation()

  eo_bands <- list(eo_band("B4", "red"))
  raster_bands <- list(raster_band(nodata = 0, data_type = "uint16"))
  item <- test_item() |>
    add_eo_extension(bands = eo_bands, asset_key = "data") |>
    add_raster_extension(bands = raster_bands, asset_key = "data")
  collection <- stac_collection(
    id = "col",
    description = "A collection",
    license = "CC-BY-4.0",
    extent = test_extent()
  ) |>
    add_item(item) |>
    add_item_assets()
  json <- jsonlite::fromJSON(stac_to_json(collection), simplifyVector = FALSE)

  expect_setequal(json$stac_extensions, list(eo_v11_schema, raster_v11_schema))
  expect_equal(json$item_assets$data[["eo:bands"]], eo_bands)
  expect_equal(json$item_assets$data[["raster:bands"]], raster_bands)
  expect_valid_stac(collection)
})

# Negative tests: prove the schema validation actually rejects bad objects,
# so a silent pass cannot be mistaken for "validates well".
test_that("schema validation rejects structurally invalid items", {
  skip_if_no_schema_validation()

  expect_invalid <- function(object, pattern) {
    result <- validate_stac_schema(object)
    expect_false(
      result$valid,
      info = paste0(
        "unexpectedly valid; errors: ",
        paste(result$errors, collapse = "; ")
      )
    )
    expect_true(
      any(grepl(pattern, result$errors)),
      info = paste0(
        "no error matching /",
        pattern,
        "/ in: ",
        paste(result$errors, collapse = "; ")
      )
    )
    invisible(result)
  }

  item <- test_item()
  item$type <- "NotAFeature"
  expect_invalid(item, "/type")

  item <- test_item()
  item$id <- ""
  expect_invalid(item, "/id")

  item <- test_item()
  item$properties <- NULL
  expect_invalid(item, "/properties")

  # NA serialises to JSON null, which the schema rejects
  item <- test_item()
  item$geometry$coordinates <- list(list(c(NA, NA)))
  expect_invalid(item, "/geometry")

  # the schema (via common.json -> datetime.json) enforces date-time format
  # and a UTC-only pattern
  item <- test_item()
  item$properties$datetime <- "not-a-date"
  expect_invalid(item, "/properties/datetime")

  item <- test_item()
  item$properties$datetime <- "2023-01-01T00:00:00+02:00"
  expect_invalid(item, "/properties/datetime")

  # a malformed stac_version gets a clean error, not a download failure
  item <- test_item()
  item$stac_version <- "not-a-version"
  expect_invalid(item, "stac_version")
})

test_that("EO v1.1 rejects item-only bands and invalid EO values", {
  skip_if_no_schema_validation()

  # Bypass the extension helpers so the published schema sees the bad fields.
  item <- test_item(stac_extensions = eo_v11_schema)
  item$properties[["eo:bands"]] <- list(list(name = "B4", common_name = "red"))
  expect_invalid_stac_extension(item, eo_v11_schema, "/properties/eo:bands")

  item <- test_item(stac_extensions = eo_v11_schema)
  item$assets$data$extra_fields[["eo:bands"]] <- list(
    list(common_name = "rededge071")
  )
  expect_invalid_stac_extension(
    item,
    eo_v11_schema,
    "/assets/data/eo:bands/0/common_name"
  )

  item <- test_item(stac_extensions = eo_v11_schema)
  item$properties[["eo:cloud_cover"]] <- 101
  item$properties[["eo:snow_cover"]] <- -1
  for (field in c("eo:cloud_cover", "eo:snow_cover")) {
    expect_invalid_stac_extension(
      item,
      eo_v11_schema,
      paste0("/properties/", field)
    )
  }
})

test_that("Raster v1.1 rejects invalid nodata, data types, and histograms", {
  skip_if_no_schema_validation()

  invalid <- list(
    nodata = list(nodata = "NaN"),
    data_type = list(data_type = "not-a-type"),
    `histogram/buckets` = list(
      histogram = list(
        count = 2,
        min = 0,
        max = 2,
        buckets = c(1L, 2L)
      )
    )
  )
  item <- test_item(stac_extensions = raster_v11_schema)
  for (path in names(invalid)) {
    item$assets$data$extra_fields[["raster:bands"]] <- list(invalid[[path]])
    expect_invalid_stac_extension(
      item,
      raster_v11_schema,
      paste0("/assets/data/raster:bands/0/", path)
    )
  }
})

# The published GeoJSON schema checks structure but NOT ring closure or
# coordinate ranges, so those bad geometries pass schema validation; the
# offline validator exists precisely to catch them. Pin both sides of that
# contract so a schema change or a regression in either validator is visible.
test_that("schema cannot check ring closure or coordinate ranges; validate_stac can", {
  skip_if_no_schema_validation()

  unclosed <- test_item()
  unclosed$geometry <- list(
    type = "Polygon",
    coordinates = list(list(c(0, 0), c(1, 0), c(1, 1), c(0, 1)))
  )
  unclosed$bbox <- c(0, 0, 1, 1)
  expect_true(validate_stac_schema(unclosed)$valid) # schema limitation
  expect_false(validate_stac(unclosed)$valid) # caught offline
  expect_true(any(grepl("not closed", validate_stac(unclosed)$errors)))

  out_of_range <- test_item()
  out_of_range$geometry <- list(type = "Point", coordinates = c(200, 40))
  out_of_range$bbox <- c(200, 40, 200, 40)
  expect_true(validate_stac_schema(out_of_range)$valid) # schema limitation
  expect_false(validate_stac(out_of_range)$valid) # caught offline
  expect_true(any(grepl("longitude", validate_stac(out_of_range)$errors)))
})

# Every written file in a full tree, for each of the three link layouts
for (layout in c("self-contained", "relative", "absolute")) {
  local({
    catalog_type <- layout

    test_that(paste0("a written ", catalog_type, " catalog validates"), {
      skip_if_no_schema_validation()

      collection <- stac_collection(
        id = "col-a",
        description = "A collection",
        license = "CC-BY-4.0",
        extent = test_extent()
      ) |>
        add_item(test_item())

      catalog <- stac_catalog(id = "root", description = "Root") |>
        add_child(
          add_child(stac_catalog(id = "sub", description = "Sub"), collection)
        )

      path <- withr::local_tempdir()
      base_url <- if (catalog_type == "self-contained") {
        NULL
      } else {
        "https://example.com/stac"
      }
      write_stac(
        catalog,
        path,
        catalog_type = catalog_type,
        overwrite = TRUE,
        base_url = base_url
      )

      files <- list.files(
        path,
        pattern = "[.]json$",
        recursive = TRUE,
        full.names = TRUE
      )
      expect_length(files, 4)
      for (file in files) {
        expect_valid_stac_file(file)
      }
    })
  })
}
