#' Write a STAC Catalog Structure to Disk
#'
#' @description
#' Writes a Catalog and its attached child Catalogs, Collections, and Items as a
#' directory tree of STAC JSON files.
#'
#' @param catalog A STAC Catalog or Collection object created with `stac_catalog()`
#'   or `stac_collection()`.
#' @param path (character, required) Root directory path where the catalog should
#'   be written. Will be created if it doesn't exist.
#' @param catalog_type (character, optional) Link layout: 
#'   - `"self-contained"` uses relative links without `self` links. This makes the
#'     catalog portable because `self` has to refer to an absolute file path;
#'   - `"relative"`  adds an absolute `self` link to the root. Identical to 
#'     `"self-contained"` except the root catalog gets one absolute `self` link
#'     built from the `base_url`; 
#'   - `"absolute"` uses absolute URLs throughout. This is where every link is a
#'     full URL starting at `base_url`. Remote clients need absolute.
#'   The latter two require `base_url`. Default is `"self-contained"`.
#' @param overwrite (logical, optional) If `TRUE`, overwrites existing files. If
#'   `FALSE`, throws an error if files already exist. Default is `FALSE`.
#' @param pretty (logical, optional) If `TRUE`, writes formatted JSON with
#'   indentation. If `FALSE`, writes compact JSON. Default is `TRUE`.
#' @param base_url (character, optional) Base URL identifying where the catalog
#'   is published, for example `"https://example.com/stac"`. Required when
#'   `catalog_type` is `"relative"` or `"absolute"`; ignored otherwise.
#'
#' @details
#' ## Attached objects and links
#' A Catalog's `links` property contains links to child catalogs and Items, not
#' the objects themselves. Complete objects attached by [add_child()] and
#' [add_item()] are retained internally and written recursively. Structural
#' links are regenerated for `catalog_type` and the output layout, so custom
#' child or Item hrefs already in the catalog are not preserved.
#'
#' `write_stac()` writes JSON only; it does not copy or move asset files. See
#' `vignette("stac-catalog")` for the complete writing model, directory layout,
#' asset handling, and catalog-type comparison.
#'
#' @return Invisibly returns the path where the catalog was written.
#'
#' @references
#' STAC best practices, [Use of links](https://github.com/radiantearth/stac-spec/blob/v1.1.0/best-practices.md#use-of-links),
#' which defines the self-contained, relative published and absolute published
#' layouts. See <https://stacspec.org/> for the specification as a whole.
#'
#' @seealso
#' * [write_catalog()] for writing a single catalog/collection file
#' * [write_item()] for writing a single item file
#' * [read_stac()] for reading STAC catalogs from disk
#' * [add_child()] for adding child catalogs with automatic storage
#' * [add_item()] for adding items with automatic storage
#'
#' @examples
#' \dontrun{
#' catalog <- stac_catalog(
#'   id = "my-catalog",
#'   description = "Example STAC catalog"
#' )
#'
#' write_stac(catalog, "output/stac")
#'
#' write_stac(
#'   catalog,
#'   "output/absolute-stac",
#'   catalog_type = "absolute",
#'   base_url = "https://example.com/stac"
#' )
#' }
#'
#' @export
write_stac <- function(
  catalog,
  path,
  catalog_type = c("self-contained", "relative", "absolute"),
  overwrite = FALSE,
  pretty = TRUE,
  base_url = NULL
) {
  # Basic checks
  if (!inherits(catalog, "stac_catalog")) {
    cli::cli_abort("'catalog' must be a stac_catalog or stac_collection object")
  }

  catalog_type <- match.arg(catalog_type)

  if (catalog_type %in% c("absolute", "relative") && is.null(base_url)) {
    detail <- if (catalog_type == "relative") {
      "A relative catalog carries an absolute self link on its root, which needs the published location."
    } else {
      "An absolute catalog builds every link from the published location."
    }
    cli::cli_abort(c(
      "{.arg base_url} is required when {.arg catalog_type} is {.val {catalog_type}}.",
      i = detail,
      `>` = "Use {.code catalog_type = \"self-contained\"} for a portable catalog with no published location."
    ))
  }

  if (!dir.exists(path)) {
    dir.create(path, recursive = TRUE)
  }

  # Recursively write the catalog
  write_catalog_recursive(
    catalog,
    path,
    catalog_type,
    base_url,
    overwrite,
    pretty,
    is_root = TRUE,
    parent_href = NULL
  )
  
  cli::cli_alert_success("STAC catalog written to {.file {path}}")
  return(invisible(path))
}


# Convert a STAC object to JSON using the package's single serialization
# policy. Keeping these options in one place ensures standalone writers,
# recursive writes, and schema validation all inspect the same representation.
stac_to_json <- function(x, pretty = FALSE) {
  x <- strip_stored_objects(x)

  if (inherits(x, "stac_object")) {
    x <- as.list(x)
  }

  return(jsonlite::toJSON(
    x,
    auto_unbox = TRUE,
    pretty = pretty,
    null = "null",
    # I() makes this 15 significant digits, so doubles serialise at their
    # shortest round-trip form (54.34, not 54.340000000000003) while small
    # values like 2.75e-5 keep full precision
    digits = I(15)
  ))
}


