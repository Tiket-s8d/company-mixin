local board = (import '../lib/dependencies.libsonnet')(1);
local panel(id) = [p for p in board.panels if p.id == id][0];
local check(id, samples, name='api.online') = {
  expr: std.strReplace(panel(id).targets[0].expr, '$service_name', name),
  eval_time: '6m',
  exp_samples: samples,
};
local sample(dest, value, extra='') = {
  labels: '{destination="' + dest + '"' + extra + '}', value: value,
};
local errorSample(dest, reason, value) = sample(dest, value, ',reason="' + reason + '"');
local row(dest, rps, code4, code5, other, p95=null, p99=null) = [
  sample(dest, m[1], ',measure="' + m[0] + '"')
  for m in [['RPS', rps], ['4xx/s', code4], ['5xx/s', code5], ['Other errors/s', other], ['p95', p95], ['p99', p99]]
  if m[1] != null
];
local counter(labels, n, legacy=false, suffix='count') = {
  series: (if legacy then 'dd_service_' else '') + 'http_client_request_duration_seconds_' + suffix + '{' + labels + '}',
  values: '0+%dx6' % n,
};
local histogram(labels, values, legacy=false) = [
  counter(labels + ',le="' + le + '"', values[le], legacy, 'bucket')
  for le in std.objectFields(values)
];
local get = 'service="api.online",http_request_method="GET",url_template="/items/{id}"';
local post = 'service="api.online",http_request_method="POST",url_template="/pay",server_address="bank"';
local legacy = 'service_name="legacy",operation="GET /v1/user"';
local a = 'GET /items/{id}';
local b = 'POST bank /pay';
local c = 'GET /v1/user';
assert panel(28).targets[0].instant && panel(28).transformations[0].id == 'groupingToMatrix';
assert std.all([panel(id).targets[0].range for id in [29, 30, 31, 32]]);
{
  interval: '1m',
  input_series: [
    counter(get + ',http_response_status_code="200"', 420),
    counter(get + ',http_response_status_code="404"', 120),
    counter(get + ',http_response_status_code="503",error_type="503"', 60),
    counter(post + ',http_response_status_code="200"', 240),
    counter(post + ',error_type="timeout"', 60),
    counter('service="api.online",operation="ignore",http_status_code="500"', 600, true),
    counter('service="apiXonline",http_request_method="GET",url_template="/other"', 600),
    counter(legacy + ',http_status_code="200",error="False"', 120, true),
    counter(legacy + ',http_status_code="200",error="True"', 60, true),
    counter(legacy + ',http_status_code="502",error="true"', 60, true),
    counter('service="multi",http_request_method="GET",url_template="/",server_address="a"', 60),
    counter('service="multi",http_request_method="GET",url_template="/",server_address="b"', 120),
    counter('service="unknown"', 60),
  ] +
  histogram(get + ',instance="a"', { '0.2': 300, '0.5': 300, '+Inf': 300 }) +
  histogram(get + ',instance="b"', { '0.2': 270, '0.5': 294, '+Inf': 300 }) +
  histogram(post, { '1': 300, '+Inf': 300 }) +
  histogram(legacy, { '1': 240, '+Inf': 240 }, true),
  metricsql_expr_test: [
    check(29, [sample(a, 10), sample(b, 5)]),
    check(30, [errorSample(a, '404', 2), errorSample(a, '503', 1), errorSample(b, 'timeout', 1)]),
    check(31, [sample(a, 0.2), sample(b, 0.95)]),
    check(32, [sample(a, 0.5), sample(b, 0.99)]),
    check(28, row(a, 10, 2, 1, 0, 0.2, 0.5) + row(b, 5, 0, 0, 1, 0.95, 0.99)),
    check(29, [sample(c, 4)], 'legacy'),
    check(30, [errorSample(c, '502', 1), errorSample(c, 'Client error', 1)], 'legacy'),
    check(28, row(c, 4, 0, 1, 1, 0.95, 0.99), 'legacy'),
    check(28, row('GET a /', 1, 0, 0, 0) + row('GET b /', 2, 0, 0, 0), 'multi'),
    check(29, [sample('Unknown destination', 1)], 'unknown'),
    check(28, [], 'absent'),
  ],
}
