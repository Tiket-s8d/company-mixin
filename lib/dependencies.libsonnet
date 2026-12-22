// Classic Grafana dashboard with a Prometheus datasource backed by VictoriaMetrics.
function(healthy, serviceLabel='service_name')
  assert healthy == 0 || healthy == 1 : 'healthyValue must be 0 or 1';
  assert std.member(['service_name', 'service'], serviceLabel) : 'Expected service_name or service';
  local uid = 'company-service-dependencies';
  local tableId = 9;
  local dashboardUrl = '/d/' + uid + '/services-dependencies?';
  local context = '&${datasource:queryparam}&from=${__from}&to=${__to}';
  local ds = { type: 'prometheus', uid: '$datasource' };
  local http = (import 'service-http.libsonnet')(ds, 19);
  local client = (import 'service-http-client.libsonnet')(ds, http.nextY);
  local pods = (import 'service-pods.libsonnet')(ds, client.nextY);
  local metric = 'service_component_health_status';
  local catalog = '{__name__=~"service_component_health_status|service_up_status|service_ready_status", ' + serviceLabel + '!=""}';
  local matchServices = import 'service-matches.libsonnet';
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
  // Only service dependencies get a destination. Preserve qualified names;
  // for short names inherit the namespace from the caller, if present.
  local withService(expr) = |||
    WITH (
      route = label_join((%(expr)s), "route_key", ":", "component_type", "component_name", "%(service)s"),
      named = label_replace(route, "open_service", "$1", "route_key", "^service:([^:]+):.*$"),
      qualified = label_replace(named, "open_service", "$1.$2", "route_key", "^service:([^.:]+):.+[.]([^.]+)$")
    )
    label_del(qualified, "route_key")
  ||| % { expr: expr, service: serviceLabel };
  // Only carry the incident window and datasource. The destination has its
  // own component filters and derives its pod variables from service_name.
  local openService(field, value='__value.raw', component=null) = {
    matcher: field,
    properties: [{ id: 'links', value: [{
      title: 'Open service ${' + value + '}',
      url: dashboardUrl + 'var-service_name=${' + value + ':percentencode}' + context,
      targetBlank: true,
    }] + (if component == null then [] else [{
      // Reference the service field here too, so absent fields suppress both
      // menu items on the caller, databases and other non-service nodes.
      title: 'Find matching services · ${' + value + '}',
      url: dashboardUrl + 'viewPanel=' + tableId + '&var-service_name=${service_name:percentencode}' +
           '&var-component_type=service&var-component_name=${' + component + ':percentencode}' + context,
      targetBlank: true,
    }]) }],
  };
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
  local targets = |||
    label_replace(label_join(states, "target", ":", "component_type", "component_name"),
                  "target", "$1", "target", "^service:(.+)$")
  |||;
  local edges = components(|||
    WITH (
      links = label_copy(%(targets)s, "%(service)s", "source", "component_severity", "secondarystat"),
      ids = label_join(links, "id", "|", "source", "target", "component_severity")
    )
    label_set(ids == 2, "color", "#299c46", "mainstat", "Healthy")
    or label_set(ids == 1, "color", "#ff780a", "mainstat", "Partial")
    or label_set(ids == 0, "color", "#e02f44", "mainstat", "Unavailable")
  ||| % { service: serviceLabel, targets: targets });
  // Node Graph reads links from a separate nodes frame. Several severities
  // can share a node, and a self-reference must not duplicate the root.
  local nodes = components(|||
    WITH (
      root = group by (id) (label_copy(states, "%(service)s", "id")),
      deps = group by (id, open_service) (label_copy((%(routes)s), "target", "id"))
    )
    label_copy(root or on (id) deps, "id", "title")
  ||| % { service: serviceLabel, routes: withService(targets) });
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
    uid: uid,
    title: 'Services / Dependencies',
    schemaVersion: 39, tags: ['services', 'dependencies'], editable: true,
    time: { from: 'now-6h', to: 'now' }, refresh: '30s',
    templating: { list: [
      { type: 'datasource', name: 'datasource', label: 'Data source', query: 'prometheus' },
      variable('service_name', 'Service', catalog, false, serviceLabel),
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
        description: 'Click a service to open it by name or find matching services. Green means all instances are healthy, orange means some, red means none. Gaps indicate missing data.',
        datasource: ds, gridPos: position(0, 6, 24, 13),
        targets: [
          history('A', up, 'Service Up'),
          history('B', ready, 'Service Ready'),
          history('C', components(withService('states')), '{{component_severity}} · {{component_type}} / {{component_name}}'),
        ],
        fieldConfig: {
          defaults: { mappings: mappings(), custom: { spanNulls: false } },
          overrides: [openService({ id: 'byRegexp', options: '^.* · service / .+$' }, '__field.labels.open_service', '__field.labels.component_name')],
        },
        options: {
          mergeValues: true, showValue: 'auto', rowHeight: 0.9,
          legend: { showLegend: true, displayMode: 'list', placement: 'bottom' },
          tooltip: { mode: 'multi', sort: 'none' },
        },
      },
    ] + http.panels + client.panels + pods.panels + [
      row(6, 'Dependency map', pods.nextY),
      panel(7, 'nodeGraph', 'Direct dependencies · $service_name', position(0, pods.nextY + 1, 24, 13), edges) {
        description: 'Click a service node to open it by name or find matching services. Hover over a link for severity. Green means healthy, orange partial, red unavailable.',
        targets+: [{ datasource: ds, refId: 'nodes', expr: nodes, instant: true, range: false, format: 'table' }],
        transformations: [
          // The Prometheus table may fill missing labels with ''. Leave the
          // link field undefined on these rows so Grafana omits the menu item.
          { id: 'extractFields', options: { source: 'open_service', format: 'regexp', regExp: '/^(?<destination>.+)$/' } },
          // Avoid displaying the grouping value (1) inside every node.
          { id: 'filterFieldsByName', options: { exclude: { pattern: '^Value.*$' } } },
        ],
        fieldConfig: { defaults: {}, overrides: [openService({ id: 'byName', options: 'destination' }, component='__data.fields["id"]')] },
        options: {},
      },
      row(8, 'Current status', pods.nextY + 14),
      panel(tableId, 'table', 'Components', position(0, pods.nextY + 15, 24, 10), matchServices(details, serviceLabel, catalog, keys)) {
        description: 'Each matching service gets a separate link. Health and Healthy / reporting describe the same dependency check on the caller for all its matches. A blank link means no candidate was found.',
        transformations: [{ id: 'organize', options: {
          excludeByName: { Time: true, ok: true, total: true, [serviceLabel]: true },
          indexByName: { component_type: 0, component_name: 1, component_severity: 2, Value: 3, reporting: 4, open_service: 5 },
          renameByName: { component_type: 'Type', component_name: 'Component', component_severity: 'Severity', Value: 'Health', reporting: 'Healthy / reporting', open_service: 'Service dashboard' },
        } }],
        fieldConfig: { defaults: {}, overrides: [{
          matcher: { id: 'byName', options: 'Health' },
          properties: [
            { id: 'custom.cellOptions', value: { type: 'color-text' } },
            { id: 'mappings', value: mappings() },
          ],
        }, openService({ id: 'byName', options: 'Service dashboard' }) {
          properties+: [{ id: 'noValue', value: '' }],
        }] },
      },
    ],
  }