# Write one STAC object after applying the common overwrite, directory, and
# serialization behavior. Type-specific preparation belongs in the public
# writer before it reaches this helper.
write_stac_file <- function(x, file, overwrite = FALSE, pretty = TRUE) {
  if (file.exists(file) && !overwrite) {
    cli::cli_abort(
      "File '{file}' already exists. Use overwrite = TRUE to replace."
    )
  }

  dir_path <- dirname(file)
  if (!dir.exists(dir_path)) {
    dir.create(dir_path, recursive = TRUE)
  }

  writeLines(stac_to_json(x, pretty = pretty), file)
  return(invisible(file))
}


#' Write a Single STAC Catalog or Collection File
#'
#' @description
#' Writes a single STAC Catalog or Collection to a JSON file. Unlike `write_stac()`,
#' this does not recursively write children or items, and does not include the
#' stored child/item objects in the output (only the links).
#'
#' @param catalog A STAC Catalog or Collection object.
#' @param file (character, required) Path to the output JSON file.
#' @param overwrite (logical, optional) If `TRUE`, overwrites existing file.
#'   Default is `FALSE`.
#' @param pretty (logical, optional) If `TRUE`, writes formatted JSON. Default
#'   is `TRUE`.
#'
#' @return Invisibly returns the file path.
#'
#' @examples
#' \dontrun{
#' catalog <- stac_catalog(
#'   id = "my-catalog",
#'   description = "Example catalog"
#' )
#'
#' write_catalog(catalog, "catalog.json")
#' }
#'
#' @export
write_catalog <- function(catalog, file, overwrite = FALSE, pretty = TRUE) {
  if (!inherits(catalog, "stac_catalog")) {
    cli::cli_abort("'catalog' must be a stac_catalog or stac_collection object")
  }
  return(write_stac_file(catalog, file, overwrite, pretty))
}


#' Write a Single STAC Item File
#'
#' @description
#' Writes a single STAC Item to a JSON file.
#'
#' @param item A STAC Item object created with `stac_item()`.
#' @param file (character, required) Path to the output JSON file.
#' @param overwrite (logical, optional) If `TRUE`, overwrites existing file.
#'   Default is `FALSE`.
#' @param pretty (logical, optional) If `TRUE`, writes formatted JSON. Default
#'   is `TRUE`.
#'
#' @return Invisibly returns the file path.
#'
#' @examples
#' \dontrun{
#' item <- stac_item(
#'   id = "my-item",
#'   geometry = list(type = "Point", coordinates = c(-105, 40)),
#'   bbox = c(-105, 40, -105, 40),
#'   datetime = "2023-01-01T00:00:00Z"
#' )
#'
#' write_item(item, "items/my-item.json")
#' }
#'
#' @export
write_item <- function(item, file, overwrite = FALSE, pretty = TRUE) {
  if (!inherits(item, "stac_item")) {
    cli::cli_abort("'item' must be a stac_item object")
  }
  item <- reconcile_item_collection(item)
  return(write_stac_file(item, file, overwrite, pretty))
}


# Check that an id can serve as a single directory name.
#
# write_stac() lays a catalog out by id, giving each child and item its own
# directory. An id holding a path separator would silently nest extra
# directories, and one containing ".." would climb out of the catalog root
# altogether and write over unrelated files. STAC itself puts almost no
# constraint on ids (the schema asks only for a non-empty string), so this is
# a filesystem constraint and is enforced here, where an id becomes a path,
# rather than in the constructors.
#
# @keywords internal
check_path_segment <- function(id, what) {
  offending <- grepl("[/\\\\]", id) | id %in% c(".", "..")

  if (any(offending)) {
    cli::cli_abort(c(
      "Cannot write {what} with the id {.val {id[offending]}}.",
      "i" = "write_stac() uses the id as a directory name, so it cannot
             contain a path separator or be {.val .} or {.val ..}.",
      ">" = "Rename it before writing."
    ))
  }

  return(invisible(id))
}


