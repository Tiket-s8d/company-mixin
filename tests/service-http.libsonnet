local board = (import '../lib/dependencies.libsonnet')(1);
local service = 'api.online';
local panel(id) = [p for p in board.panels if p.id == id][0];
local query(id, index, name) =
  local t = panel(id).targets[index];
  assert t.range && !t.instant && t.format == 'time_series';
  std.strReplace(t.expr, '$service_name', name);
local check(id, expected, index=0, name=service) = {
  expr: query(id, index, name), eval_time: '6m',
  exp_samples: if expected == null then [] else [{ labels: '{}', value: expected }],
};
local counter(suffix, labels, perMinute, prefix='http_server') = {
  series: prefix + '_request_duration_seconds_' + suffix + '{' + labels + '}',
  values: '0+%dx6' % perMinute,
};
local buckets(labels, cumulative, prefix='http_server') = [
  counter('bucket', labels + ',le="' + le + '"', cumulative[le], prefix)
  for le in std.objectFields(cumulative)
];
assert [t.legendFormat for t in panel(24).targets] == ['p95', 'p99'];
assert [t.legendFormat for t in panel(25).targets] == ['4xx', '5xx'];
assert panel(26).fieldConfig.defaults.unit == 'percentunit';
{
  interval: '1m',
  input_series: [
    // 10 RPS: 7 successful, 2 client errors and 1 server error.
    counter('count', 'service="api.online",http_response_status_code="200"', 420),
    counter('count', 'service="api.online",http_response_status_code="404"', 120),
    counter('count', 'service="api.online",http_response_status_code="503"', 60),
    // Other sources and similarly named services must not inflate totals.
    counter('count', 'service="api.online",http_status_code="500"', 300, 'dd_service_http'),
    counter('count', 'service_name="api.online",http_response_status_code="403"', 300),
    counter('count', 'service="apiXonline",http_response_status_code="400"', 600),
    counter('count', 'service="api.online"', 1200, 'http_client'),
    counter('count', 'service="legacy",http_status_code="200"', 180, 'dd_service_http'),
    counter('count', 'service="legacy",http_status_code="500"', 60, 'dd_service_http'),
    counter('count', 'service_name="ok",http_response_status_code="200"', 60),
    counter('count', 'service="ok",http_status_code="500"', 60, 'dd_service_http'),
    counter('count', 'service="idle",http_response_status_code="200"', 0),
    counter('count', 'service="uncoded"', 60),
  ] +
  // 570/600 complete by 200 ms, 594/600 by 500 ms across both replicas.
  buckets('service="api.online",instance="a"', { '0.2': 300, '0.5': 300, '+Inf': 300 }) +
  buckets('service="api.online",instance="b"', { '0.2': 270, '0.5': 294, '+Inf': 300 }) +
  buckets('service="api.online"', { '1': 600, '+Inf': 600 }, 'dd_service_http') +
  buckets('service="legacy"', { '1': 60, '+Inf': 60 }, 'dd_service_http'),
  metricsql_expr_test: [
    check(23, 10),
    check(24, 0.2), check(24, 0.5, 1),
    check(25, 2), check(25, 1, 1),
    check(26, 0.2), check(26, 0.1, 1),
    check(23, 4, name='legacy'),
    check(24, 0.95, name='legacy'), check(24, 0.99, 1, 'legacy'),
    check(25, 0, name='legacy'), check(26, 0.25, 1, 'legacy'),
    check(23, 1, name='ok'), check(25, 0, 1, 'ok'), check(26, 0, 1, 'ok'),
    check(23, 0, name='idle'), check(26, null, name='idle'),
    check(23, 1, name='uncoded'), check(25, null, name='uncoded'),
    check(23, null, name='absent'), check(24, null, name='absent'),
    check(25, null, name='absent'), check(26, null, name='absent'),
  ],
}
