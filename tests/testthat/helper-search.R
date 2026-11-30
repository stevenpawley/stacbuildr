# Shared fixtures for search tests: a root catalog with two collections;
# col-a has a point item with an instant datetime and a ranged item with the
# EO extension declared, col-b has one high-cloud-cover item far away.

search_test_item <- function(
  id,
  coords,
  bbox,
  datetime,
  cloud,
  start = NULL,
  end = NULL
) {
  stac_item(
    id = id,
    geometry = list(type = "Point", coordinates = coords),
    bbox = bbox,
    datetime = datetime,
    start_datetime = start,
    end_datetime = end,
    properties = list(`eo:cloud_cover` = cloud, platform = "landsat-8")
  )
}

search_test_catalog <- function() {
  a1 <- search_test_item(
    "a1",
    c(0, 0),
    c(0, 0, 0, 0),
    "2020-06-01T00:00:00Z",
    10
  )
  a2 <- search_test_item(
    "a2",
    c(10.5, 10.5),
    c(10, 10, 11, 11),
    NULL,
    30,
    start = "2021-01-01T00:00:00Z",
    end = "2021-12-31T00:00:00Z"
  )
  a2$stac_extensions <- "https://stac-extensions.github.io/eo/v2.0.0/schema.json"
  b1 <- search_test_item(
    "b1",
    c(50, 50),
    c(50, 50, 50, 50),
    "2022-03-01T00:00:00Z",
    80
  )

  col_a <- stac_collection(
    id = "col-a",
    description = "A",
    license = "MIT",
    extent = stac_extent(
      spatial_bbox = list(c(-1, -1, 12, 12)),
      temporal_interval = list(list("2020-01-01T00:00:00Z", "2022-01-01T00:00:00Z"))
    )
  ) |>
    add_item(a1) |>
    add_item(a2)

  col_b <- stac_collection(
    id = "col-b",
    description = "B",
    license = "MIT",
    extent = stac_extent(
      spatial_bbox = list(c(49, 49, 51, 51)),
      temporal_interval = list(list("2022-01-01T00:00:00Z", NULL))
    )
  ) |>
    add_item(b1)

  stac_catalog(id = "root", description = "root") |>
    add_child(col_a) |>
    add_child(col_b)
}

result_ids <- function(res) {
  unname(vapply(res, function(i) i$id, character(1)))
}
