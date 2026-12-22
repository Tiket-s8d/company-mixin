// Exercise actual dashboard queries with the Grafana variables resolved.
local build = import '../lib/dependencies.libsonnet';
local dashboard = build(1);
local panel(board, id) = [p for p in board.panels if p.id == id][0];
local timeline = panel(dashboard, 11);
assert timeline.type == 'state-timeline' && !timeline.fieldConfig.defaults.custom.spanNulls;
assert [t.refId for t in timeline.targets] == ['A', 'B', 'C'];
assert std.all([t.range && !t.instant && t.format == 'time_series' for t in timeline.targets]);
assert [t.legendFormat for t in timeline.targets] == [
  'Service Up', 'Service Ready', '{{component_severity}} · {{component_type}} / {{component_name}}',
];
local map = panel(dashboard, 7);
local table = panel(dashboard, 9);
assert [t.refId for t in map.targets] == ['edges', 'nodes'];
assert std.all([t.instant && !t.range && t.format == 'table' for t in map.targets]);
local linksFor(p, matcher) =
  local links = [prop.value for o in p.fieldConfig.overrides if o.matcher == matcher
                 for prop in o.properties if prop.id == 'links'];
  assert std.length(links) == 1;
  links[0];
local extract = map.transformations[0];
assert extract.id == 'extractFields' && extract.options.source == 'open_service';
assert extract.options.format == 'regexp' && extract.options.regExp == '/^(?<destination>.+)$/';
local nodes = linksFor(map, { id: 'byName', options: 'destination' });
local matches = linksFor(table, { id: 'byName', options: table.transformations[0].options.renameByName.open_service });
local history = linksFor(timeline, { id: 'byRegexp', options: '^.* · service / .+$' });
assert std.length(nodes) == 2 && std.length(history) == 2 && matches == [nodes[0]];
assert std.all([l.targetBlank for l in nodes + history]);
local url = '/d/' + dashboard.uid + '/services-dependencies?';
local context = '&${datasource:queryparam}&from=${__from}&to=${__to}';
assert nodes[0].url == url + 'var-service_name=${__value.raw:percentencode}' + context;
assert history[0].url == std.strReplace(nodes[0].url, '__value.raw', '__field.labels.open_service');
assert nodes[1].url == url + 'viewPanel=' + table.id + '&var-service_name=${service_name:percentencode}' +
                       '&var-component_type=service&var-component_name=${__data.fields["id"]:percentencode}' + context;
assert history[1].url == std.strReplace(nodes[1].url, '__data.fields["id"]', '__field.labels.component_name');
local interpolate(expr, service, severity, component='.*') =
  std.foldl(function(q, v) std.strReplace(q, '$' + v[0], v[1]), [
    ['service_name', service], ['component_type', '.*'],
    ['component_name', component], ['component_severity', severity],
  ], expr);
local query(id, severity='.*', service='X', target=0, board=dashboard, component='.*') =
  interpolate(panel(board, id).targets[target].expr, service, severity, component);
// Test the actual selector sent as match[] by each chained label_values query.
local variable(board, name) = [v for v in board.templating.list if v.name == name][0];
local dotted = 'service_X.namespace_service';
local selector(name, board=dashboard, component='.*') =
  local queryText = variable(board, name).query;
  local prefix = 'label_values(';
  local suffix = ', ' + name + ')';
  assert std.startsWith(queryText, prefix) && std.endsWith(queryText, suffix);
  interpolate(queryText[std.length(prefix):std.length(queryText) - std.length(suffix)], dotted, '.*', component);
assert !variable(dashboard, 'service_name').multi && !variable(dashboard, 'service_name').includeAll;
assert selector('component_type') == 'service_component_health_status{service_name="service_X.namespace_service"}';
assert selector('component_type', build(1, 'service')) == 'service_component_health_status{service="service_X.namespace_service"}';
local check(expr, samples, time='1m') = { expr: expr, eval_time: time, exp_samples: samples };
local sample(value, labels='{}') = { labels: labels, value: value };
local service(value) = [sample(value, '{service_name="X"}')];
local db = 'service_name="X",component_type="database",component_name="postgresql",component_severity="major"';
local api = 'service_name="X",component_type="service",component_name="Y",component_severity="minor"';
local metric = 'service_component_health_status';
local dottedLabels = 'service_name="' + dotted + '",component_type="service",component_name="Y.backend",component_severity="minor"';
local shortLabels = std.strReplace(api, 'service_name="X"', 'service_name="X.shop"');
local dependencies(y) = [sample(2, '{' + db + '}'), sample(y, '{' + api + ',open_service="Y"}')];
local node(id, dest=null) = sample(1, '{id="' + id + '",title="' + id + '"' +
                                      (if dest == null then '' else ',open_service="' + dest + '"') + '}');
