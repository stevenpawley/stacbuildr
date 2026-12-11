skip_if_not_installed("terra")
skip_if_not_installed("sf")

tif <- test_path("testdata", "L7_ETMs.tif")

test_that("item_from_terra creates a valid item from a SpatRaster", {
  r <- terra::rast(tif)

  item <- item_from_terra(
    r,
    href = tif,
    id = "L7_ETMs",
    datetime = "2023-06-15T10:30:00Z"
  )

  expect_true(inherits(item, "stac_item"))
  expect_equal(item$id, "L7_ETMs")
  expect_equal(item$type, "Feature")
  expect_equal(item$properties$datetime, "2023-06-15T10:30:00Z")

  # Geometry should be a polygon (extent reprojected to WGS84)
  expect_equal(item$geometry$type, "Polygon")

  # bbox should be in WGS84 (northeast Brazil, ~35°W / 8°S)
  bbox <- item$bbox
  expect_length(bbox, 4)
  expect_true(bbox[1] > -36 && bbox[1] < -34) # xmin
  expect_true(bbox[2] > -9 && bbox[2] < -7) # ymin
  expect_true(bbox[3] > -36 && bbox[3] < -34) # xmax
  expect_true(bbox[4] > -9 && bbox[4] < -7) # ymax
})

test_that("item_from_terra derives id from href when id is NULL", {
  r <- terra::rast(tif)

  item <- item_from_terra(
    r,
    href = tif,
    datetime = "2023-06-15T10:30:00Z"
  )

  expect_equal(item$id, "L7_ETMs")
})

test_that("item_from_terra adds the main asset with correct fields", {
  r <- terra::rast(tif)

  item <- item_from_terra(
    r,
    href = tif,
    id = "L7_ETMs",
    datetime = "2023-06-15T10:30:00Z",
    asset_key = "data",
    asset_roles = c("data")
  )

  expect_true("data" %in% names(item$assets))
  expect_equal(item$assets$data$href, gsub("\\\\", "/", normalizePath(tif)))
  expect_equal(item$assets$data$type, "image/tiff; application=geotiff")
  expect_equal(item$assets$data$roles, "data")
})

test_that("item_from_terra adds raster extension with 6 band objects", {
  r <- terra::rast(tif)

  item <- item_from_terra(
    r,
    href = tif,
    id = "L7_ETMs",
    datetime = "2023-06-15T10:30:00Z",
    add_raster_bands = TRUE
  )

  raster_ext <- "https://stac-extensions.github.io/raster/v1.1.0/schema.json"
  expect_true(raster_ext %in% item$stac_extensions)

  bands <- item$assets$data$extra_fields$`raster:bands`
  expect_length(bands, 6)
  expect_equal(bands[[1]]$data_type, "uint8")
  expect_equal(bands[[1]][["spatial_resolution"]], 28.5)
})

test_that("item_from_terra skips raster extension when add_raster_bands is FALSE", {
  r <- terra::rast(tif)

  item <- item_from_terra(
    r,
    href = tif,
    id = "L7_ETMs",
    datetime = "2023-06-15T10:30:00Z",
    add_raster_bands = FALSE
  )

  raster_ext <- "https://stac-extensions.github.io/raster/v1.1.0/schema.json"
  expect_false(raster_ext %in% item$stac_extensions)
  expect_null(item$assets$data$extra_fields$`raster:bands`)
})

test_that("item_from_terra adds projection extension for non-WGS84 CRS", {
  r <- terra::rast(tif)

  item <- item_from_terra(
    r,
    href = tif,
    id = "L7_ETMs",
    datetime = "2023-06-15T10:30:00Z"
  )

  proj_ext <- "https://stac-extensions.github.io/projection/v2.1.0/schema.json"
  expect_true(proj_ext %in% item$stac_extensions)

  expect_equal(item$properties$`proj:code`, "EPSG:31985")
  expect_false(is.null(item$properties$`proj:wkt2`))
  expect_equal(item$properties$`proj:shape`, c(352L, 349L)) # rows (y), cols (x)
  expect_length(item$properties$`proj:transform`, 6)
  expect_equal(item$properties$`proj:transform`[[1]], 28.5) # x pixel size
  expect_equal(item$properties$`proj:transform`[[5]], -28.5) # y pixel size (negative)
})

