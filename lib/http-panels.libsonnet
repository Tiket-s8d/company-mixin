function(ds, y) {
  // Select one complete source per step. A plain "or" would mix status
  // codes, operations or buckets from two exporters for the same service.
  rates(prefix, suffix, labels): std.join('\nor on() ', [
    'sum by (%s) (rate(%s_request_duration_seconds_%s{%s="$service_name"}[5m]))' %
    [labels, prefix, suffix, key]
    for key in ['service', 'service_name']
  ]),
  target(ref, legend, expr): {
    datasource: ds, refId: ref, legendFormat: legend, expr: expr,
    instant: false, range: true, format: 'time_series',
  },
  chart(id, title, x, line, unit, targets, description): {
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
  },
}