#' Recursively Write Catalog Structure
#'
#' @description
#' Internal function to recursively write a catalog and all its children and items.
#' Retrieves stored child and item objects and writes them to the appropriate locations.
#'
#' @noRd
write_catalog_recursive <- function(
  catalog,
  path,
  catalog_type,
  base_url,
  overwrite,
  pretty,
  is_root = FALSE,
  parent_href = NULL,
  root_href = NULL,
  depth = 0L,
  root_file = NULL,
  parent_title = NULL,
  root_title = NULL
) {
  # Get filename based on class of the object (catalog or collection)
  catalog_file <- if (inherits(catalog, "stac_collection")) {
    "collection.json"
  } else {
    "catalog.json"
  }
  
  # The root_href is:
  # - base_url/catalog.json for absolute
  # - ./catalog.json for relative and self-contained
  if (is_root) {
    root_file <- catalog_file
    root_title <- catalog$title
    root_href <- if (catalog_type == "absolute") {
      paste0(base_url, "/", catalog_file)
    } else {
      paste0("./", catalog_file)
    }
  } else if (catalog_type != "absolute") {
    # for non-absolute catalog type, the children's href is ../ (repeated by depth) 
    root_href <- paste0(strrep("../", depth), root_file)
  }

  # Regenerates structure links
  # For each rel of type self, root, parent, it filters out those rel types and
  # re-adds them with the actual file path links
  catalog <- update_catalog_links(
    catalog,
    catalog_type,
    base_url,
    is_root,
    parent_href,
    root_href,
    parent_title = parent_title,
    root_title = root_title
  )

  # Recursion over children. For each attr(catalo, "stac_children") it creates
  # path/child_id, derives a base_url, sets parent_href to the ../catalog.json (or absolute)
  stored_children <- attr(catalog, "stac_children")
  stored_items <- attr(catalog, "stac_items")

  if (!is.null(stored_children) && length(stored_children) > 0) {
    for (child_id in names(stored_children)) {
      child <- stored_children[[child_id]]
      check_path_segment(child_id, "a child")
      child_path <- file.path(path, child_id)
      if (!dir.exists(child_path)) {
        dir.create(child_path, recursive = TRUE)
      }

      child_base_url <- NULL
      if (catalog_type == "absolute" && !is.null(base_url)) {
        child_base_url <- paste0(base_url, "/", child_id)
      }

      if (catalog_type == "absolute") {
        child_parent_href <- paste0(base_url, "/", catalog_file)
      } else {
        child_parent_href <- paste0("../", catalog_file)
      }

      write_catalog_recursive(
        child,
        child_path,
        catalog_type,
        child_base_url,
        overwrite,
        pretty,
        is_root = FALSE,
        parent_href = child_parent_href,
        root_href = root_href,
        depth = depth +
          1L,
        root_file = root_file,
        parent_title = catalog$title,
        root_title = root_title
      )
    }
  }

  # Recursion over items
  # Each item gets its own directory at path/item_id/item_id.json
  # Links are rewritten
  if (!is.null(stored_items) && length(stored_items) > 0) {
    for (item in stored_items) {
      check_path_segment(item$id, "an item")
      item_dir <- file.path(path, item$id)

      if (!dir.exists(item_dir)) {
        dir.create(item_dir, recursive = TRUE)
      }

      item_file <- file.path(item_dir, paste0(item$id, ".json"))
      if (catalog_type == "absolute") {
        item_base_url <- paste0(base_url, "/", item$id)
        item <- update_item_links(
          item,
          paste0(item_base_url, "/", item$id, ".json"),
          paste0(
            base_url,
            "/",
            catalog_file
          ),
          root_href,
          parent_is_collection = inherits(catalog, "stac_collection"),
          parent_title = catalog$title,
          root_title = root_title
        )
      } else {
        item <- update_item_links(
          item,
          NULL,
          paste0("../", catalog_file),
          paste0(
            strrep(
              "../",
              depth + 1L
            ),
            root_file
          ),
          parent_is_collection = inherits(catalog, "stac_collection"),
          parent_title = catalog$title,
          root_title = root_title
        )
      }

      if (catalog_type == "absolute") {
        item <- absolutize_asset_hrefs(item, item_base_url)
      } else {
        item <- relativize_asset_hrefs(item, item_dir)
      }
      write_item(item, item_file, overwrite = overwrite, pretty = pretty)
    }
  }

  # Finally, the catalog.json (or collection.json if the object is a collection)
  # file is written last
  catalog_filepath <- file.path(path, catalog_file)

  write_catalog(
    catalog,
    catalog_filepath,
    overwrite = overwrite,
    pretty = pretty
  )
  return(invisible(path))
}


