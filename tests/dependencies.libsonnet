// Exercise actual dashboard queries with the Grafana variables resolved.
local dashboard = (import '../lib/dependencies.libsonnet')(1);
local query(id, severity='.*', service='X') =
  local panel = [p for p in dashboard.panels if p.id == id][0];
  std.foldl(function(q, v) std.strReplace(q, '${' + v[0] + ':regex}', v[1]), [
    ['service_name', service], ['component_type', '.*'],
    ['component_name', '.*'], ['component_severity', severity],
  ], panel.targets[0].expr);
local check(expr, samples) = { expr: expr, eval_time: '1m', exp_samples: samples };
local sample(value, labels='{}') = { labels: labels, value: value };
local db = 'service_name="X",component_type="database",component_name="postgresql",component_severity="major"';
local api = 'service_name="X",component_type="service",component_name="Y",component_severity="minor"';
local metric = 'service_component_health_status';
local table = [sample(1, '{' + db + '}'), sample(0, '{' + api + '}')];
{
  interval: '1m',
  input_series: [
    { series: metric + '{' + db + '}', values: '1x2' },
    { series: metric + '{' + api + '}', values: '0x2' },
    { series: metric + '{' + api + ',instance="replica"}', values: '1x2' },
    { series: 'service_ready_status{service_name="X"}', values: '1x2' },
    { series: 'service_up_status{service_name="X"}', values: '1x2' },
  ],
  metricsql_expr_test: [
    check(query(2), [sample(1)]),
    check(query(3), [sample(1)]),
    check(query(4), [sample(2)]),
    check(query(5), [sample(1)]),
    check(query(5, 'major'), [sample(0)]),
    check(query(5, service='absent'), []),
    check(query(9), table),
    check(query(11), table),
    check(query(7), [
      sample(1, '{' + db + ',source="X",target="database:postgresql",id="X|database:postgresql|major",color="#299c46",mainstat="Healthy",secondarystat="major"}'),
      sample(0, '{' + api + ',source="X",target="Y",id="X|Y|minor",color="#e02f44",mainstat="Unavailable",secondarystat="minor"}'),
    ]),
  ],
}
