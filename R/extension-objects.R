# Extension sub-objects are stored as plain lists ---------------------------
#
# STAC JSON carries values, not R classes: nothing in the file describes which
# constructor produced an object. stacbuildr stores the objects that live inside
# an extension field (eo:bands, table:columns, classification:classes, etc.)
# deliberately as plain lists so that a write/read round-trip is lossless:
# reading from a JSON doesn't require inference to convert them back into S3
# classes so there is nothing to get wrong.
#
# Every extension sub-object uses its constructor's argument names as its JSON
# field names, so no renaming is needed in either direction.

#' Collapse parsed JSON arrays of scalars into plain vectors
#'
#' JSON arrays parse (with `simplifyVector = FALSE`) as unnamed lists of
#' length-1 atomics, while connectors and constructors expect plain vectors
#' (buckets, coordinates, ...). This walks a parsed value recursively and
#' unlists only arrays that are provably safe to collapse.
#'
#' @details
#' Three guards prevent mangling:
#'
#' * Named lists are JSON objects, not arrays, and are never unlisted.
#' * Arrays of mixed types are never unlisted, so no element is silently
#'   coerced (see `stac_homogeneous_scalars()`).
#' * A single-element array is left as a list: that is how the writers mark a
#'   value that must not be unboxed (see [as_json_array()]), so keeping it
#'   makes the read form match the form a writer stores.
#'
#' @param x A parsed JSON value (nested lists of atomics), e.g. the
#'   `properties` of a parsed STAC Item.
#'
#' @return `x` with unnamed lists of homogeneous length-1 atomics replaced by
#'   the corresponding vector; everything else unchanged.
#'
#' @noRd
#' @examples
#' flatten_json_scalars(list(bbox = list(0, 0, 10, 10)))
#' flatten_json_scalars(list(links = list(list(href = "a.json", rel = "child"))))
#' flatten_json_scalars(list(mixed = list("a", 1)))
#' flatten_json_scalars(list(single = list(42)))
flatten_json_scalars <- function(x) {
  if (is.null(x) || !is.list(x)) {
    return(x)
  }
  if (!is.null(names(x))) {
    return(lapply(x, flatten_json_scalars))
  }
  if (length(x) > 1L && stac_homogeneous_scalars(x)) {
    return(unlist(x, use.names = FALSE))
  }
  return(lapply(x, flatten_json_scalars))
}

#' Check that an unnamed list unlists to a lossless vector
#'
#' TRUE when every element is a single atomic value and all of them are the
#' same kind of value, so that [unlist()] cannot coerce anything. Integers and
#' doubles count as one kind: a JSON number does not distinguish them.
#'
#' @param x A list.
#'
#' @return A length-1 logical value.
#'
#' @noRd
#' @examples
#' stac_homogeneous_scalars(list(0, 0, 10, 10))
#' stac_homogeneous_scalars(list(1, "a"))
#' stac_homogeneous_scalars(list(1L, 1.5))
#' stac_homogeneous_scalars(list(c(1, 2), 3))
stac_homogeneous_scalars <- function(x) {
  kinds <- vapply(
    x,
    function(e) {
      if (!is.atomic(e) || length(e) != 1L) {
        return(NA_character_)
      }
      kind <- class(e)[1]
      return(if (kind %in% c("integer", "numeric")) "number" else kind)
    },
    character(1)
  )
  return(!anyNA(kinds) && length(unique(kinds)) == 1L)
}

# Validate known fields through the constructor, then keep its normalized form
# only for fields supplied by the caller. Extra fields must not participate in
# R's partial argument matching, and omitted constructor defaults must not be
# introduced into parsed objects.
#
# @keywords internal
validate_extension_subobject <- function(x, constructor, what) {
  if (!is.list(x)) {
    cli::cli_abort(c(
      "Expected a {.field {what}} list, not {.cls {class(x)}}.",
      i = "Build one with {.fn {what}}."
    ))
  }

  nms <- names(x)
  if (
    length(x) > 0L &&
      (is.null(nms) || anyNA(nms) || any(!nzchar(nms)) || anyDuplicated(nms))
  ) {
    cli::cli_abort("A {what} object must have unique, non-empty field names.")
  }

  formals <- names(formals(constructor))
  known <- setdiff(formals, "...")
  extra <- setdiff(nms, known)
  if (length(extra) && !"..." %in% formals) {
    cli::cli_abort("Unknown {what} field{?s}: {.val {extra}}.")
  }

  args <- x[intersect(nms, known)]
  array_fields <- extension_vector_fields(constructor)
  for (field in intersect(names(args), names(array_fields))) {
    args[field] <- list(stac_array_to_vector(
      args[[field]],
      array_fields[[field]]
    ))
  }
  normalized <- do.call(constructor, args)
  for (field in names(args)) {
    if (field %in% names(normalized)) {
      x[field] <- normalized[field]
    } else if (is.null(x[[field]])) {
      x[field] <- NULL
    } else {
      cli::cli_abort(
        "Field {.field {field}} is not valid for this {what} object."
      )
    }
  }
  if (identical(constructor, cube_variable) && !"dimensions" %in% nms) {
    x["dimensions"] <- normalized["dimensions"]
  }
  return(stac_to_nested_list(x))
}