#' Update Catalog Links for Filesystem Structure
#'
#' @description
#' Internal function to update links in a catalog to match the filesystem structure.
#'
#' @noRd
update_catalog_links <- function(
  catalog,
  catalog_type,
  base_url = NULL,
  is_root = FALSE,
  parent_href = NULL,
  root_href = NULL,
  parent_title = NULL,
  root_title = NULL
) {
  # Choose filename based of object class
  if (inherits(catalog, "stac_collection")) {
    catalog_file <- "collection.json"
  } else {
    catalog_file <- "catalog.json"
  }

  self_href <- if (catalog_type == "absolute" || (catalog_type == "relative" && is_root)) {
    paste0(base_url, "/", catalog_file)
  } else {
    NULL
  }

  catalog$links <- Filter(
    function(x) {
      return(x$rel != "self")
    },
    catalog$links
  )
  
  if (!is.null(self_href)) {
    catalog <- add_self_link(catalog, self_href)
  }
  
  catalog$links <- Filter(
    function(x) {
      return(x$rel != "root")
    },
    catalog$links
  )
  
  catalog <- add_root_link(catalog, root_href, title = root_title)

  if (!is_root && !is.null(parent_href)) {
    catalog$links <- Filter(
      function(x) {
        return(x$rel != "parent")
      },
      catalog$links
    )
    catalog <- add_parent_link(catalog, parent_href, title = parent_title)
  }
  
  stored_children <- attr(catalog, "stac_children")
  if (!is.null(stored_children) && length(stored_children) > 0) {
    attached_ids <- names(stored_children)
    # Only remove child links for attached children; links to resources that
    # were never attached (e.g. read back from disk) are kept as-is.
    catalog$links <- Filter(
      function(x) {
        return(!(
          x$rel == "child" &&
            stac_child_id_from_link(x) %in% attached_ids
        ))
      },
      catalog$links
    )
    
    for (child_id in names(stored_children)) {
      child <- stored_children[[child_id]]
      if (inherits(child, "stac_collection")) {
        child_file <- "collection.json"
      } else {
        child_file <- "catalog.json"
      }
      
      if (catalog_type == "absolute") {
        child_href <- paste0(base_url, "/", child_id, "/", child_file)
      } else {
        child_href <- paste0("./", child_id, "/", child_file)
      }
      
      catalog <- add_link(
        catalog,
        rel = "child",
        href = child_href,
        type = "application/json",
        title = child$title
      )
    }
  }
  
  stored_items <- attr(catalog, "stac_items")
  
  if (!is.null(stored_items) && length(stored_items) > 0) {
    attached_ids <- vapply(
      stored_items,
      function(x) {
        return(x$id)
      },
      character(1)
    )
    
    # Only remove item links for attached items; links to resources that were
    # never attached (e.g. read back from disk) are kept as-is.
    catalog$links <- Filter(
      function(x) {
        return(!(
          x$rel == "item" &&
            stac_id_from_link(x) %in% attached_ids
        ))
      },
      catalog$links
    )
    
    for (item in stored_items) {
      if (catalog_type == "absolute") {
        item_href <- paste0(base_url, "/", item$id, "/", item$id, ".json")
      } else {
        item_href <- paste0("./", item$id, "/", item$id, ".json")
      }
      catalog <- add_link(
        catalog,
        rel = "item",
        href = item_href,
        type = "application/geo+json",
        title = item$properties[["title"]]
      )
    }
  }
  return(catalog)
}


#' Update Item Links
#'
#' @description
#' Internal function to update links in an item.
#'
#' @noRd
update_item_links <- function(
  item,
  self_href,
  parent_href,
  root_href,
  parent_is_collection = FALSE,
  parent_title = NULL,
  root_title = NULL
) {
  # Update self link. `self_href` is NULL for self-contained and relative
  # catalogs, where items carry no self link because it would have to be
  # absolute.
  item$links <- Filter(
    function(x) {
      return(x$rel != "self")
    },
    item$links
  )
  if (!is.null(self_href)) {
    item <- add_link(
      item,
      rel = "self",
      href = self_href,
      type = "application/geo+json"
    )
  }

  # Update parent link
  if (!is.null(parent_href)) {
    item$links <- Filter(
      function(x) {
        return(x$rel != "parent")
      },
      item$links
    )
    item <- add_link(
      item,
      rel = "parent",
      href = parent_href,
      type = "application/json",
      title = parent_title
    )

    # Only add collection link when parent is actually a collection
    item$links <- Filter(
      function(x) {
        return(x$rel != "collection")
      },
      item$links
    )
    if (parent_is_collection) {
      item <- add_link(
        item,
        rel = "collection",
        href = parent_href,
        type = "application/json",
        title = parent_title
      )
    }
  }

  # Update root link
  if (!is.null(root_href)) {
    item$links <- Filter(
      function(x) {
        return(x$rel != "root")
      },
      item$links
    )
    item <- add_link(
      item,
      rel = "root",
      href = root_href,
      type = "application/json",
      title = root_title
    )
  }

  return(item)
}


# Reconcile an Item's `collection` field with its `collection` link.
#
# The Item schema ties the two together: a link with rel = "collection"
# requires the `collection` field, and with no such link the field is not
# allowed at all. add_item() keeps the pair in step when the parent is a
# Collection, but an item built by hand, or one carrying a `collection` id
# that was added to a plain Catalog, can reach the writer with only one half
# present. Both halves are checked here because every item is written through
# write_item(), whether on its own or as part of a tree.
#
# @keywords internal
reconcile_item_collection <- function(item) {
  has_link <- any(vapply(
    item$links,
    function(link) {
      return(identical(link$rel, "collection"))
    },
    logical(1)
  ))
  has_field <- !is.null(item$collection)

  if (has_field && !has_link) {
    cli::cli_warn(c(
      "Item {.val {item$id}} sets {.field collection} to {.val {item$collection}} but has no {.val collection} link.",
      "i" = "The Item schema does not allow the field without the link, so it has been dropped from the output.",
      ">" = "Keep the reference by adding the link: {.code add_link(item, \"collection\", href)}."
    ))
    item$collection <- NULL
  } else if (has_link && !has_field) {
    cli::cli_warn(c(
      "Item {.val {item$id}} has a {.val collection} link but no {.field collection} field.",
      "i" = "The Item schema requires the field whenever the link is present, so the written item will not validate.",
      ">" = "Set it with {.code stac_item(..., collection = <id>)}."
    ))
  }

  return(item)
}