test_that("item_from_terra validates correctly", {
  r <- terra::rast(tif)

  item <- item_from_terra(
    r,
    href = tif,
    id = "L7_ETMs",
    datetime = "2023-06-15T10:30:00Z"
  )

  result <- validate_stac(item)
  expect_true(result$valid)
})

test_that("item_from_terra keeps a time range instead of filling in datetime", {
  r <- terra::rast(tif)

  # A range stands in for `datetime`, so neither the "no datetime" fallback
  # nor stac_item()'s "both provided" warning should fire
  expect_no_warning(
    item <- item_from_terra(
      r,
      href = tif,
      id = "L7_ETMs",
      start_datetime = "2023-06-01T00:00:00Z",
      end_datetime = "2023-06-30T23:59:59Z"
    )
  )

  expect_null(item$properties$datetime)
  expect_equal(item$properties$start_datetime, "2023-06-01T00:00:00Z")
  expect_equal(item$properties$end_datetime, "2023-06-30T23:59:59Z")
})

test_that("item_from_terra falls back to current time when no datetime is given", {
  r <- terra::rast(tif)

  expect_warning(
    item <- item_from_terra(r, href = tif, id = "L7_ETMs"),
    "No datetime provided"
  )

  expect_match(item$properties$datetime, "^[0-9]{4}-[0-9]{2}-[0-9]{2}T")
})

test_that("bands_from_terra returns one band object per band", {
  r <- terra::rast(tif)
  bands <- bands_from_terra(r)

  expect_length(bands, 6)
  expect_equal(bands[[1]]$data_type, "uint8")
  expect_equal(bands[[1]]$spatial_resolution, 28.5)
  expect_length(bands[[1]]$statistics, 0)
})

test_that("bands_from_terra calculates statistics when requested", {
  r <- terra::rast(tif)
  bands <- bands_from_terra(r, calculate_statistics = TRUE)

  expect_length(bands, 6)

  for (band in bands) {
    expect_true(length(band$statistics) > 0)
    expect_true(band$statistics$minimum <= band$statistics$maximum)
    expect_true(band$statistics$valid_percent > 0)
    expect_true(band$statistics$valid_percent <= 100)
  }
})

test_that("item_from_terra errors on non-SpatRaster input", {
  expect_error(
    item_from_terra(
      "not_a_SpatRaster",
      href = tif,
      datetime = "2023-06-15T10:30:00Z"
    ),
    "'terra_obj' must be a SpatRaster object"
  )
})

test_that("item_from_terra works without href when id is supplied", {
  r <- terra::rast(tif)

  expect_warning(
    item <- item_from_terra(
      r,
      id = "L7_ETMs",
      datetime = "2023-06-15T10:30:00Z"
    ),
    "raster:bands"
  )

  expect_equal(item$id, "L7_ETMs")
  expect_length(item$assets, 0)
})

test_that("item_from_terra warns when the raster cannot be added as an asset", {
  r <- terra::rast(tif)

  # Without an href there is no URI to attach the raster to. The asset and the
  # bands it would carry are reported once, not once each.
  warnings <- character()
  withCallingHandlers(
    item <- item_from_terra(
      r,
      id = "L7_ETMs",
      datetime = "2023-06-15T10:30:00Z"
    ),
    warning = function(cnd) {
      warnings <<- c(warnings, conditionMessage(cnd))
      invokeRestart("muffleWarning")
    }
  )

  expect_length(warnings, 1)
  expect_match(warnings, "not added as an asset")
  expect_match(warnings, "raster:bands")
  expect_length(item$assets, 0)

  # The bands note is dropped when the bands were not requested
  expect_warning(
    item_from_terra(
      r,
      id = "L7_ETMs",
      datetime = "2023-06-15T10:30:00Z",
      add_raster_bands = FALSE
    ),
    "not added as an asset"
  )
})

test_that("item_from_terra errors when both href and id are NULL", {
  r <- terra::rast(tif)

  expect_error(
    item_from_terra(r, datetime = "2023-06-15T10:30:00Z"),
    "'id' is required when 'href' is not provided"
  )
})

