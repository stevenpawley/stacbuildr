# Extent class combining spatial and temporal. Built only through stac_extent(),
# which validates both halves, so the constructor only guards against misuse.
Extent <- function(spatial = NULL, temporal = NULL) { # nolint object_name_linter
  object <- list(spatial = spatial, temporal = temporal)
  if (!is.list(object[["spatial"]]) || is.null(object[["spatial"]][["bbox"]])) {
    cli::cli_abort("spatial must be a list with a 'bbox' element.")
  }
  if (
    !is.list(object[["temporal"]]) ||
      is.null(object[["temporal"]][["interval"]])
  ) {
    cli::cli_abort("temporal must be a list with an 'interval' element.")
  }
  class(object) <- c("Extent", "stac_object")
  return(object)
}

#' Create a GeoJSON Geometry
#'
#' @description
#' Creates an S3 representation of a GeoJSON geometry. Plain GeoJSON lists are
#' accepted by [stac_item()] and converted automatically, so this constructor is
#' mainly useful when building or inspecting geometries directly.
#'
#' @param type A GeoJSON geometry type.
#' @param coordinates Coordinates for every geometry type except
#'   `"GeometryCollection"`.
#' @param geometries A list of geometries for `"GeometryCollection"`. Plain
#'   GeoJSON geometry lists are converted recursively.
#'
#' @return A `stac_geometry` S3 object. Access its fields with `$`, for example
#'   `geometry$type` and `geometry$coordinates`.
#'
#' @examples
#' geometry <- stac_geometry("Point", coordinates = c(-105, 40))
#' geometry$type
#' geometry$coordinates
#'
#' @export
stac_geometry <- function(type, coordinates = NULL, geometries = list()) {
  if (identical(type, "GeometryCollection")) {
    geometries <- lapply(geometries, as_stac_geometry)
  }
  object <- list(
    type = type,
    coordinates = coordinates,
    geometries = geometries
  )
  if (!is.character(object[["type"]])) {
    cli::cli_abort("type must be character.")
  }
  if (!is.list(object[["geometries"]])) {
    cli::cli_abort("geometries must be list.")
  }
  valid_types <- c(
    "Point",
    "LineString",
    "Polygon",
    "MultiPoint",
    "MultiLineString",
    "MultiPolygon",
    "GeometryCollection"
  )
  if (
    length(object$type) != 1L ||
      !(object$type %in% valid_types)
  ) {
    cli::cli_abort(glue::glue(
      "Geometry type '{paste(object$type, collapse = ', ')}' is not valid. ",
      "Must be one of: {paste(valid_types, collapse = ', ')}"
    ))
  }
  if (object$type == "GeometryCollection") {
    if (!is.null(object$coordinates)) {
      cli::cli_abort("GeometryCollection must not have coordinates")
    }
    if (
      !all(vapply(
        object$geometries,
        inherits,
        logical(1),
        what = "stac_geometry"
      ))
    ) {
      cli::cli_abort(
        "GeometryCollection must contain only stac_geometry objects"
      )
    }
  } else if (is.null(object$coordinates)) {
    cli::cli_abort(
      "Geometry must have coordinates unless type is GeometryCollection"
    )
  }
  class(object) <- c("stac_geometry", "stac_object")
  return(object)
}

# Normalize plain GeoJSON lists at public object boundaries.
as_stac_geometry <- function(x) {
  if (is.null(x) || inherits(x, "stac_geometry")) {
    return(x)
  }
  if (!is.list(x)) {
    cli::cli_abort(
      c(
        "'geometry' must be a stac_geometry or a GeoJSON geometry list.",
        i = "Use stac_geometry() to build one."
      )
    )
  }
  if (is.null(x[["type"]])) {
    cli::cli_abort("'geometry' must have a 'type' field.")
  }
  return(stac_geometry(
    type = x[["type"]],
    coordinates = x[["coordinates"]],
    geometries = x[["geometries"]] %||%
      list()
  ))
}

# Print methods -----------------------------------------------------------

#'
#' @exportS3Method
print.Extent <- function(x, ...) {
  cat(cli::style_bold(cli::col_cyan("<STAC Extent>")), "\n", sep = "")

  bboxes <- x$spatial$bbox
  intervals <- x$temporal$interval

  # The first bbox and interval are the overall extent; any others are the
  # more precise sub-regions and sub-periods the spec allows.
  bbox <- NULL
  if (length(bboxes) > 0) {
    b <- bboxes[[1]]
    # "[w, s, e, n]", with the elevation pair appended for a 3D bbox
    bbox <- if (length(b) == 6L) {
      as.character(glue::glue(
        "[{stac_fmt_numbers(b[c(1, 2, 4, 5)])}] elev ",
        "[{stac_fmt_numbers(b[c(3, 6)])}]"
      ))
    } else {
      as.character(glue::glue("[{stac_fmt_numbers(b)}]"))
    }
  }

  datetime <- NULL
  if (length(intervals) > 0) {
    # "start / end", with ".." for an open end
    ends <- vapply(
      intervals[[1]],
      function(v) {
        if (is.null(v) || length(v) == 0L || is.na(v)) ".." else as.character(v)
      },
      character(1)
    )
    datetime <- paste(ends, collapse = " / ")
  }

  stac_print_list_fields(list(bbox = bbox, datetime = datetime))

  if (length(bboxes) > 1L) {
    stac_print_field(
      "sub-regions",
      stac_fmt_value(length(bboxes) - 1L),
      cli::col_yellow
    )
  }
  if (length(intervals) > 1L) {
    stac_print_field(
      "sub-periods",
      stac_fmt_value(length(intervals) - 1L),
      cli::col_yellow
    )
  }

  return(invisible(x))
}

#'
#' @exportS3Method
print.stac_geometry <- function(x, ...) {
  cat(cli::style_bold(cli::col_cyan("<Geometry>")), "\n", sep = "")
  value <- if (x$type == "GeometryCollection") {
    glue::glue("{length(x$geometries)} geometries")
  } else if (is.null(x$coordinates)) {
    NULL
  } else if (is.numeric(x$coordinates) && !is.list(x$coordinates)) {
    as.character(glue::glue("[{stac_fmt_numbers(x$coordinates)}]"))
  } else {
    # GeoJSON coordinates nest differently per geometry type, so report the
    # position count rather than trying to render them.
    n <- length(unlist(x$coordinates)) %/% 2L
    as.character(glue::glue("{n} position{if (n == 1L) '' else 's'}"))
  }
  stac_print_list_fields(
    list(type = x$type, coordinates = value),
    styles = list(type = cli::col_magenta)
  )
  return(invisible(x))
}


# Methods to support serialization to JSON
#'
#' @exportS3Method
as.list.Extent <- function(x, ...) {
  # Strip names so each interval serialises as a JSON array, not an object.
  # list(start = "...", end = "...") would otherwise become {"start":...}.
  return(list(
    spatial = list(bbox = x$spatial$bbox),
    temporal = list(interval = lapply(x$temporal$interval, unname))
  ))
}

#'
#' @exportS3Method
as.list.stac_geometry <- function(x, ...) {
  # Guard the comparison: a mutated multi-value or non-character type must
  # not crash the conversion (validate_geometry() reports it as an error)
  if (
    is.character(x$type) &&
      length(x$type) == 1L &&
      !is.na(x$type) &&
      x$type == "GeometryCollection"
  ) {
    return(list(
      type = x$type,
      geometries = lapply(x$geometries, as.list)
    ))
  }
  return(list(type = x$type, coordinates = x$coordinates))
}