#' Compute a relative path from a directory to a target file
#'
#' @param target Absolute path to the target file: POSIX `/...`, Windows
#'   drive-letter `C:/...` or `C:\...`, or UNC `\\server\share\...`.
#' @param from_dir Absolute path to the directory to compute relative to.
#' @return A relative path string with `/` separators, or `target` unchanged if
#'   it is a URL or already relative. A target on a different root than
#'   `from_dir` (e.g. another Windows drive or UNC server) cannot be expressed
#'   as a relative path, so it is returned as an absolute path with `/`
#'   separators.
#'
#' @noRd
make_relative_href <- function(target, from_dir) {
  if (
    is.null(target) ||
      grepl("://", target, fixed = TRUE) ||
      !is_absolute_local_path(target)
  ) {
    return(target)
  }

  # normalizePath() returns backslashes on Windows; use forward slashes
  # throughout so the segment split below works on every platform
  target <- gsub("\\\\", "/", normalizePath(target, mustWork = FALSE))
  from_dir <- gsub("\\\\", "/", normalizePath(from_dir, mustWork = FALSE))

  # A relative path cannot cross roots (POSIX "/", a Windows drive letter, or
  # a UNC server), so a target on a different root stays absolute
  if (!identical(path_root(target), path_root(from_dir))) {
    return(target)
  }

  target_parts <- Filter(nchar, strsplit(target, "/")[[1]])
  from_parts <- Filter(nchar, strsplit(from_dir, "/")[[1]])

  n <- min(length(target_parts), length(from_parts))
  common_len <- 0L
  for (i in seq_len(n)) {
    if (target_parts[i] == from_parts[i]) common_len <- i else break
  }

  up <- rep("..", length(from_parts) - common_len)
  down <- tail(target_parts, length(target_parts) - common_len)
  parts <- c(up, down)
  return(if (length(parts) == 0) "." else paste(parts, collapse = "/"))
}


# TRUE for absolute local paths on any platform: POSIX "/...", Windows
# drive-letter paths "C:/..." or "C:\...", and UNC paths "\\server\share\...".
#
# @keywords internal
is_absolute_local_path <- function(x) {
  return(
    startsWith(x, "/") ||
      startsWith(x, "\\\\") ||
      grepl("^[A-Za-z]:[/\\\\]", x)
  )
}


# The root a normalized (forward-slash) absolute path hangs from: "c:" for a
# Windows drive, the server name for a UNC path "//server/share/...", or "/"
# for POSIX. Two paths with different roots cannot be relativized against each
# other (a relative path cannot cross drives or servers).
#
# @keywords internal
path_root <- function(path) {
  if (grepl("^[A-Za-z]:/", path)) {
    return(tolower(substr(path, 1L, 2L)))
  }
  if (startsWith(path, "//")) {
    return(tolower(strsplit(path, "/", fixed = TRUE)[[1]][[3L]]))
  }
  return("/")
}


#' Join a relative path onto a base URL
#'
#' Appends `rel` to `base`, collapsing any `.` and `..` segments so the result
#' is a clean absolute URL.
#'
#' @param base Absolute base URL, for example `"https://example.com/stac/item"`.
#' @param rel Relative path, for example `"../data/dem.tif"`.
#' @return An absolute URL string.
#'
#' @noRd
url_join <- function(base, rel) {
  matched <- regmatches(
    base,
    regexec("^([a-zA-Z][a-zA-Z0-9+.-]*://[^/]*)(/.*)?$", base)
  )[[1]]

  if (length(matched) == 3) {
    prefix <- matched[2]
    path <- matched[3]
  } else {
    prefix <- ""
    path <- base
  }

  segments <- Filter(
    nzchar,
    strsplit(paste0(path, "/", rel), "/", fixed = TRUE)[[1]]
  )

  resolved <- character(0)
  for (segment in segments) {
    if (segment == ".") {
      next
    } else if (segment == "..") {
      if (length(resolved) > 0) resolved <- resolved[-length(resolved)]
    } else {
      resolved <- c(resolved, segment)
    }
  }

  return(paste0(prefix, "/", paste(resolved, collapse = "/")))
}


#' Absolutize relative asset hrefs against an item's base URL
#'
#' Absolute published catalogs require absolute asset hrefs. Hrefs that are
#' already URLs are left alone; relative hrefs are resolved against
#' `item_base_url`; absolute local filesystem paths cannot be mapped to a URL
#' and are left unchanged with a warning.
#'
#' @noRd
absolutize_asset_hrefs <- function(item, item_base_url) {
  if (is.null(item$assets) || length(item$assets) == 0) {
    return(item)
  }

  unresolved <- character(0)

  item$assets <- lapply(item$assets, function(a) {
    if (is.null(a$href)) {
      return(a)
    }
    if (grepl("://", a$href, fixed = TRUE)) {
      return(a)
    }

    if (is_absolute_local_path(a$href)) {
      unresolved <<- c(unresolved, a$href)
      return(a)
    }

    a$href <- url_join(item_base_url, a$href)
    return(a)
  })

  if (length(unresolved) > 0) {
    cli::cli_warn(c(
      "Item {.val {item$id}} has local asset paths that cannot be made absolute.",
      "i" = "An absolute catalog requires absolute asset hrefs, but a local
             filesystem path has no URL equivalent.",
      "x" = "Left unchanged: {.file {unresolved}}",
      ">" = "Give these assets URL hrefs, or paths relative to the item
             directory, before writing an absolute catalog."
    ))
  }

  return(item)
}


