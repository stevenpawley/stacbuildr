# Integration test against a deployed live static STAC catalog: OpenLandMap,
# served from Wasabi S3 (https://s3.eu-central-1.wasabisys.com/stac/openlandmap/).
# The catalog is STAC 1.0.0 and its coordinates are stored transposed
# (lat, lon) — invalid per RFC 7946 — which makes it a good real-world check
# that read_stac() stays tolerant while validate_stac() reports the problems.
# These tests need network access, so they skip offline and on CRAN.

skip_if_remote_unavailable <- function() {
  skip_on_cran()
  skip_if_not_installed("curl")
  skip_if_offline()
}

olm_base <- "https://s3.eu-central-1.wasabisys.com/stac/openlandmap/"
olm_root <- paste0(olm_base, "catalog.json")
olm_collection <- paste0(olm_base, "dtm.bareearth_ensemble/collection.json")
olm_item <- paste0(
  olm_base,
  "dtm.bareearth_ensemble/dtm.bareearth_ensemble_20180101_20181231/dtm.bareearth_ensemble_20180101_20181231.json"
)

test_that("read_stac reads the deployed root catalog over HTTPS", {
  skip_if_remote_unavailable()
  root <- suppressWarnings(read_stac(olm_root))
  expect_s3_class(root, "stac_catalog")
  expect_equal(root$id, "openlandmap")
  # the root itself has no extent, so it validates (1.0.0 only warns)
  expect_true(validate_stac(root)$valid)
})

test_that("a non-conformant collection still reads (with a warning) and validates as invalid", {
  skip_if_remote_unavailable()
  expect_warning(
    col <- read_stac(olm_collection),
    "failed strict validation"
  )
  expect_s3_class(col, "stac_collection")
  expect_equal(col$id, "dtm.bareearth_ensemble")

  # validate_stac() flags the transposed extent bbox (latitudes out of range)
  result <- validate_stac(col)
  expect_false(result$valid)
  expect_true(any(grepl("latitudes must be in \\[-90, 90\\]", result$errors)))
})

test_that("search_items searches the deployed catalog over HTTPS", {
  skip_if_remote_unavailable()
  col <- suppressWarnings(read_stac(olm_collection))

  all <- suppressWarnings(search_items(col))
  expect_s3_class(all, "stac_items")
  expect_setequal(names(all), "dtm.bareearth_ensemble_20180101_20181231")
  expect_true(inherits(all[[1]], "stac_item"))

  # temporal filter: the item covers 2018 (start/end range), not 2020
  expect_length(search_items(col, datetime = "2018-06-01T00:00:00Z"), 1L)
  expect_length(search_items(col, datetime = "2020-06-01T00:00:00Z"), 0L)
  expect_length(
    search_items(col, datetime = c(as.Date("2018-01-01"), as.Date("2018-12-31"))),
    1L
  )

  # ids and collections filters
  expect_length(search_items(col, ids = "dtm.bareearth_ensemble_20180101_20181231"), 1L)
  expect_length(search_items(col, collections = "dtm.bareearth_ensemble"), 1L)
  expect_length(search_items(col, collections = "some-other-collection"), 0L)

  # the sf variant works over HTTPS too
  sf_res <- suppressWarnings(search_items_sf(col))
  expect_s3_class(sf_res, "sf")
  expect_equal(nrow(sf_res), 1L)
})

test_that("searching from the deployed root catalog prunes by collection", {
  skip_if_remote_unavailable()
  root <- suppressWarnings(read_stac(olm_root))
  # the root links 104 child collections; the collections filter prunes them
  # by id and parallel fetching reads them concurrently, so this stays fast
  result <- suppressWarnings(search_items(
    root,
    collections = "dtm.bareearth_ensemble"
  ))
  expect_setequal(names(result), "dtm.bareearth_ensemble_20180101_20181231")
})

test_that("items of the deployed catalog read over HTTPS and fail validation as expected", {
  skip_if_remote_unavailable()
  item <- suppressWarnings(read_stac(olm_item))
  expect_s3_class(item, "stac_item")
  # transposed (lat, lon) geometry: latitudes out of range per RFC 7946
  result <- validate_stac(item)
  expect_false(result$valid)
  expect_true(any(grepl("latitude", result$errors)))
})
