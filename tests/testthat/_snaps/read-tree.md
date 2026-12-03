# recursive reads report incomplete or invalid trees

    Code
      read_stac("root.json")
    Condition
      Error in `read_stac_node()`:
      ! File not found: ./missing.json

---

    Code
      read_stac("root.json")
    Condition
      Error in `read_stac_node()`:
      ! Cycle detected while following STAC link: '././root.json'.

---

    Code
      read_stac("root.json")
    Condition
      Error in `read_stac_node()`:
      ! Cycle detected while following STAC link: '././root.json'.

---

    Code
      read_stac("root.json")
    Condition
      Error in `FUN()`:
      ! STAC "item" link "other.json" does not point to a stac_item.

---

    Code
      read_stac("root.json")
    Condition
      Error in `read_stac_node()`:
      ! Cannot read STAC URL "https://example.com/catalog.json".
      i Reading currently supports local filesystem paths only.

---

    Code
      read_stac("root.json")
    Condition
      Error in `read_stac_node()`:
      ! Duplicate child IDs under STAC catalog "root": "root".