#' Relativize absolute local asset hrefs against an item directory
#'
#' @noRd
relativize_asset_hrefs <- function(item, item_dir) {
  if (is.null(item$assets) || length(item$assets) == 0) {
    return(item)
  }
  item$assets <- lapply(item$assets, function(a) {
    if (!is.null(a$href)) {
      a$href <- make_relative_href(a$href, item_dir)
    }
    return(a)
  })
  return(item)
}


#' Internal function to remove stored child/item objects before writing to JSON.
#' This ensures only the standard STAC fields are written to the file.
#'
#' @noRd
strip_stored_objects <- function(stac_obj) {
  # Remove stac_children and stac_items attributes
  attr(stac_obj, "stac_children") <- NULL
  attr(stac_obj, "stac_items") <- NULL
  return(stac_obj)
}


#' Read a STAC Catalog from Disk
#'
#' @description
#' Reads a STAC Catalog, Collection, or Item from a JSON file and returns the
#' corresponding S3 object (`stac_catalog`, `stac_collection`, or `stac_item`).
#' The returned object is fully usable with all package functions, completing
#' the write/read round-trip.
#'
#' @param file (character, required) Path to the STAC JSON file, or an
#'   `http(s)://` URL of a statically served document.
#'
#' @return An S3 object of class `stac_catalog`, `stac_collection`, or
#'   `stac_item`, depending on the `type` field in the JSON.
#'
#' @examples
#' \dontrun{
#' catalog <- read_stac("path/to/catalog.json")
#' item <- read_stac("path/to/item.json")
#' remote <- read_stac("https://example.com/stac/catalog.json")
#' }
#'
#' @export
read_stac <- function(file) {
  # jsonlite::fromJSON() reads http(s) URLs directly; only local paths need
  # the existence check
  if (!grepl("^https?://", file) && !file.exists(file)) {
    cli::cli_abort("File not found: {file}")
  }

  parsed <- jsonlite::fromJSON(file, simplifyVector = FALSE)

  if (is.null(parsed$type)) {
    cli::cli_abort("Invalid STAC file: missing 'type' field")
  }

  object <- switch(
    parsed$type,
    "Feature" = parse_stac_item(parsed),
    "Catalog" = parse_stac_catalog(parsed),
    "Collection" = parse_stac_collection(parsed),
    {
      cli::cli_warn("Unknown STAC type: {parsed$type}")
      parsed
    }
  )

  # Record where the object came from so relative links can be resolved
  # against the right base without the caller passing base_path
  if (is.list(object)) {
    attr(object, "stac_source") <- file
  }
  return(object)
}


# Base for resolving an object's relative links: the directory (or URL
# directory) of the file/URL the object was read from, unless the caller
# passes an explicit base_path.
#
# @keywords internal
effective_base_path <- function(x, base_path) {
  if (!identical(base_path, ".")) {
    return(base_path)
  }
  src <- attr(x, "stac_source")
  if (is.null(src)) {
    return(base_path)
  }
  if (grepl("^https?://", src)) {
    return(sub("[^/]*$", "", src))
  }
  return(dirname(src))
}


#' Reconstruct a stac_item S3 object from a Parsed JSON List
#'
#' @noRd
parse_stac_item <- function(parsed) {
  props <- parsed$properties %||% list()

  # Extract datetime fields; constructor re-adds them to properties
  dt <- props$datetime
  start_dt <- props$start_datetime
  end_dt <- props$end_datetime
  props$datetime <- NULL
  props$start_datetime <- NULL
  props$end_datetime <- NULL

  item <- tryCatch(
    stac_item(
      id = parsed$id,
      geometry = parsed$geometry,
      bbox = if (!is.null(parsed$bbox)) unlist(parsed$bbox) else NULL,
      datetime = dt,
      start_datetime = start_dt,
      end_datetime = end_dt,
      properties = props,
      assets = parsed$assets %||% list(),
      links = parsed$links %||% list(),
      stac_version = parsed$stac_version %||% "1.1.0",
      stac_extensions = if (!is.null(parsed$stac_extensions)) {
        unlist(parsed$stac_extensions)
      } else {
        NULL
      },
      collection = parsed$collection
    ),
    error = function(e) e
  )

  # Reading is deliberately more tolerant than construction: a real-world
  # document may violate the spec (e.g. transposed bbox axes), and the right
  # place to report that is validate_stac(), not read_stac().  Fall back to a
  # raw but correctly classed object so the document is still usable.
  if (inherits(item, "error")) {
    cli::cli_warn(c(
      "Item '{parsed$id}' failed strict validation while reading ({conditionMessage(item)}).",
      i = "It was read raw; run {.fn validate_stac} on it to see the problems."
    ))
    # Mirror the constructor's datetime handling, but never fail: unparseable
    # values are kept raw so validate_stac() can report them
    lenient_dt <- function(v) {
      tryCatch(as_stac_datetime_or_null(v), error = function(e) v)
    }
    dt <- lenient_dt(dt)
    start_dt <- lenient_dt(start_dt)
    end_dt <- lenient_dt(end_dt)
    if (!is.null(dt) && (!is.null(start_dt) || !is.null(end_dt))) {
      dt <- NULL
    }
    if (!is.null(dt)) {
      props$datetime <- dt
    } else {
      props["datetime"] <- list(NULL)
      props$start_datetime <- start_dt
      props$end_datetime <- end_dt
    }
    object <- list(
      type = parsed$type %||% "Feature",
      stac_version = parsed$stac_version %||% "1.1.0",
      id = parsed$id,
      geometry = tryCatch(
        as_stac_geometry(parsed$geometry),
        error = function(e) parsed$geometry
      ),
      bbox = if (!is.null(parsed$bbox)) unlist(parsed$bbox) else NULL,
      properties = props,
      links = tryCatch(
        normalize_links(parsed$links %||% list()),
        error = function(e) parsed$links %||% list()
      ),
      assets = tryCatch(
        normalize_assets(parsed$assets %||% list()),
        error = function(e) parsed$assets %||% list()
      ),
      stac_extensions = if (!is.null(parsed$stac_extensions)) {
        unlist(parsed$stac_extensions)
      } else {
        NULL
      },
      collection = parsed$collection
    )
    class(object) <- c("stac_item", "stac_object")
    return(object)
  }

  return(item)
}


