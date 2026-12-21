// Classic Grafana dashboard with a Prometheus datasource backed by VictoriaMetrics.
function(healthy)
  assert healthy == 0 || healthy == 1 : 'healthyValue must be 0 or 1';
  local failed = 1 - healthy;
  local worst = if healthy == 1 then 'min' else 'max';
  local ds = { type: 'prometheus', uid: '$datasource' };
  local metric = 'service_component_health_status';
  local service = 'service_name=~"${service_name:regex}"';
  local filters = [
    'component_type=~"${component_type:regex}"',
    'component_name=~"${component_name:regex}"',
    'component_severity=~"${component_severity:regex}"',
  ];
  local select(n) = metric + '{' + std.join(', ', [service] + filters[:n]) + '}';
  local health = worst + ' by (service_name, component_type, component_name, component_severity) (' + select(3) + ')';
  local status(name) = worst + '(' + name + '{' + service + '})';
  // Grafana derives nodes directly from the source and target fields.
  local edges = |||
    WITH (
      states = %(health)s,
      links = label_join(label_copy(states, "service_name", "source", "component_severity", "secondarystat"),
                         "target", ":", "component_type", "component_name"),
      targets = label_replace(links, "target", "$1", "target", "^service:(.+)$"),
      ids = label_join(targets, "id", "|", "source", "target", "component_severity")
    )
    label_set(ids == %(ok)d, "color", "#299c46", "mainstat", "Healthy")
    or label_set(ids == %(bad)d, "color", "#e02f44", "mainstat", "Unavailable")
    or label_set((ids != 0) != 1, "color", "#8e8e8e", "mainstat", "Unknown")
  ||| % { health: health, ok: healthy, bad: failed };
  local variable(name, caption, selector, multi=true) = {
    name: name, label: caption, type: 'query', datasource: ds, refresh: 1, sort: 1,
    query: 'label_values(' + selector + ', ' + name + ')',
    multi: multi, includeAll: multi,
  } + (if multi then { allValue: '.*', current: { text: 'All', value: '$__all' } } else {});
  local position(x, y, w, h) = { x: x, y: y, w: w, h: h };
  local row(id, title, y) = {
    id: id, title: title, type: 'row', gridPos: position(0, y, 24, 1), collapsed: false, panels: [],
  };
  local mappings(good, bad) = [{
    type: 'value',
    options: {
      [std.toString(healthy)]: { text: good, color: 'green', index: 0 },
      [std.toString(failed)]: { text: bad, color: 'red', index: 1 },
    },
  }];
  local panel(id, kind, title, grid, expr, instant=true) = {
    id: id, title: title, type: kind, gridPos: grid, datasource: ds,
    targets: [{
      datasource: ds, refId: if kind == 'nodeGraph' then 'edges' else 'A',
      expr: expr, instant: instant, range: !instant,
      format: if std.member(['nodeGraph', 'table'], kind) then 'table' else 'time_series',
      legendFormat: if instant then '' else '{{component_type}} / {{component_name}} · {{component_severity}}',
    }],
  };
  local stat(id, title, expr, maps=[]) =
    panel(id, 'stat', title, position(6 * (id - 2), 1, 6, 4), expr) {
      options: { colorMode: 'value', graphMode: 'none', textMode: 'value', reduceOptions: { calcs: ['lastNotNull'] } },
      fieldConfig: { defaults: { noValue: 'No data', mappings: maps, color: { mode: 'fixed', fixedColor: 'text' } }, overrides: [] },
    };
  {
    uid: 'company-service-dependencies',
    title: 'Services / Dependencies',
    schemaVersion: 39, tags: ['services', 'dependencies'], editable: true,
    time: { from: 'now-6h', to: 'now' }, refresh: '30s',
    templating: { list: [
      { type: 'datasource', name: 'datasource', label: 'Data source', query: 'prometheus' },
      variable('service_name', 'Service', '{__name__=~"service_component_health_status|service_up_status|service_ready_status"}', false),
      variable('component_type', 'Type', select(0)),
      variable('component_name', 'Component', select(1)),
      variable('component_severity', 'Severity', select(2)),
    ] },
    panels: [
      row(1, 'Service · $service_name', 0),
      stat(2, 'Up', status('service_up_status'), mappings('Up', 'Down')),
      stat(3, 'Readiness', status('service_ready_status'), mappings('Ready', 'Not ready')),
      stat(4, 'Dependencies', 'count(' + health + ')'),
      stat(5, 'Unavailable', 'sum((' + health + ') == bool ' + std.toString(failed) + ')') {
        fieldConfig+: { defaults+: {
          color: { mode: 'thresholds' },
          thresholds: { mode: 'absolute', steps: [{ value: null, color: 'green' }, { value: 1, color: 'red' }] },
        } },
      },
      row(6, 'Dependency map', 5),
      panel(7, 'nodeGraph', 'Direct dependencies · $service_name', position(0, 6, 24, 13), edges) {
        description: 'Green = healthy, red = unavailable, grey = unknown. Hover over a link for severity.',
        options: {},
      },
      row(8, 'Current status', 19),
      panel(9, 'table', 'Components', position(0, 20, 24, 8), health) {
        transformations: [{ id: 'organize', options: {
          excludeByName: { Time: true },
          indexByName: { component_type: 0, component_name: 1, component_severity: 2, Value: 3, service_name: 4 },
          renameByName: { service_name: 'Service', component_type: 'Type', component_name: 'Component', component_severity: 'Severity', Value: 'Gauge' },
        } }],
        fieldConfig: { defaults: {}, overrides: [{
          matcher: { id: 'byName', options: 'Gauge' },
          properties: [
            { id: 'custom.cellOptions', value: { type: 'color-text' } },
            { id: 'mappings', value: mappings('Healthy · ' + std.toString(healthy), 'Unavailable · ' + std.toString(failed)) },
          ],
        }] },
      },
      row(10, 'History', 28),
      panel(11, 'state-timeline', 'Dependency health', position(0, 29, 24, 10), health, false) {
        fieldConfig: { defaults: { mappings: mappings('Healthy', 'Unavailable'), custom: { spanNulls: false } }, overrides: [] },
        options: { mergeValues: true, showValue: 'auto', rowHeight: 0.9 },
      },
    ],
  }