# Known JSON arrays use vectors as constructor inputs. Empty parsed arrays need
# a field-specific type; mixed scalar arrays must not be silently coerced.
# @keywords internal
stac_array_to_vector <- function(x, empty = "logical") {
  if (is.list(x)) {
    if (!is.null(names(x))) {
      cli::cli_abort("An array cannot be a named object.")
    }
    if (length(x) == 0L) {
      return(vector(empty, 0L))
    }
    if (!stac_homogeneous_scalars(x)) {
      cli::cli_abort("An array must contain values of the same scalar type.")
    }
    return(unlist(x, use.names = FALSE))
  }
  return(x)
}

extension_vector_fields <- function(constructor) {
  if (identical(constructor, classification_bitfield)) {
    return(c(roles = "character"))
  }
  if (identical(constructor, cube_dimension)) {
    return(c(axes = "character", geometry_types = "character"))
  }
  if (identical(constructor, cube_variable)) {
    return(c(dimensions = "character"))
  }
  if (identical(constructor, raster_histogram)) {
    return(c(buckets = "integer"))
  }
  return(character())
}

# Validate a list of extension sub-objects, e.g. `classes` for
# add_classification_extension(). Users can pass either the package's
# constructor output (e.g. classification_class()) or plain lists straight
# from JSON. Each entry is checked by running it through `constructor`
# (see validate_extension_subobject()), so the JSON form is validated by the
# same code as the constructor's own output -- no renaming is needed because
# JSON field names and constructor argument names coincide. If an entry is
# bad, the error says which one, e.g. 'classes[[3]]' is not a valid
# classification_class object. The entries are returned in the nested-list
# form used for storage and serialisation.
#
# Each extension file calls this directly with its constructor and the names
# used in messages. `named = TRUE` is for dictionaries keyed by name (e.g.
# cube:dimensions) rather than arrays: keys must be unique and non-empty, and
# are kept in the result.
#
# @keywords internal
validate_extension_objects <- function(
  x,
  constructor,
  arg,
  what,
  allow_null = TRUE,
  named = FALSE
) {
  if (is.null(x)) {
    if (allow_null) {
      return(NULL)
    }
    cli::cli_abort(
      "'{arg}' must be a non-empty list of {what} objects or lists."
    )
  }
  if (named) {
    if (!is.list(x) || length(x) == 0) {
      cli::cli_abort("'{arg}' must be a non-empty named list")
    }
    nms <- names(x)
    if (is.null(nms) || any(nms == "") || any(is.na(nms))) {
      cli::cli_abort("'{arg}' must be a fully named list")
    }
    if (any(duplicated(nms))) {
      cli::cli_abort("'{arg}' must not contain duplicate names")
    }
  }
  if (!is.list(x) || length(x) == 0) {
    cli::cli_abort(
      "'{arg}' must be a non-empty list of {what} objects or lists."
    )
  }

  for (i in seq_along(x)) {
    if (!is.list(x[[i]])) {
      cli::cli_abort("'{arg}[[{i}]]' is not a valid {what} object.")
    }
    x[[i]] <- tryCatch(
      validate_extension_subobject(x[[i]], constructor, what),
      error = function(e) {
        cli::cli_abort(c(
          "'{arg}[[{i}]]' is not a valid {what} object.",
          x = conditionMessage(e)
        ))
      }
    )
  }

  if (!named) {
    x <- unname(x)
  }
  return(stac_to_nested_list(x))
}
