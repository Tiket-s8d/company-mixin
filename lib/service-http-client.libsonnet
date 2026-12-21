function(ds, y)
  local http = (import 'http-panels.libsonnet')(ds, y);
  // Preserve the optional host to distinguish identical paths on different
  // servers. Use the exported route template, never a raw URL with parameters.
  local rates(suffix) =
    local hist = suffix == 'bucket';
    local otel = http.rates('http_client', suffix, 'http_request_method, server_address, url_template, ' +
                            (if hist then 'le' else 'http_response_status_code, error_type'));
    local legacy = http.rates('dd_service_http_client', suffix, 'operation, ' +
                              (if hist then 'le' else 'http_status_code, error'));
    |||
      label_replace(
        label_transform(
          label_transform(
            label_join((%(otel)s), "destination", " ", "http_request_method", "server_address", "url_template")
            or on() label_copy((%(legacy)s), "operation", "destination"%(code)s),
            "destination", " +", " "),
          "destination", "^ | $", ""),
        "destination", "Unknown destination", "destination", "^$")
    ||| % { otel: otel, legacy: legacy, code: if hist then '' else ', "http_status_code", "http_response_status_code"' };
  local totals = 'sum by (destination) (' + rates('count') + ')';
  local buckets = 'sum by (destination, le) (' + rates('bucket') + ')';
  local latency(q) = 'histogram_quantile(%s, %s)' % [q, buckets];
  // HTTP failures take precedence over instrumentation flags. A 503 with
  // error_type="503" is one failed call, not two.
  local withErrors(body) = |||
    WITH (
      calls = (%(calls)s),
      http4 = label_match(calls, "http_response_status_code", "^4[0-9]{2}$"),
      http5 = label_match(calls, "http_response_status_code", "^5[0-9]{2}$"),
      flagged = label_match(calls, "error_type", ".+") or label_match(calls, "error", "(?i)^true$"),
      other = flagged unless (http4 or http5)
    )
    %(body)s
  ||| % { calls: rates('count'), body: body };
  local errors = withErrors(|||
    sum by (destination, reason) (
      label_copy(http4 or http5, "http_response_status_code", "reason")
      or label_replace(label_copy(other, "error_type", "reason"), "reason", "Client error", "reason", "^$")
    )
  |||);
  local measures = [
    ['RPS', 'sum by (destination) (calls)'],
    ['4xx/s', 'sum by (destination) (http4) or zeros'],
    ['5xx/s', 'sum by (destination) (http5) or zeros'],
    ['Other errors/s', 'sum by (destination) (other) or zeros'],
    ['p95', 'histogram_quantile(0.95, dist)'],
    ['p99', 'histogram_quantile(0.99, dist)'],
  ];
  local summary = withErrors(
    'WITH (zeros = sum by (destination) (calls) * 0, dist = ' + buckets + ')\n' +
    std.join('\nor ', ['label_set((%s), "measure", "%s")' % [m[1], m[0]] for m in measures])
  );
  local table = {
    id: 28, type: 'table', title: 'Outbound destinations · last 5m', datasource: ds,
    description: 'One row per method and destination or legacy operation. Other errors include timeouts and flagged calls without a 4xx or 5xx response.',
    gridPos: { x: 0, y: y + 1, w: 24, h: 8 },
    targets: [{ refId: 'A', datasource: ds, expr: summary, instant: true, range: false, format: 'table' }],
    transformations: [
      { id: 'groupingToMatrix', options: { rowField: 'destination', columnField: 'measure', valueField: 'Value' } },
      { id: 'organize', options: {
        indexByName: { [measures[i][0]]: i + 1 for i in std.range(0, std.length(measures) - 1) } + { 'destination\\measure': 0 },
        renameByName: { 'destination\\measure': 'Destination' },
      } },
    ],
    fieldConfig: { defaults: { noValue: '—' }, overrides: [
      { matcher: { id: 'byRegexp', options: '/^p(95|99)$/' }, properties: [{ id: 'unit', value: 's' }] },
      { matcher: { id: 'byName', options: 'Destination' }, properties: [{ id: 'custom.width', value: 400 }] },
    ] },
    options: { sortBy: [{ displayName: 'RPS', desc: true }] },
  };
  local chart(id, title, x, line, unit, expr, description, legend='{{destination}}') =
    http.chart(id, title, x, line, unit, [http.target('A', legend, expr)], description);
  {
    panels: [
      {
        id: 27, type: 'row', title: 'HTTP Client', collapsed: false, panels: [],
        gridPos: { x: 0, y: y, w: 24, h: 1 },
      },
      table,
      chart(29, 'Outgoing requests · RPS', 0, 1, 'reqps', totals,
            'All client requests per second by destination, averaged over five minutes.'),
      chart(30, 'Outgoing errors · RPS', 12, 1, 'reqps', errors,
            'Failures per second by destination and HTTP code or client error type.',
            '{{destination}} · {{reason}}'),
      chart(31, 'Client response time · p95', 0, 2, 's', latency('0.95'),
            '95th percentile of outgoing request duration by destination over five minutes.'),
      chart(32, 'Client response time · p99', 12, 2, 's', latency('0.99'),
            '99th percentile of outgoing request duration by destination over five minutes.'),
    ],
    nextY: y + 25,
  }
