# stripping statistics omits raster:bands when a band would be empty

    Code
      collection <- add_item_assets(collection)
    Condition
      Warning:
      Omitting raster:bands from item asset "data".
      i Removing per-asset statistics would leave an empty band.