# Build an Extent object from a parsed extent list without the strict range
# checks, for lenient reading of non-conformant documents.
#
# @keywords internal
lenient_extent <- function(extent_list) {
  spatial <- structure(
    list(bbox = extent_list$spatial$bbox %||% list()),
    class = c("SpatialExtent", "stac_object")
  )
  temporal <- structure(
    list(interval = extent_list$temporal$interval %||% list()),
    class = c("TemporalExtent", "stac_object")
  )
  return(structure(
    list(spatial = spatial, temporal = temporal),
    class = c("Extent", "stac_object")
  ))
}


#' Reconstruct a stac_catalog S3 object from a Parsed JSON List
#'
#' @noRd
parse_stac_catalog <- function(parsed) {
  known <- c(
    "type",
    "stac_version",
    "id",
    "description",
    "title",
    "stac_extensions",
    "conformsTo",
    "links"
  )
  extra <- parsed[setdiff(names(parsed), known)]

  catalog <- do.call(
    stac_catalog,
    c(
      list(
        id = parsed$id,
        description = parsed$description,
        title = parsed$title,
        stac_version = parsed$stac_version %||% "1.1.0",
        stac_extensions = if (!is.null(parsed$stac_extensions)) {
          unlist(parsed$stac_extensions)
        } else {
          NULL
        },
        conformsTo = if (!is.null(parsed$conformsTo)) {
          unlist(parsed$conformsTo)
        } else {
          NULL
        },
        links = parsed$links %||% list()
      ),
      extra
    )
  )

  return(catalog)
}


#' Reconstruct a stac_collection S3 object from a Parsed JSON List
#'
#' @noRd
parse_stac_collection <- function(parsed) {
  known <- c(
    "type",
    "stac_version",
    "id",
    "description",
    "title",
    "stac_extensions",
    "conformsTo",
    "links",
    "license",
    "extent",
    "keywords",
    "providers",
    "summaries",
    "assets"
  )
  extra <- parsed[setdiff(names(parsed), known)]

  # Reconstruct extent: bbox arrays come back as lists and need unlist()
  extent_list <- list(
    spatial = list(
      bbox = lapply(parsed$extent$spatial$bbox, unlist)
    ),
    temporal = list(
      interval = parsed$extent$temporal$interval
    )
  )

  args <- c(
    list(
      id = parsed$id,
      description = parsed$description,
      license = parsed$license,
      extent = extent_list,
      title = parsed$title,
      stac_version = parsed$stac_version %||% "1.1.0",
      stac_extensions = if (!is.null(parsed$stac_extensions)) {
        unlist(parsed$stac_extensions)
      } else {
        NULL
      },
      keywords = if (!is.null(parsed$keywords)) {
        unlist(parsed$keywords)
      } else {
        NULL
      },
      providers = parsed$providers,
      summaries = parsed$summaries,
      assets = parsed$assets,
      conformsTo = if (!is.null(parsed$conformsTo)) {
        unlist(parsed$conformsTo)
      } else {
        NULL
      },
      links = parsed$links %||% list()
    ),
    extra
  )

  collection <- tryCatch(
    do.call(stac_collection, args),
    error = function(e) e
  )

  # Lenient fallback: real-world documents sometimes violate the spec (e.g.
  # transposed bbox axes, misspelled provider roles).  Reading keeps the raw
  # values so the document is still usable; validate_stac() reports problems.
  if (inherits(collection, "error")) {
    cli::cli_warn(c(
      "Collection '{parsed$id}' failed strict validation while reading ({conditionMessage(collection)}).",
      i = "It was read raw; run {.fn validate_stac} on it to see the problems."
    ))
    object <- c(
      list(
        type = "Collection",
        stac_version = parsed$stac_version %||% "1.1.0",
        id = parsed$id,
        description = parsed$description,
        title = parsed$title,
        stac_extensions = if (!is.null(parsed$stac_extensions)) {
          unlist(parsed$stac_extensions)
        } else {
          NULL
        },
        conformsTo = if (!is.null(parsed$conformsTo)) {
          unlist(parsed$conformsTo)
        } else {
          NULL
        },
        links = tryCatch(
          normalize_links(parsed$links %||% list()),
          error = function(e) parsed$links %||% list()
        )
      ),
      list(
        license = parsed$license,
        extent = lenient_extent(extent_list),
        keywords = if (!is.null(parsed$keywords)) unlist(parsed$keywords) else NULL,
        providers = parsed$providers,
        summaries = parsed$summaries,
        assets = parsed$assets
      ),
      extra
    )
    class(object) <- c("stac_collection", "stac_catalog", "stac_object")
    return(object)
  }

  return(collection)
}


