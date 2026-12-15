#' Strip trailing slashes from a URL or path
#'
#' @param path A character string representing a URL or file path.
#' @return The same string with any trailing slashes removed, except for "http://".
#' @export
strip_trailing_slashes <- function(path) {
  if (is.null(path) || !is.character(path) || length(path) != 1) {
    return(path)
  }

  # Handle cases where path is just "/" or empty
  if (path == "/") return("/")
  if (nchar(path) == 0) return(path)

  # Remove trailing slashes, but don't turn "http://" into "http:"
  while (substr(path, nchar(path), nchar(path)) == "/" && nchar(path) > 5) {
    path <- substr(path, 1, nchar(path) - 1)
  }

  return(path)
}
