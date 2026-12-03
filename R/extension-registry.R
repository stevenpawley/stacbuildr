# Registry of the STAC extensions bundled with stacbuildr --------------------
#
# One authoritative table mapping each extension's short name (the path
# segment in its stac-extensions.github.io schema URI) to the schema version
# this package targets. The add_*_extension() functions declare their schema
# via add_stac_extension(), which reads this table, so a version bump is a
# one-line change here instead of an edit in each extension file.
#
# tools/check-extensions.R (run by a scheduled GitHub workflow) also reads
# this table to detect upstream releases and open update PRs.

# @keywords internal
stac_extension_registry <- list(
  classification = list(version = "v2.0.0"),
  datacube       = list(version = "v2.3.0"),
  eo             = list(version = "v1.1.0"),
  pointcloud     = list(version = "v2.0.0"),
  projection     = list(version = "v2.0.0"),
  raster         = list(version = "v1.1.0"),
  render         = list(version = "v2.0.0"),
  scientific     = list(version = "v1.0.0"),
  table          = list(version = "v1.2.0"),
  vector         = list(version = "v0.1.0")
)


# Look up one registry entry, aborting on an unknown name so that a typo in
# an add_*_extension() call fails loudly instead of writing a wrong URI.
#
# @keywords internal
stac_extension_entry <- function(name) {
  entry <- stac_extension_registry[[name]]
  if (is.null(entry)) {
    cli::cli_abort(c(
      "Unknown stacbuildr extension: {.val {name}}.",
      i = "Known extensions: {.val {names(stac_extension_registry)}}."
    ))
  }
  return(entry)
}


# Schema URI for a bundled extension. Precedence: an explicit `version`
# argument, then the `stacbuildr.extension_versions` option (a named
# character vector, e.g. c(vector = "v0.2.0")), then the registry default.
#
# @keywords internal
extension_schema_uri <- function(name, version = NULL) {
  entry <- stac_extension_entry(name)

  if (is.null(version)) {
    overrides <- getOption("stacbuildr.extension_versions", default = character())
    if (is.list(overrides)) {
      overrides <- unlist(overrides, use.names = TRUE)
    }
    hit <- overrides[name]
    if (!is.null(hit) && length(hit) == 1L && !is.na(hit) && nzchar(hit)) {
      version <- hit
    }
  }

  version <- version %||% entry$version
  return(paste0(
    "https://stac-extensions.github.io/",
    name,
    "/",
    version,
    "/schema.json"
  ))
}


# Declare a bundled extension on a STAC object: appends its schema URI to
# `stac_extensions` (at most once). Works on items and collections alike,
# since both carry the field. This is the single replacement for the
# per-file hardcoded URI blocks in every add_*_extension() function.
#
# @keywords internal
add_stac_extension <- function(x, name, version = NULL) {
  if (is.null(version) && name %in% c("eo", "raster")) {
    # These writers emit v1.1 fields, so a session option must not change
    # the schema they declare. Explicit URI lookup remains available.
    version <- stac_extension_entry(name)$version
  }
  return(declare_stac_extension_uri(x, name, extension_schema_uri(name, version)))
}


# An empty fragment points to the same document, but the schemas require
# the canonical declaration without it.
canonical_extension_uri <- function(uri) {
  return(sub("^([^#]*schema\\.json)#$", "\\1", uri))
}


stac_extension_uris <- function(extensions, name) {
  return(grep(
    paste0(
      "^https?://stac-extensions\\.github\\.io/", name,
      "/[^/?#]+/schema\\.json([?#].*)?$"
    ),
    canonical_extension_uri(extensions),
    value = TRUE
  ))
}


# Use a known URI when copying fields rather than writing new ones.
declare_stac_extension_uri <- function(x, name, uri) {
  if (name %in% c("eo", "raster")) {
    conflicts <- setdiff(stac_extension_uris(x$stac_extensions, name), uri)
    if (length(conflicts) > 0L) {
      cli::cli_abort(c(
        "Cannot declare {.val {uri}} alongside conflicting {name} declarations: {.val {conflicts}}.",
        i = "Migrate the {name} fields and their schema declaration together before retrying."
      ))
    }
    extensions <- x$stac_extensions
    existing <- canonical_extension_uri(extensions) %in% uri
    if (any(existing)) {
      extensions[existing] <- uri
      x$stac_extensions <- extensions[!existing | !duplicated(extensions)]
      return(x)
    }
  }

  if (is.null(x$stac_extensions)) {
    x$stac_extensions <- character(0)
  }
  if (!uri %in% x$stac_extensions) {
    x$stac_extensions <- c(x$stac_extensions, uri)
  }
  return(x)
}
