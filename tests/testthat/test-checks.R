
test_that("character-vector checks handle NULL, empty vectors, and missingness", {
  expect_invisible(check_character_vector(c("a", "b"), "x"))
  expect_invisible(check_character_vector(character(), "x"))
  expect_invisible(check_character_vector(NULL, "x", allow_null = TRUE))

  expect_error(check_character_vector(1:2, "x"), "character vector")
  expect_error(check_character_vector(c("a", NA_character_), "x"), "missing")
  expect_error(
    check_character_vector(character(), "x", allow_empty = FALSE),
    "at least one value"
  )
})


# Scalar checks are delegated to rlang::check_bool(), check_number_decimal(),
# and check_number_whole(), so they are exercised through the constructors
# below rather than retested here.



test_that("named-list checks require complete and unique names", {
  expect_invisible(check_named_list(list(data = 1), "x"))
  expect_invisible(check_named_list(list(), "x"))
  expect_invisible(check_named_list(NULL, "x", allow_null = TRUE))

  expect_error(check_named_list(list(1), "x"), "non-empty name")
  expect_error(
    check_named_list(list(data = 1, 2), "x"),
    "non-empty name"
  )
  expect_error(
    check_named_list(setNames(list(1, 2), c("data", "data")), "x"),
    "unique names"
  )
  expect_error(
    check_named_list(list(), "x", allow_empty = FALSE),
    "at least one named element"
  )
})


test_that("core constructors use the common checks", {
  # Message wording is owned by rlang::check_*(), so only assert that the
  # constructors reject invalid input.
  expect_error(stac_catalog(c("a", "b"), "description"))
  expect_error(
    stac_item(
      id = c("a", "b"),
      geometry = NULL,
      datetime = "2024-01-01T00:00:00Z"
    )
  )
  expect_error(stac_asset("asset.tif", title = c("a", "b")))
  expect_error(
    stac_validation(valid = c(TRUE, FALSE)),
    class = "rlang_error"
  )
})