local graph(y, color, text) = [
  sample(2, '{' + db + ',source="X",target="database:postgresql",id="X|database:postgresql|major",color="#299c46",mainstat="Healthy",secondarystat="major"}'),
  sample(y, '{' + api + ',source="X",target="Y",id="X|Y|minor",color="' + color + '",mainstat="' + text + '",secondarystat="minor"}'),
];
// A destination can be down, duplicated across metrics, or present only
// as a caller. None of these may change the caller's health or its counts.
local dep(name, kind='service', label='service_name') =
  '%s="portal.shop",component_type="%s",component_name="%s",component_severity="major"' % [label, kind, name];
local health(labels, value=1) = { series: metric + '{' + labels + '}', values: '%dx4' % value };
local typo = dep('MessaginService');
local scoped = dep('Messaging_Service.billing');
local missing = dep('NoSuchService');
local dbOnly = dep('MessaginService', 'database');
local legacy = dep('AuthService', label='service');
local row(labels, dest='', value=2, ok=1, total=1) =
  sample(value, '{' + labels + ',ok="%d",total="%d",reporting="%d/%d"' % [ok, total, ok, total] +
                (if dest == '' then '' else ',open_service="' + dest + '"') + '}');
local suggestions = [
  row(typo, 'messaging-service', 1, 1, 2),
  row(typo, 'messaging-service.shop', 1, 1, 2),
  row(typo, 'messaging-service.billing', 1, 1, 2),
  row(typo, 'Messaging_API', 1, 1, 2),
];
{
  interval: '1m',
  input_series: [
    { series: metric + '{' + db + '}', values: '1x4' },
    { series: metric + '{' + api + ',instance="a"}', values: '1 0 0 1 1' },
    { series: metric + '{' + api + ',instance="b"}', values: '1 1 0 1 1' },
    { series: 'service_ready_status{service_name="X",instance="a"}', values: '1 1 0 0 1' },
    { series: 'service_ready_status{service_name="X",instance="b"}', values: '1 1 1 0 1' },
    { series: 'service_up_status{service_name="X",instance="a"}', values: '1 1 1 0 1' },
    { series: 'service_up_status{service_name="X",instance="b"}', values: '1x4' },
    { series: 'service_up_status{service="legacy"}', values: '1x4' },
    { series: 'service_ready_status{service_name="invalid"}', values: '7x4' },
    { series: metric + '{' + dottedLabels + '}', values: '1x4' },
    { series: metric + '{' + shortLabels + '}', values: '0x4' },
    { series: metric + '{' + std.strReplace(shortLabels, 'minor', 'major') + '}', values: '1x4' },
    { series: metric + '{' + std.strReplace(shortLabels, 'service_name=', 'service=') + '}', values: '1x4' },
    { series: metric + '{' + std.strReplace(api, 'service_name="X"', 'service_name="Y"') + '}', values: '1x4' },
    { series: metric + '{' + std.strReplace(dottedLabels, dotted, 'service_XZnamespace_service') + '}', values: '0x4' },
    { series: metric + '{' + std.strReplace(dottedLabels, dotted, 'service_X.other') + '}', values: '0x4' },
    { series: 'service_ready_status{service_name="' + dotted + '"}', values: '1x4' },
    { series: 'service_up_status{service="' + dotted + '"}', values: '1x4' },
    health(typo + ',instance="a"', 0),
    health(typo + ',instance="b"'),
    health(scoped),
    health(missing, 0),
    health(dbOnly),
    health(legacy),
    { series: 'service_up_status{service_name="messaging-service"}', values: '1x4' },
    { series: 'service_up_status{service_name="messaging-service.shop",instance="a"}', values: '0x4' },
    { series: 'service_up_status{service_name="messaging-service.shop",instance="b"}', values: '1x4' },
    { series: 'service_ready_status{service_name="messaging-service.shop"}', values: '1x4' },
    { series: 'service_ready_status{service_name="messaging-service.billing"}', values: '0x4' },
    health('service_name="Messaging_API",component_type="database",component_name="db"'),
    { series: 'service_up_status{service_name="message-queue.shop"}', values: '1x4' },
    { series: 'service_up_status{service_name="other-messaging.shop"}', values: '1x4' },
    { series: 'service_up_status{service="auth-api.admin"}', values: '1x4' },
    { series: 'service_up_status{service="auth-service.admin"}', values: '1x4' },
  ],
  metricsql_expr_test: [
    check('count(' + selector('component_type') + ')', [sample(1)]),
    check('count(' + selector('component_name') + ')', [sample(1)]),
    check('count(' + selector('component_severity', component=@'Y\\.backend') + ')', [sample(1)]),
    check(query(11, service=dotted, target=2), [sample(2, '{' + dottedLabels + ',open_service="Y.backend"}')]),
    check(query(11, service='X.shop', severity='minor', target=2), [sample(0, '{' + shortLabels + ',open_service="Y.shop"}')]),
    check(query(3, service=dotted), [sample(2, '{service_name="' + dotted + '"}')]),
    check(query(2, service=dotted, board=build(1, 'service')), [sample(2, '{service="' + dotted + '"}')]),
    check(query(2), service(2)),
    check(query(3), service(2)),
    check(query(3), service(1), '2m'),
    check(query(3), service(0), '3m'),
    check(query(4), [sample(2)]),
    check(query(12), [sample(1)]),
    check(query(5), [sample(0)]),
    check(query(12), [sample(0)], '2m'),
    check(query(5), [sample(1)], '2m'),
    check(query(5, 'major'), [sample(0)]),
    check(query(5, service='absent'), []),
    check(query(9), [
      sample(2, '{' + db + ',ok="1",total="1",reporting="1/1"}'),
      sample(1, '{' + api + ',ok="1",total="2",reporting="1/2",open_service="Y"}'),
    ]),
    check(query(9, service='portal.shop'), suggestions + [
      row(scoped, 'messaging-service.billing'), row(missing, value=0, ok=0), row(dbOnly),
    ]),
    check(query(9, service='portal.shop', component='MessaginService'), suggestions + [row(dbOnly)]),
    check(query(9, service='portal.shop', severity='minor'), []),
    check(query(9, service='portal.shop', board=build(1, 'service')), [
      row(legacy, 'auth-api.admin'), row(legacy, 'auth-service.admin'),
    ]),
    check(query(4, service='portal.shop'), [sample(4)]),
    check(query(12, service='portal.shop'), [sample(1)]),
    check(query(7), graph(1, '#ff780a', 'Partial')),
    check(query(7), graph(0, '#e02f44', 'Unavailable'), '2m'),
    check(query(7), graph(2, '#299c46', 'Healthy'), '3m'),
    check(query(7, target=1), [node('X'), node('Y', 'Y'), node('database:postgresql')]),
    check(query(7, target=1, severity='major'), [node('X'), node('database:postgresql')]),
    check(query(7, target=1, service='X.shop'), [node('X.shop'), node('Y', 'Y.shop')]),
    check(query(7, target=1, service='X.shop', board=build(1, 'service')), [node('X.shop'), node('Y', 'Y.shop')]),
    check(query(7, target=1, service=dotted), [node(dotted), node('Y.backend', 'Y.backend')]),
    check(query(7, target=1, service='Y'), [node('Y')]),
    check(query(7, target=1, service='absent'), []),
    check(query(11, target=0), service(1), '3m'),
    check(query(11, target=1), service(1), '2m'),
    check(query(11, target=1), service(0), '3m'),
    check(query(11, target=1), service(2), '4m'),
    check(query(11, target=2), dependencies(2), '0m'),
    check(query(11, target=2), dependencies(1)),
    check(query(11, target=2), dependencies(0), '2m'),
    check(query(11, target=2), dependencies(2), '3m'),
    check(query(11, 'major', target=2), [sample(2, '{' + db + '}')]),
    check(query(11, 'none', target=2), []),
    check(query(11, 'none', target=0), service(2)),
    check(query(11, 'none', target=1), service(2)),
    check(query(11, service='invalid', target=1), []),
    check(query(11, service='absent', target=0), []),
    check(query(11, target=1, board=build(0)), service(2), '3m'),
    check(query(11, target=2, board=build(0)), [sample(0, '{' + db + '}'), sample(1, '{' + api + ',open_service="Y"}')]),
    check(query(11, service='legacy', board=build(1, 'service')), [sample(2, '{service="legacy"}')]),
  ],
}