#' Get Stored Children from Catalog
#'
#' @description
#' Retrieves the stored child catalogs/collections from a catalog object.
#' When children are not in memory (e.g. after `read_stac()`), set
#' `resolve = TRUE` to follow the `child` links and load them from disk.
#'
#' @param catalog A STAC Catalog or Collection object.
#' @param resolve (logical) If `TRUE` and no children are stored in memory,
#'   follow the `child` links and read each one from disk. Relative hrefs are
#'   resolved against `base_path`. Default is `FALSE`.
#' @param base_path (character) Directory used to resolve relative hrefs when
#'   `resolve = TRUE`. Defaults to the working directory.
#'
#' @return A named list of child catalogs/collections, or NULL if none exist.
#'
#' @examples
#' \dontrun{
#' # In-memory children
#' children <- get_children(catalog)
#'
#' # After read_stac(), follow links from disk
#' catalog <- read_stac("path/to/catalog.json")
#' children <- get_children(catalog, resolve = TRUE, base_path = "path/to")
#' names(children)
#' }
#'
#' @export
get_children <- function(catalog, resolve = FALSE, base_path = ".") {
  if (!inherits(catalog, "stac_catalog")) {
    cli::cli_abort("'catalog' must be a stac_catalog or stac_collection object")
  }
  base_path <- effective_base_path(catalog, base_path)
  stored <- attr(catalog, "stac_children")
  if (!is.null(stored) || !resolve) {
    return(stored)
  }
  child_links <- Filter(
    function(link) {
      return(link$rel == "child")
    },
    catalog$links
  )
  if (length(child_links) == 0) {
    return(NULL)
  }
  children <- lapply(child_links, function(link) {
    href <- link$href
    if (!grepl("^https?://", href) && !startsWith(href, "/")) {
      href <- file.path(base_path, href)
    }
    return(read_stac(href))
  })
  ids <- vapply(
    children,
    function(x) {
      return(x$id)
    },
    character(1)
  )
  return(stats::setNames(children, ids))
}


#' Get Stored Items from Catalog or Collection
#'
#' @description
#' Retrieves complete Item objects retained in the internal `"stac_items"`
#' attribute of a catalog or collection. The catalog's `links` property contains
#' only links to those Items, not the Items themselves.
#' When items are not in memory (e.g. after `read_stac()`), set
#' `resolve = TRUE` to follow the `item` links and load them from disk.
#'
#' @param catalog A STAC Catalog or Collection object.
#' @param resolve (logical) If `TRUE` and no items are stored in memory,
#'   follow the `item` links and read each one from disk. Relative hrefs are
#'   resolved against `base_path`. Default is `FALSE`.
#' @param base_path (character) Directory used to resolve relative hrefs when
#'   `resolve = TRUE`. Defaults to the working directory.
#'
#' @return A list of items, or NULL if none exist.
#'
#' @examples
#' \dontrun{
#' # In-memory items
#' items <- get_items(collection)
#'
#' # After read_stac(), follow links from disk
#' collection <- read_stac("path/to/collection.json")
#' items <- get_items(collection, resolve = TRUE, base_path = "path/to")
#' length(items)
#' }
#'
#' @export
get_items <- function(catalog, resolve = FALSE, base_path = ".") {
  if (!inherits(catalog, "stac_catalog")) {
    cli::cli_abort("'catalog' must be a stac_catalog or stac_collection object")
  }
  base_path <- effective_base_path(catalog, base_path)
  stored <- attr(catalog, "stac_items")
  if (!is.null(stored) || !resolve) {
    return(stored)
  }
  item_links <- Filter(
    function(link) {
      return(link$rel == "item")
    },
    catalog$links
  )
  if (length(item_links) == 0) {
    return(NULL)
  }
  return(lapply(item_links, function(link) {
    href <- link$href
    if (!grepl("^https?://", href) && !startsWith(href, "/")) {
      href <- file.path(base_path, href)
    }
    return(read_stac(href))
  }))
}