test_that("item_from_terra records the CRS authority in proj:code", {
  skip_if_not_installed("terra")

  make <- function(crs) {
    r <- terra::rast(
      nrows = 4,
      ncols = 4,
      xmin = 0,
      xmax = 1,
      ymin = 0,
      ymax = 1,
      crs = crs
    )
    terra::values(r) <- 1
    r
  }

  # OGC:CRS84 is WGS84 lon/lat and has no EPSG code; proj:code carries the
  # authority alongside the code, so it is recorded as-is
  # (add_raster_bands = FALSE: raster:bands is defined on assets, and without
  # an href there is no asset to attach them to)
  item <- NULL
  expect_warning(
    item <- item_from_terra(
      make("OGC:CRS84"),
      id = "crs84",
      datetime = "2020-01-01T00:00:00Z",
      add_raster_bands = FALSE
    ),
    "not added as an asset"
  )
  expect_equal(item$properties$`proj:code`, "OGC:CRS84")
  expect_equal(item$bbox, c(0, 0, 1, 1), ignore_attr = TRUE)

  # An EPSG code is recorded with its authority prefix. Without an href there
  # is no asset to carry raster:bands, so skipping them warns
  expect_warning(
    utm <- item_from_terra(
      make("EPSG:32633"),
      id = "utm",
      datetime = "2020-01-01T00:00:00Z"
    ),
    "raster:bands"
  )
  expect_equal(utm$properties$`proj:code`, "EPSG:32633")
})

test_that("item_from_terra reports a missing CRS instead of failing in st_crs", {
  skip_if_not_installed("terra")

  r <- terra::rast(
    nrows = 4,
    ncols = 4,
    xmin = 0,
    xmax = 1,
    ymin = 0,
    ymax = 1,
    crs = ""
  )
  terra::values(r) <- 1

  # terra reports a missing CRS as "", which st_crs() rejects as "invalid crs"
  expect_error(
    item_from_terra(r, id = "none", datetime = "2020-01-01T00:00:00Z"),
    "no CRS"
  )

  # reproject_to_wgs84 = FALSE is the escape hatch for lon/lat with no CRS set
  expect_warning(
    expect_no_error(
      item_from_terra(
        r,
        id = "none",
        datetime = "2020-01-01T00:00:00Z",
        reproject_to_wgs84 = FALSE
      )
    ),
    "raster:bands"
  )
})

test_that("band_from_file reads bands straight from a path", {
  bands <- band_from_file(tif)

  # Same result as going through terra explicitly
  expect_equal(bands, bands_from_terra(terra::rast(tif)))
  expect_length(bands, 6)
  expect_equal(bands[[1]]$data_type, "uint8")
  expect_equal(bands[[1]]$spatial_resolution, 28.5)
})

test_that("band_from_file calculates statistics when asked", {
  bands <- band_from_file(tif, calculate_statistics = TRUE)

  expect_length(bands, 6)
  for (band in bands) {
    expect_true(length(band$statistics) > 0)
    expect_true(band$statistics$minimum <= band$statistics$maximum)
  }
})

test_that("band_from_file passes sample_size through to the statistics", {
  # A sample cannot report a wider range than the full pass over the raster
  full <- band_from_file(tif, calculate_statistics = TRUE, sample_size = NULL)
  sampled <- band_from_file(tif, calculate_statistics = TRUE, sample_size = 50L)

  expect_length(sampled, 6)
  expect_true(sampled[[1]]$statistics$minimum >= full[[1]]$statistics$minimum)
  expect_true(sampled[[1]]$statistics$maximum <= full[[1]]$statistics$maximum)
})

test_that("band_from_file errors on a file that does not exist", {
  expect_error(band_from_file(test_path("testdata", "no-such-file.tif")))
})

