// Expand a component into one row per matching service, only for the instant
// Components table. Keep the original health value and the caller's labels.
function(rows, serviceLabel, catalogSelector, keys)
  // Compare each hint with the same number of characters from the service.
  // MetricsQL accepts a fixed regexp, not a different pattern per series.
  // For "abc:abcdef" the branch .{3}:(.{3}) captures "abc". Exactly one
  // capture contributes to the replacement. Short hints use equality, as
  // do names longer than a Kubernetes DNS label.
  local lengths = std.range(3, 63);
  local branches = ['.{%d}:(.{%d})' % [n, n] for n in lengths];
  local captures = ['$%d' % i for i in std.range(1, std.length(lengths))];
  // Join on the first three characters to avoid comparing every component
  // to every service. Keep open_service on the join to distinguish candidates.
  // Without an explicit namespace each candidate's namespace is acceptable.
  |||
    WITH (
      rows = (%(rows)s),
      normalize(q, src, dst) = label_transform(
        label_lowercase(label_transform(label_copy(q, src, dst), dst, "[.][^.]+$", ""), dst),
        dst, "[-_ ]", ""),
      components = normalize(label_match(rows, "component_type", "^service$"), "component_name", "hint"),
      hints = label_replace(components, "hint", "$1", "hint", "^(.{3,})service$"),
      catalog = label_move(group by (%(service)s) (%(catalog)s), "%(service)s", "open_service"),
      services = normalize(catalog, "open_service", "base"),
      head(q, src) = label_replace(q, "head", "$1", src, "^(.{1,3}).*$"),
      pairs = head(label_match(hints, "hint", ".+"), "hint")
              * on (head) group_left(open_service, base) head(services, "base"),
      scoped = label_replace(pairs, "actual_ns", "$1", "open_service", "^.+[.]([^.]+)$"),
      requested = label_replace(label_copy(scoped, "actual_ns", "wanted_ns"),
                                "wanted_ns", "$1", "component_name", "^.+[.]([^.]+)$"),
      probe = label_join(labels_equal(requested, "actual_ns", "wanted_ns"), "probe", ":", "hint", "base"),
      trimmed = label_replace(probe, "base", "%(captures)s", "probe", "^(?:%(branches)s).*$"),
      matches = label_del(labels_equal(trimmed, "base", "hint"),
                          "head", "hint", "base", "probe", "actual_ns", "wanted_ns")
    )
    sort_by_label(matches or on (%(keys)s) rows, "component_type", "component_name", "component_severity", "open_service")
  ||| % {
    rows: rows, service: serviceLabel, catalog: catalogSelector, keys: keys,
    branches: std.join('|', branches), captures: std.join('', captures),
  }
