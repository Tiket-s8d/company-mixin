// Incoming HTTP. Outgoing requests are grouped by destination in service-http-client.
function(ds, y)
  local http = (import 'http-panels.libsonnet')(ds, y);
  local target = http.target;
  local chart = http.chart;
  local rates(suffix, otelLabel, legacyLabel) =
    local legacy = http.rates('dd_service_http', suffix, legacyLabel);
    http.rates('http_server', suffix, otelLabel) + '\nor on() ' +
    (if otelLabel == legacyLabel then legacy else
       'label_copy((%s), "%s", "%s")' % [legacy, legacyLabel, otelLabel]);
  local requests = rates('count', 'http_response_status_code', 'http_status_code');
  local buckets = rates('bucket', 'le', 'le');
  local errors(code, ratio) = |||
    WITH (
      traffic = (%(requests)s),
      responses = sum(label_match(traffic, "http_response_status_code", "^[1-5][0-9]{2}$")),
      failures = sum(label_match(traffic, "http_response_status_code", "^%(code)d[0-9]{2}$"))
    )
    (failures or (responses * 0))%(divide)s
  ||| % { requests: requests, code: code, divide: if ratio then ' / (responses > 0)' else '' };
  local errorTargets(ratio) = [
    target('A', '4xx', errors(4, ratio)),
    target('B', '5xx', errors(5, ratio)),
  ];
  {
    panels: [
      {
        id: 22, type: 'row', title: 'HTTP', collapsed: false, panels: [],
        gridPos: { x: 0, y: y, w: 24, h: 1 },
      },
      chart(23, 'Incoming requests · RPS', 0, 0, 'reqps', [
        target('A', 'RPS', 'sum(' + requests + ')'),
      ], 'Requests per second across all routes, replicas and response codes. Five-minute average.'),
      chart(24, 'Response time · p95 / p99', 12, 0, 's', [
        target('A', 'p95', 'histogram_quantile(0.95, ' + buckets + ')'),
        target('B', 'p99', 'histogram_quantile(0.99, ' + buckets + ')'),
      ], 'Server response time across all routes and status codes. Five-minute histogram buckets are summed before computing percentiles.'),
      chart(25, 'HTTP errors · RPS', 0, 1, 'reqps', errorTargets(false),
            'Responses per second by HTTP status class, averaged over five minutes. Includes 404.'),
      chart(26, 'HTTP errors · share', 12, 1, 'percentunit', errorTargets(true),
            'Share of responses with a known HTTP status over five minutes. No traffic leaves a gap.'),
    ],
    nextY: y + 17,
  }
