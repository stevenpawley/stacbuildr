# --- raster_band() ---

test_that("raster_band creates a plain list in the band's JSON form", {
  band <- raster_band(data_type = "uint16")

  expect_type(band, "list")
  expect_false(inherits(band, "stac_object"))
  expect_equal(band$data_type, "uint16")
})

test_that("raster_band stores all optional fields", {
  band <- raster_band(
    nodata = 0,
    data_type = "float32",
    spatial_resolution = 10,
    scale = 2.75e-5,
    offset = -0.2,
    unit = "reflectance",
    bits_per_sample = 16
  )

  expect_equal(band$nodata, 0)
  expect_equal(band$data_type, "float32")
  expect_equal(band$spatial_resolution, 10)
  expect_equal(band$scale, 2.75e-5)
  expect_equal(band$offset, -0.2)
  expect_equal(band$unit, "reflectance")
  expect_equal(band$bits_per_sample, 16L)
})

test_that("raster_band normalizes scalar nodata values for Raster 1.1", {
  expect_identical(raster_band(nodata = -9999L)[["nodata"]], -9999L)
  expect_null(raster_band(nodata = NULL)[["nodata"]])
  expect_identical(raster_band(nodata = NaN)$nodata, "nan")
  expect_identical(raster_band(nodata = Inf)$nodata, "inf")
  expect_identical(raster_band(nodata = -Inf)$nodata, "-inf")
  for (sentinel in c("nan", "inf", "-inf")) {
    expect_identical(raster_band(nodata = sentinel)$nodata, sentinel)
  }
})

test_that("raster_band rejects invalid nodata and data_type values", {
  for (value in list(
    NA,
    NA_real_,
    NA_character_,
    TRUE,
    1i,
    numeric(),
    c(1, 2),
    list(0),
    matrix(0),
    "NaN",
    "-9999"
  )) {
    expect_condition(
      raster_band(nodata = value),
      "nodata",
      class = "rlang_error"
    )
  }
  for (value in c("", "not_a_type")) {
    expect_condition(
      raster_band(data_type = value),
      "data_type",
      class = "rlang_error"
    )
  }
  expect_identical(raster_band(data_type = "other")$data_type, "other")
})

test_that("raster constructors reject nonfinite numbers outside nodata", {
  expect_condition(raster_band(scale = Inf), "scale", class = "rlang_error")
  expect_condition(raster_band(offset = -Inf), "offset", class = "rlang_error")
  expect_condition(
    raster_band(spatial_resolution = Inf),
    "spatial_resolution",
    class = "rlang_error"
  )
  expect_condition(
    raster_band(scale = matrix(1)),
    "scale",
    class = "rlang_error"
  )
  expect_condition(
    raster_statistics(minimum = -Inf),
    "minimum",
    class = "rlang_error"
  )
  expect_condition(
    raster_histogram(3, 0, Inf, 1:3),
    "max",
    class = "rlang_error"
  )
  expect_condition(
    raster_histogram(3, 0, 1, c(1, 2, Inf)),
    "buckets",
    class = "rlang_error"
  )
})

test_that("raster statistics are nonempty and histograms have at least three buckets", {
  expect_condition(
    raster_statistics(),
    "at least one statistic",
    class = "rlang_error"
  )
  expect_condition(
    raster_band(statistics = list()),
    "at least one statistic",
    class = "rlang_error"
  )
  for (count in 0:2) {
    expect_condition(
      raster_histogram(count, 0, 1, seq_len(count)),
      "at least three buckets",
      class = "rlang_error"
    )
  }
  expect_identical(
    raster_histogram(3, 0, 1, c(1, 2, 2^31))$buckets,
    c(1, 2, 2^31)
  )
})


# --- add_raster_extension() ---
make_item <- function() {
  stac_item(
    id = "raster-test",
    geometry = list(type = "Point", coordinates = c(-105, 40)),
    bbox = c(-105, 40, -105, 40),
    datetime = "2023-06-15T00:00:00Z"
  ) |>
    add_asset(
      key = "B4",
      href = "https://example.com/B4.tif",
      type = "image/tiff; application=geotiff; profile=cloud-optimized",
      roles = c("data")
    )
}

test_that("add_raster_extension adds schema URI to stac_extensions", {
  item <- make_item() |>
    add_raster_extension(
      bands = list(raster_band(data_type = "uint16")),
      asset_key = "B4"
    )

  expect_true(
    "https://stac-extensions.github.io/raster/v1.1.0/schema.json" %in%
      item$stac_extensions
  )
})

test_that("add_raster_extension requires an asset_key", {
  bands <- list(raster_band(data_type = "uint16"))

  expect_error(
    make_item() |> add_raster_extension(bands = bands),
    "asset_key"
  )
})

