// Incoming HTTP only. Pick a complete set of status codes or buckets at each
// step. Plain "or" would mix in missing status codes from the legacy exporter.
function(ds, y)
  local rates(suffix, otelLabel, legacyLabel) =
    local aggregate(prefix, label, service) =
      'sum by (%s) (rate(%s_request_duration_seconds_%s{%s="$service_name"}[5m]))' %
      [label, prefix, suffix, service];
    local family(prefix, label) =
      aggregate(prefix, label, 'service') + '\nor on() ' + aggregate(prefix, label, 'service_name');
    local legacy = family('dd_service_http', legacyLabel);
    family('http_server', otelLabel) + '\nor on() ' +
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
  local target(ref, legend, expr) = {
    datasource: ds, refId: ref, legendFormat: legend, expr: expr,
    instant: false, range: true, format: 'time_series',
  };
  local errorTargets(ratio) = [
    target('A', '4xx', errors(4, ratio)),
    target('B', '5xx', errors(5, ratio)),
  ];
  local chart(id, title, x, line, unit, targets, description) = {
    id: id, title: title, type: 'timeseries', datasource: ds, targets: targets,
    description: description,
    gridPos: { x: x, y: y + 1 + line * 8, w: 12, h: 8 },
    fieldConfig: {
      defaults: {
        unit: unit, min: 0, color: { mode: 'palette-classic' },
        custom: { drawStyle: 'line', fillOpacity: 8, lineWidth: 2, showPoints: 'never', spanNulls: false },
      },
      overrides: [
        {
          matcher: { id: 'byName', options: t.legendFormat },
          properties: [{ id: 'color', value: { mode: 'fixed', fixedColor: if t.legendFormat == '4xx' then 'orange' else 'red' } }],
        }
        for t in targets if std.member(['4xx', '5xx'], t.legendFormat)
      ],
    },
    options: {
      legend: { showLegend: true, displayMode: 'table', placement: 'bottom', calcs: ['lastNotNull', 'max'] },
      tooltip: { mode: 'multi', sort: 'desc' },
    },
  };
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
