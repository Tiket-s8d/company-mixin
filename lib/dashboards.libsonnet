// Keep upstream filenames so the generated dashboards retain their UIDs and links.
function(upstream, c)
  local available = upstream.grafanaDashboards;
  local middleware = import 'middleware/catalog.libsonnet';
  local names = c.dashboards;
  assert std.isArray(names) : 'dashboards must be an array of filenames';
  assert std.length(std.set(names)) == std.length(names) : 'Duplicate dashboard filename';
  {
    [name]:
      if name == 'service-dependencies.json' then
        (import 'dependencies.libsonnet')(c.healthyValue, c.serviceLabel)
      else if std.objectHas(middleware, name) then middleware[name]
      else
      assert std.objectHas(available, name) : 'Unknown Kubernetes Mixin dashboard: ' + name;
      (import 'rows.libsonnet')(name, (import 'single-cluster.libsonnet').dashboard(available[name]))
    for name in names
  }