test_that("add_raster_extension writes bands to a named asset", {
  bands <- list(raster_band(data_type = "uint16"))
  item <- make_item() |>
    add_raster_extension(bands = bands, asset_key = "B4")

  expect_length(item$assets$B4$extra_fields$`raster:bands`, 1L)
  expect_null(item$properties$`raster:bands`)
})

test_that("plain raster bands are normalized without introducing defaults", {
  item <- make_item() |>
    add_raster_extension(
      bands = list(
        first = list(
          nodata = NaN,
          offset = NULL,
          histogram = list(
            count = 3,
            min = 0,
            max = 1,
            buckets = list(1, 2, 3)
          ),
          data_typ = "extension field"
        ),
        second = list(scale = NULL, offset = NULL, custom = "extra")
      ),
      asset_key = "B4"
    )

  parsed <- jsonlite::fromJSON(
    jsonlite::toJSON(as.list(item), auto_unbox = TRUE),
    simplifyVector = FALSE
  )
  bands <- parsed$assets$B4$`raster:bands`
  expect_null(names(bands))
  expect_named(bands[[1]], c("nodata", "histogram", "data_typ"))
  expect_identical(bands[[1]]$nodata, "nan")
  expect_identical(bands[[1]]$histogram$buckets, as.list(1:3))
  expect_identical(bands[[1]]$data_typ, "extension field")
  expect_identical(bands[[2]], list(custom = "extra"))
})

test_that("add_raster_extension rejects empty raster arrays and bands", {
  expect_condition(
    add_raster_extension(make_item(), bands = list(), asset_key = "B4"),
    "at least one raster band",
    class = "rlang_error"
  )
  for (band in list(list(), list(scale = NULL))) {
    expect_condition(
      add_raster_extension(make_item(), bands = list(band), asset_key = "B4"),
      "at least one field",
      class = "rlang_error"
    )
  }
  expect_condition(
    add_raster_extension(
      make_item(),
      bands = list(list(nodata = list(0))),
      asset_key = "B4"
    ),
    "nodata",
    class = "rlang_error"
  )
})

test_that("add_raster_extension errors on unknown asset_key", {
  bands <- list(raster_band(data_type = "uint16"))

  expect_error(
    make_item() |>
      add_raster_extension(bands = bands, asset_key = "nonexistent"),
    "does not exist"
  )
})


# --- scale precision regression ---
#
# scale values like 2.75e-5 were previously rounded to 0 in JSON output
# because jsonlite::toJSON() defaults to digits = 4.  The fix adds digits = 15
# to all write_item() / write_catalog() calls.  These tests guard that
# small-magnitude numeric fields survive the write -> read round-trip exactly.

test_that("scale survives write/read round-trip precision", {
  item <- make_item() |>
    add_raster_extension(
      bands = list(
        raster_band(
          nodata = 0,
          data_type = "uint16",
          spatial_resolution = 30,
          scale = 2.75e-5,
          offset = -0.2
        )
      ),
      asset_key = "B4"
    )

  path <- tempfile(fileext = ".json")
  on.exit(unlink(path))
  write_item(item, path)

  restored <- read_stac(path)

  band <- restored$assets$B4$extra_fields$`raster:bands`[[1]]
  expect_false(inherits(band, "raster_band"))
  expect_equal(band[["scale"]], 2.75e-5)
  expect_equal(band[["offset"]], -0.2)
})

test_that("scale is not rounded to zero in raw JSON output", {
  item <- make_item() |>
    add_raster_extension(
      bands = list(raster_band(data_type = "uint16", scale = 2.75e-5)),
      asset_key = "B4"
    )

  path <- tempfile(fileext = ".json")
  on.exit(unlink(path))
  write_item(item, path)

  raw_json <- paste(readLines(path, warn = FALSE), collapse = "\n")

  # Must not appear as 0 or 0.0
  expect_no_match(raw_json, '"scale":\\s*0[,\\s]', perl = TRUE)
  # Must contain the actual value
  expect_match(raw_json, '"scale"', fixed = TRUE)

  parsed <- jsonlite::fromJSON(raw_json, simplifyVector = FALSE)
  scale_val <- parsed$assets$B4$`raster:bands`[[1]]$scale
  expect_gt(scale_val, 0)
  expect_equal(scale_val, 2.75e-5)
})

test_that("very small offset survives write/read with full precision", {
  item <- make_item() |>
    add_raster_extension(
      bands = list(raster_band(
        data_type = "float32",
        scale = 1e-8,
        offset = -1e-6
      )),
      asset_key = "B4"
    )

  path <- tempfile(fileext = ".json")
  on.exit(unlink(path))
  write_item(item, path)

  restored <- read_stac(path)
  band <- restored$assets$B4$extra_fields$`raster:bands`[[1]]
  expect_equal(band[["scale"]], 1e-8)
  expect_equal(band[["offset"]], -1e-6)
})
