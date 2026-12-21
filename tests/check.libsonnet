function(alerts, dashboards, c)
  local actual = std.sort([a.alert for a in alerts]);
  local expected = std.objectFields(c.alerts);
  local checkDashboard(name) =
    local d = dashboards[name];
    assert std.isObject(d) : 'Expected a dashboard object for ' + name;
    assert std.isString(d.title) && d.title != '' : 'Missing dashboard title in ' + name;
    assert std.isArray(d.panels) && std.length(d.panels) > 0 : 'No dashboard panels in ' + name;
    true;

  // Sorting instead of taking a set also catches duplicate alert names.
  assert actual == expected : 'Expected alerts %s, got %s' % [expected, actual];
  assert std.objectFields(dashboards) == std.sort(c.dashboards) : 'Dashboard filenames differ from config';
  std.all([checkDashboard(name) for name in c.dashboards])
