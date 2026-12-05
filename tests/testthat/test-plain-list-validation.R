plain_validation_item <- function() {
  stac_item(id = "plain", geometry = NULL, datetime = "2024-01-01T00:00:00Z")
}

plain_validation_json <- function(x) {
  jsonlite::fromJSON(
    jsonlite::toJSON(as.list(x), auto_unbox = TRUE, null = "null", digits = 15),
    simplifyVector = FALSE
  )
}

test_that("plain extension arrays are normalized before serialization", {
  item <- plain_validation_item() |>
    add_datacube_extension(
      dimensions = list(b = list(type = "bands", values = "B1")),
      variables = list(v = list(type = "data", dimensions = "b"))
    ) |>
    add_classification_extension(
      bitfields = list(list(
        offset = 0,
        length = 1,
        roles = "data",
        classes = list(list(value = 1, name = "cloud"))
      ))
    )

  props <- plain_validation_json(item)$properties
  expect_equal(props$`cube:dimensions`$b$values, list("B1"))
  expect_equal(props$`cube:variables`$v$dimensions, list("b"))
  expect_equal(props$`classification:bitfields`[[1]]$roles, list("data"))
  expect_equal(props$`classification:bitfields`[[1]]$classes[[1]]$name, "cloud")
})

test_that("parsed empty arrays and nested raster arrays can be reattached", {
  item <- add_datacube_extension(
    plain_validation_item(),
    variables = list(v = list(type = "data", dimensions = list()))
  )
  expect_equal(
    plain_validation_json(item)$properties$`cube:variables`$v$dimensions,
    list()
  )

  item <- add_datacube_extension(
    plain_validation_item(),
    variables = list(v = list(type = "data", values = list(1, "unknown", NULL)))
  )
  variable <- plain_validation_json(item)$properties$`cube:variables`$v
  expect_equal(variable$dimensions, list())
  expect_equal(variable$values, list(1, "unknown", NULL))

  for (buckets in list(list(3, 4, 5), list(3, 4, 5, 6))) {
    item <- plain_validation_item() |>
      add_asset("data", href = "data.tif") |>
      add_raster_extension(
        asset_key = "data",
        bands = list(list(
          histogram = list(
            count = length(buckets),
            min = 0,
            max = 1,
            buckets = buckets
          )
        ))
      )
    band <- plain_validation_json(item)$assets$data$`raster:bands`[[1]]
    expect_equal(band$histogram$buckets, buckets)
    expect_null(band$scale)
    expect_null(band$offset)
  }
  expect_equal(
    jsonlite::fromJSON(
      jsonlite::toJSON(
        raster_histogram(3, 0, 1, c(3, 4, 5)),
        auto_unbox = TRUE
      ),
      simplifyVector = FALSE
    )$buckets,
    list(3, 4, 5)
  )
})

test_that("incorrect names and array shapes cannot bypass validation", {
  expect_snapshot(error = TRUE, {
    add_table_extension(
      plain_validation_item(),
      columns = list(list(nam = "id"))
    )
  })
  expect_error(
    add_raster_extension(
      add_asset(plain_validation_item(), "data", href = "data.tif"),
      asset_key = "data",
      bands = list(list(
        histogram = list(
          coun = 3,
          min = 0,
          max = 1,
          buckets = list(1, 2, 3)
        )
      ))
    ),
    'Unknown raster_histogram field: "coun"',
    fixed = TRUE
  )
})

test_that("array entries remain arrays when supplied with R names", {
  item <- plain_validation_item() |>
    add_table_extension(columns = list(first = list(name = "id"))) |>
    add_asset("data", href = "data.tif") |>
    add_eo_extension(bands = list(list(name = "B1")), asset_key = "data") |>
    add_eo_extension(bands = list(first = list(name = "B1")))
  props <- plain_validation_json(item)$properties
  expect_null(names(props$`table:columns`))
  expect_null(names(props$`eo:bands`))
})
