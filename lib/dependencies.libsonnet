// Classic Grafana dashboard with a Prometheus datasource backed by VictoriaMetrics.
function(healthy, serviceLabel='service_name')
  assert healthy == 0 || healthy == 1 : 'healthyValue must be 0 or 1';
  assert std.member(['service_name', 'service'], serviceLabel) : 'Expected service_name or service';
  local ds = { type: 'prometheus', uid: '$datasource' };
  local http = (import 'service-http.libsonnet')(ds, 19);
  local client = (import 'service-http-client.libsonnet')(ds, http.nextY);
  local pods = (import 'service-pods.libsonnet')(ds, client.nextY);
  local metric = 'service_component_health_status';
  // Service is a single literal, including the namespace suffix. Let the
  // Prometheus datasource escape multi-value filters for the query string.
  local service = serviceLabel + '="$service_name"';
  local filters = [
    'component_type=~"$component_type"',
    'component_name=~"$component_name"',
    'component_severity=~"$component_severity"',
  ];
  local select(n) = metric + '{' + std.join(', ', [service] + filters[:n]) + '}';
  // On binary gauges min + max gives 0 for none, 1 for some, 2 for all.
  // Exclude non-binary samples and never substitute a zero for an absent series.
  local keys = serviceLabel + ', component_type, component_name, component_severity';
  local states(selector, labels, expr='states') = |||
    WITH (
      raw = %(selector)s,
      passing = ((raw == 0 or raw == 1) == bool %(healthy)d),
      states = min by (%(keys)s) (passing) + max by (%(keys)s) (passing)
    )
    %(expr)s
  ||| % { selector: selector, healthy: healthy, keys: labels, expr: expr };
  local components(expr='states') = states(select(3), keys, expr);
  local up = states('service_up_status{' + service + '}', serviceLabel);
  local ready = states('service_ready_status{' + service + '}', serviceLabel);
  // count_values attaches each count as a label to a single series of value 1.
  local details = components(|||
    label_join(
      states
      * on (%(keys)s) group_left(ok)
        count_values by (%(keys)s) ("ok", sum by (%(keys)s) (passing))
      * on (%(keys)s) group_left(total)
        count_values by (%(keys)s) ("total", count by (%(keys)s) (passing)),
      "reporting", "/", "ok", "total"
    )
  ||| % { keys: keys });
  // Grafana derives nodes directly from the source and target fields.
  local edges = components(|||
    WITH (
      links = label_join(label_copy(states, "%(service)s", "source", "component_severity", "secondarystat"),
                         "target", ":", "component_type", "component_name"),
      targets = label_replace(links, "target", "$1", "target", "^service:(.+)$"),
      ids = label_join(targets, "id", "|", "source", "target", "component_severity")
    )
    label_set(ids == 2, "color", "#299c46", "mainstat", "Healthy")
    or label_set(ids == 1, "color", "#ff780a", "mainstat", "Partial")
    or label_set(ids == 0, "color", "#e02f44", "mainstat", "Unavailable")
  ||| % { service: serviceLabel });
  local variable(name, caption, selector, multi=true, label=name) = {
    name: name, label: caption, type: 'query', datasource: ds, refresh: 1, sort: 1,
    query: 'label_values(' + selector + ', ' + label + ')',
    multi: multi, includeAll: multi,
  } + (if multi then { allValue: '.*', current: { text: 'All', value: '$__all' } } else {});
  local position(x, y, w, h) = { x: x, y: y, w: w, h: h };
  local row(id, title, y) = {
    id: id, title: title, type: 'row', gridPos: position(0, y, 24, 1), collapsed: false, panels: [],
  };
  local mappings(good='Healthy', bad='Unavailable') = [{
    type: 'value',
    options: {
      '2': { text: good, color: 'green', index: 0 },
      '1': { text: 'Partial', color: 'orange', index: 1 },
      '0': { text: bad, color: 'red', index: 2 },
    },
  }];
  local history(ref, expr, legend) = {
    datasource: ds, refId: ref, expr: expr, legendFormat: legend,
    instant: false, range: true, format: 'time_series',
  };
  local panel(id, kind, title, grid, expr) = {
    id: id, title: title, type: kind, gridPos: grid, datasource: ds,
    targets: [{
      datasource: ds, refId: if kind == 'nodeGraph' then 'edges' else 'A',
      expr: expr, instant: true, range: false,
      format: if std.member(['nodeGraph', 'table'], kind) then 'table' else 'time_series',
    }],
  };
  local stat(id, title, x, w, expr, maps=[]) =
    panel(id, 'stat', title, position(x, 1, w, 4), expr) {
      options: { colorMode: 'value', graphMode: 'none', textMode: 'value', reduceOptions: { calcs: ['lastNotNull'] } },
      fieldConfig: { defaults: { noValue: 'No data', mappings: maps, color: { mode: 'fixed', fixedColor: 'text' } }, overrides: [] },
    };
  local countStat(id, title, x, state, color) =
    stat(id, title, x, 5, components('sum(states == bool %d)' % state)) {
      fieldConfig+: { defaults+: {
        color: { mode: 'thresholds' },
        thresholds: { mode: 'absolute', steps: [{ value: null, color: 'green' }, { value: 1, color: color }] },
      } },
    };
  {
    uid: 'company-service-dependencies',
    title: 'Services / Dependencies',
    schemaVersion: 39, tags: ['services', 'dependencies'], editable: true,
    time: { from: 'now-6h', to: 'now' }, refresh: '30s',
    templating: { list: [
      { type: 'datasource', name: 'datasource', label: 'Data source', query: 'prometheus' },
      variable('service_name', 'Service', '{__name__=~"service_component_health_status|service_up_status|service_ready_status"}', false, serviceLabel),
      variable('component_type', 'Type', select(0)),
      variable('component_name', 'Component', select(1)),
      variable('component_severity', 'Severity', select(2)),
    ] + pods.variables },
    panels: [
      row(1, 'Service · $service_name', 0),
      stat(2, 'Up', 0, 4, up, mappings('Up', 'Down')),
      stat(3, 'Readiness', 4, 4, ready, mappings('Ready', 'Not ready')),
      stat(4, 'Dependencies', 8, 6, components('count(states)')),
      countStat(12, 'Partial', 14, 1, 'orange'),
      countStat(5, 'Unavailable', 19, 0, 'red'),
      row(10, 'Service & dependency health', 5),
      {
        id: 11, type: 'state-timeline', title: 'Health history · $service_name',
        description: 'Each row compares reporting instances. Green: all healthy. Orange: some healthy. Red: none healthy. Gaps: no data.',
        datasource: ds, gridPos: position(0, 6, 24, 13),
        targets: [
          history('A', up, 'Service Up'),
          history('B', ready, 'Service Ready'),
          history('C', components(), '{{component_severity}} · {{component_type}} / {{component_name}}'),
        ],
        fieldConfig: { defaults: { mappings: mappings(), custom: { spanNulls: false } }, overrides: [] },
        options: {
          mergeValues: true, showValue: 'auto', rowHeight: 0.9,
          legend: { showLegend: true, displayMode: 'list', placement: 'bottom' },
          tooltip: { mode: 'multi', sort: 'none' },
        },
      },
    ] + http.panels + client.panels + pods.panels + [
      row(6, 'Dependency map', pods.nextY),
      panel(7, 'nodeGraph', 'Direct dependencies · $service_name', position(0, pods.nextY + 1, 24, 13), edges) {
        description: 'Green = healthy, orange = partial, red = unavailable. Hover over a link for severity.',
        options: {},
      },
      row(8, 'Current status', pods.nextY + 14),
      panel(9, 'table', 'Components', position(0, pods.nextY + 15, 24, 8), details) {
        description: 'Healthy / reporting counts binary samples, assuming one series per instance.',
        transformations: [{ id: 'organize', options: {
          excludeByName: { Time: true, ok: true, total: true, [serviceLabel]: true },
          indexByName: { component_type: 0, component_name: 1, component_severity: 2, Value: 3, reporting: 4 },
          renameByName: { component_type: 'Type', component_name: 'Component', component_severity: 'Severity', Value: 'Health', reporting: 'Healthy / reporting' },
        } }],
        fieldConfig: { defaults: {}, overrides: [{
          matcher: { id: 'byName', options: 'Health' },
          properties: [
            { id: 'custom.cellOptions', value: { type: 'color-text' } },
            { id: 'mappings', value: mappings() },
          ],
        }] },
      },
    ],
  }
