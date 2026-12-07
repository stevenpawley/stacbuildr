# stacbuildr

## Known gaps

- There is no `remove_child()` function. Children are removed only by
  clearing the whole `stac_children` attribute. If `remove_child()` is
  ever added, it must also prune the recorded href from
  `stac_child_hrefs` alongside the child, the same way
  [`remove_item()`](https://stevenpawley.github.io/stacbuildr/reference/remove_item.md)
  prunes `stac_item_hrefs` in `drop_stored_items()`. Otherwise a child
  added with a custom `href`, removed, and re-added would leave a stale
  record that makes
  [`write_stac()`](https://stevenpawley.github.io/stacbuildr/reference/write_stac.md)
  drop the wrong link.
