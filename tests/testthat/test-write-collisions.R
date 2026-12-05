collision_test_item <- function(id) {
  stac_item(
    id = id,
    geometry = NULL,
    bbox = NULL,
    datetime = "2020-01-01T00:00:00Z"
  )
}


test_that("write_stac rejects nested Catalog and Item file collisions before writing", {
  branch <- stac_catalog("branch", "Branch") |>
    add_child(stac_catalog("catalog", "Colliding child")) |>
    add_item(collision_test_item("catalog"))
  root <- stac_catalog("root", "Root") |>
    add_child(stac_catalog("first", "Earlier child")) |>
    add_child(branch)
  path <- file.path(withr::local_tempdir(), "output")

  for (overwrite in c(FALSE, TRUE)) {
    err <- tryCatch(
      write_stac(root, path, overwrite = overwrite),
      error = identity
    )
    expect_s3_class(err, "stac_write_path_collision")
    expect_match(
      conditionMessage(err),
      "branch/catalog/catalog.json",
      fixed = TRUE
    )
    expect_identical(dir.exists(path), FALSE)
  }
})


test_that("write_stac rejects paths that the tree needs as both file and directory", {
  branch <- stac_catalog("shared", "Branch") |>
    add_child(stac_catalog("shared.json", "Nested child"))
  root <- stac_catalog("root", "Root") |>
    add_child(branch) |>
    add_item(collision_test_item("shared"))
  path <- withr::local_tempdir()

  err <- tryCatch(write_stac(root, path, overwrite = TRUE), error = identity)
  expect_s3_class(err, "stac_write_path_collision")
  expect_match(conditionMessage(err), "shared/shared.json", fixed = TRUE)
  expect_length(list.files(path, all.files = TRUE, no.. = TRUE), 0L)
})


test_that("write_stac checks existing file and directory blockers before writing", {
  root <- stac_catalog("root", "Root") |>
    add_child(stac_catalog("first", "Earlier child")) |>
    add_child(stac_catalog("blocked", "Blocked child"))
  path <- withr::local_tempdir()
  blocked <- file.path(path, "blocked")

  writeLines("existing file", blocked)
  err <- tryCatch(write_stac(root, path, overwrite = TRUE), error = identity)
  expect_s3_class(err, "stac_write_path_collision")
  expect_match(conditionMessage(err), "blocks a required directory")
  expect_identical(list.files(path, all.files = TRUE, no.. = TRUE), "blocked")
  expect_identical(readLines(blocked), "existing file")

  dir.create(file.path(path, "first"))
  first_file <- file.path(path, "first", "catalog.json")
  writeLines("original child", first_file)
  unlink(blocked)
  dir.create(file.path(blocked, "catalog.json"), recursive = TRUE)
  err <- tryCatch(write_stac(root, path, overwrite = TRUE), error = identity)
  expect_s3_class(err, "stac_write_path_collision")
  expect_match(conditionMessage(err), "blocks a required JSON file")
  expect_identical(readLines(first_file), "original child")
  expect_identical(file.exists(file.path(path, "catalog.json")), FALSE)
})


test_that("write_stac checks overwrite without rejecting a valid shared directory", {
  root <- stac_catalog("root", "Root") |>
    add_child(stac_catalog("shared", "Child")) |>
    add_item(collision_test_item("shared"))
  path <- withr::local_tempdir()
  dir.create(file.path(path, "shared"))
  item_file <- file.path(path, "shared", "shared.json")
  child_file <- file.path(path, "shared", "catalog.json")
  writeLines("existing file", item_file)

  err <- tryCatch(write_stac(root, path), error = identity)
  expect_match(conditionMessage(err), "already exists. Use overwrite = TRUE")
  expect_identical(list.files(path, recursive = TRUE), "shared/shared.json")
  expect_identical(readLines(item_file), "existing file")

  write_stac(root, path, overwrite = TRUE)
  expect_identical(jsonlite::fromJSON(item_file)$type, "Feature")
  expect_identical(jsonlite::fromJSON(child_file)$type, "Catalog")
})


test_that("write_stac detects output aliases through existing symlinks", {
  root <- stac_catalog("root", "Root") |>
    add_child(stac_catalog("original", "First child")) |>
    add_child(stac_catalog("alias", "Second child"))
  path <- withr::local_tempdir()
  original <- file.path(path, "original")
  dir.create(original)
  skip_if_not(suppressWarnings(file.symlink(
    original,
    file.path(path, "alias")
  )))

  err <- tryCatch(write_stac(root, path, overwrite = TRUE), error = identity)
  expect_s3_class(err, "stac_write_path_collision")
  expect_match(conditionMessage(err), "original/catalog.json", fixed = TRUE)
  expect_identical(
    list.files(path, all.files = TRUE, no.. = TRUE),
    c("alias", "original")
  )
  expect_length(list.files(original, all.files = TRUE, no.. = TRUE), 0L)
})