test_that("band_from_file output attaches to an item as raster bands", {
  item <- stac_item(
    id = "L7",
    geometry = list(type = "Point", coordinates = c(-45, -23)),
    bbox = c(-45, -23, -45, -23),
    datetime = "2023-06-15T10:30:00Z"
  )
  item <- add_asset(item, key = "data", href = tif, type = "image/tiff")
  item <- add_raster_extension(
    item,
    bands = band_from_file(tif),
    asset_key = "data"
  )

  expect_length(item$assets$data$extra_fields$`raster:bands`, 6)
  expect_equal(
    item$assets$data$extra_fields$`raster:bands`[[1]]$data_type,
    "uint8"
  )
  expect_true(any(grepl("raster/v1.1.0", item$stac_extensions)))
})

make_nodata_vrt <- function(values, .local_envir = parent.frame()) {
  file <- withr::local_tempfile(fileext = ".vrt", .local_envir = .local_envir)
  writeLines(
    c(
      '<VRTDataset rasterXSize="2" rasterYSize="2">',
      "<SRS>EPSG:4326</SRS>",
      "<GeoTransform>0,1,0,2,0,-1</GeoTransform>",
      sprintf(
        '<VRTRasterBand dataType="Float32" band="%d">%s</VRTRasterBand>',
        seq_along(values),
        ifelse(
          is.na(values),
          "",
          paste0("<NoDataValue>", values, "</NoDataValue>")
        )
      ),
      "</VRTDataset>"
    ),
    file
  )
  return(file)
}

test_that("terra puts file nodata on individual Raster bands only", {
  file <- make_nodata_vrt(c(0, NA, -9999))
  item <- item_from_terra(
    terra::rast(file),
    href = "https://example.test/raster.vrt",
    datetime = "2023-06-15T10:30:00Z"
  )
  asset <- jsonlite::fromJSON(
    stac_to_json(item),
    simplifyVector = FALSE
  )$assets$data
  bands <- asset[["raster:bands"]]
  expect_length(intersect(names(asset), "nodata"), 0L)
  expect_length(intersect(names(bands[[2]]), "nodata"), 0L)
  expect_equal(lapply(bands, `[[`, "nodata"), list(0, NULL, -9999))
  expect_equal(
    lapply(band_from_file(file), `[[`, "nodata"),
    list(0, NULL, -9999)
  )
})

test_that("terra nodata follows original band IDs across reordered sources", {
  first <- terra::rast(make_nodata_vrt(c(10, NA, 30)))
  second <- terra::rast(make_nodata_vrt(c(40, 50)))
  memory <- terra::rast(second[[1]])
  terra::values(memory) <- 42
  raster <- c(first[[c(3, 1)]], second[[2]], memory, first[[c(2, 3)]])
  expect_equal(
    lapply(bands_from_terra(raster), `[[`, "nodata"),
    list(30, 10, 50, NULL, NULL, 30)
  )
})

test_that("terra does not guess nodata when band mapping is unavailable", {
  raster <- terra::rast(make_nodata_vrt(c(10, 20)))[[2:1]]
  terra_sources <- terra::sources
  local_mocked_bindings(
    sources = \(x, nlyr = FALSE) terra_sources(x, nlyr = nlyr),
    .package = "terra"
  )
  expect_equal(
    lapply(bands_from_terra(raster), `[[`, "nodata"),
    list(NULL, NULL)
  )
})

test_that("terra serializes GDAL nonfinite nodata as Raster v1.1 strings", {
  file <- make_nodata_vrt(c("nan", "inf", "-inf"))
  item <- item_from_terra(
    terra::rast(file),
    href = file,
    datetime = "2023-06-15T10:30:00Z"
  )
  asset <- jsonlite::fromJSON(
    stac_to_json(item),
    simplifyVector = FALSE
  )$assets$data
  expect_equal(
    lapply(asset[["raster:bands"]], `[[`, "nodata"),
    list("nan", "inf", "-inf")
  )
})

test_that("terra does not extract file nodata when Raster bands are disabled", {
  file <- make_nodata_vrt(-9999)
  local_mocked_bindings(gdal_band_nodata = \(...) {
    stop("Unexpected nodata read")
  })
  item <- item_from_terra(
    terra::rast(file),
    href = file,
    datetime = "2023-06-15T10:30:00Z",
    add_raster_bands = FALSE
  )
  fields <- item$assets$data$extra_fields
  expect_length(intersect(names(fields), c("nodata", "raster:bands")), 0L)
})
