# incorrect names and array shapes cannot bypass validation

    Code
      add_table_extension(plain_validation_item(), columns = list(list(nam = "id")))
    Condition
      Error in `value[[3L]]()`:
      ! 'columns[[1]]' is not a valid table_column object.
      x 'name' is required

