function(alerts, dashboards, c)
  local actual = std.sort([a.alert for a in alerts]);
  local expected = std.objectFields(c.alerts);
  local expectedRows = {
    'service-dependencies.json': ['Service · $service_name', 'Service & dependency health', 'HTTP', 'HTTP Client', 'Kubernetes Pods', 'Dependency map', 'Current status'],
    'k8s-resources-namespace.json': ['Overview', 'CPU', 'Memory', 'Network', 'Storage I/O'],
    'k8s-resources-pod.json': ['CPU', 'Memory', 'Network', 'Storage I/O'],
    'k8s-resources-workload.json': ['CPU', 'Memory', 'Network'],
  };
  local checkDashboard(name) =
    local d = dashboards[name];
    assert std.isObject(d) : 'Expected a dashboard object for ' + name;
    assert std.isString(d.title) && d.title != '' : 'Missing dashboard title in ' + name;
    assert std.isArray(d.panels) && std.length(d.panels) > 0 : 'No dashboard panels in ' + name;
    if !std.objectHas(expectedRows, name) then true else
    local rows = [p for p in d.panels if p.type == 'row'];
    assert [r.title for r in rows] == expectedRows[name] : 'Unexpected rows in ' + name;
    assert std.length(std.set([p.id for p in d.panels])) == std.length(d.panels) : 'Duplicate panel ID in ' + name;
    assert std.all([!r.collapsed && r.panels == [] && r.gridPos.w == 24 for r in rows]) : 'Invalid row in ' + name;
    true;

  // Sorting instead of taking a set also catches duplicate alert names.
  assert actual == expected : 'Expected alerts %s, got %s' % [expected, actual];
  assert std.objectFields(dashboards) == std.sort(c.dashboards) : 'Dashboard filenames differ from config';
  std.all([checkDashboard(name) for name in c.dashboards])
