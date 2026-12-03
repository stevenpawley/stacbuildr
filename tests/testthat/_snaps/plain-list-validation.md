# incorrect names and array shapes cannot bypass validation

    Code
      add_table_extension(plain_validation_item(), columns = list(list(nam = "id")))
    Condition
      Error in `value[[3L]]()`:
      ! 'columns[[1]]' is not a valid table_column object.
      x 'name' is required

---

    Code
      add_render_extension(plain_validation_item(), renders = list(rgb = list(assets = "data",
        title = list("not a scalar"))))
    Condition
      Error in `value[[3L]]()`:
      ! 'renders[[1]]' is not a valid render_object object.
      x title must be a single character string

---

    Code
      add_render_extension(plain_validation_item(), renders = list(rgb = list(assets = list(
        "data", 1))))
    Condition
      Error in `value[[3L]]()`:
      ! 'renders[[1]]' is not a valid render_object object.
      x An array must contain values of the same scalar type.

