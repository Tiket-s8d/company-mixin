// Classic Grafana panels. Keep one exact scrape target per dashboard: two
// exporters can observe the same data, especially offsets and replica sets.
local ds = { type: 'prometheus', uid: '$datasource' };
local variable(name, caption, selector, multi=true, label=name) = {
  name: name, label: caption, type: 'query', datasource: ds,
  query: 'label_values(' + selector + ', ' + label + ')',
  refresh: 1, sort: 1, multi: multi, includeAll: multi,
} + (if multi then { current: { text: 'All', value: '$__all' }, allValue: '.*' } else {});
local metric(name, filters='') =
  name + '{job="$job",instance="$instance"' + (if filters == '' then '' else ',' + filters) + '}';
local target(expr, index=0, legend='', instant=false, table=false) = {
  datasource: ds, refId: std.char(65 + index), expr: expr, instant: instant, range: !instant,
  format: if table then 'table' else 'time_series', legendFormat: legend,
};
local row(title, id, y, height, panels) =
  local n = std.length(panels);
  assert std.member([1, 2, 4], n);
  local w = 24 / n;
  [{
    type: 'row', title: title, id: id, collapsed: false, panels: [],
    gridPos: { x: 0, y: y, w: 24, h: 1 },
  }] + [
    panels[i] {
      id: id + i + 1, datasource: ds,
      gridPos: { x: w * i, y: y + 1, w: w, h: height },
    }
    for i in std.range(0, n - 1)
  ];
local health = [{
  type: 'value', options: {
    '0': { text: 'Down', color: 'red', index: 0 },
    '1': { text: 'Up', color: 'green', index: 1 },
  },
}];
{
  metric: metric,
  variable: variable,
  rate(name, filters=''): 'rate(' + metric(name, filters) + '[5m])',
  // A missing denominator, idle counter or disabled limit should leave a gap.
  ratio(num, den): '(%s) / ((%s) > 0)' % [num, den],
  stat(title, expr, unit='short', mode='value', description=''): {
    type: 'stat', title: title, description: description,
    targets: [target(expr, instant=true)],
    options: {
      colorMode: 'value', graphMode: 'none', textMode: 'value',
      reduceOptions: { calcs: ['lastNotNull'] },
    },
    fieldConfig: { overrides: [], defaults: {
      unit: unit, noValue: 'No data',
      mappings: if mode == 'up' then health else [],
      color: if mode == 'value' then { mode: 'fixed', fixedColor: 'text' } else { mode: 'thresholds' },
      thresholds: { mode: 'absolute', steps: [
        { value: null, color: if mode == 'up' then 'red' else 'green' },
        { value: 1, color: if mode == 'up' then 'green' else 'red' },
      ] },
    } },
  },
  chart(title, unit, series, description=''): {
    type: 'timeseries', title: title, description: description,
    targets: [target(series[i][1], i, series[i][0]) for i in std.range(0, std.length(series) - 1)],
    fieldConfig: {
      defaults: {
        unit: unit, min: 0, color: { mode: 'palette-classic' },
        custom: { drawStyle: 'line', lineWidth: 2, fillOpacity: 9, showPoints: 'never', spanNulls: false },
      },
      overrides: [{
        matcher: { id: 'byName', options: s[0] },
        properties: [{ id: 'color', value: { mode: 'fixed', fixedColor: s[2] } }],
      } for s in series if std.length(s) == 3],
    },
    options: {
      legend: { showLegend: true, displayMode: 'table', placement: 'bottom', calcs: ['lastNotNull', 'max'] },
      tooltip: { mode: 'multi', sort: 'desc' },
    },
  },
  table(title, expr, columns, value, unit='short', description=''): {
    type: 'table', title: title, description: description,
    targets: [target(expr, instant=true, table=true)],
    transformations: [{ id: 'organize', options: {
      excludeByName: { Time: true },
      indexByName: { [columns[i][0]]: i for i in std.range(0, std.length(columns) - 1) } + { Value: std.length(columns) },
      renameByName: { [col[0]]: col[1] for col in columns } + { Value: value },
    } }],
    options: { sortBy: [{ displayName: value, desc: true }] },
    fieldConfig: { defaults: {}, overrides: [{
      matcher: { id: 'byName', options: value },
      properties: [{ id: 'unit', value: unit }],
    }] },
  },
  board(key, title, anchor, filters, stats, sections): {
    uid: 'company-mw-' + key, title: 'Middleware / ' + title,
    tags: ['middleware', key], schemaVersion: 39, editable: true,
    time: { from: 'now-6h', to: 'now' }, refresh: '30s', graphTooltip: 1,
    templating: { list: [
      { type: 'datasource', name: 'datasource', label: 'Data source', query: 'prometheus' },
      variable('job', 'Job', anchor, false),
      variable('instance', 'Instance', anchor + '{job="$job"}', false),
    ] + filters },
    panels: row('Overview · $instance', 1, 0, 4, stats) + std.flattenArrays([
      row(sections[i][0], (i + 1) * 10, 5 + 9 * i, 8, sections[i][1])
      for i in std.range(0, std.length(sections) - 1)
    ]),
  },
}
