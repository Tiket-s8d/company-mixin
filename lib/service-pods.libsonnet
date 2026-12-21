// The selected service is <workload>.<namespace>. Split on the last dot so
// Kubernetes selectors can use exact matches and stay inside one namespace.
function(ds, y)
  local part(name, pattern) = {
    name: name, type: 'query', datasource: ds, hide: 2, skipUrlSync: true,
    refresh: 1, multi: false, includeAll: false,
    query: 'query_result(label_set(vector(1), "qualified", "$service_name"))',
    regex: '/qualified="' + pattern + '"/',
  };
  local keys = 'namespace, pod';
  local ns = 'namespace="$pod_namespace", namespace!=""';
  // Match both old and new ReplicaSets during a rollout. A prefix match on
  // the Pod name could also select e.g. payments-worker for payments.
  local scoped(expr) = |||
    WITH (
      rs = kube_replicaset_owner{%(ns)s, owner_kind="Deployment", owner_name="$pod_workload", owner_name!=""},
      owned = label_copy(kube_pod_owner{%(ns)s, owner_kind="ReplicaSet"}, "owner_name", "replicaset")
              and on (namespace, replicaset) rs,
      members = group by (namespace, pod) (
        owned or kube_pod_owner{%(ns)s, owner_kind="StatefulSet", owner_name="$pod_workload", owner_name!=""}
      )
    )
    (%(expr)s) and on (namespace, pod) members
  ||| % { ns: ns, expr: expr };
  local phase(name) = 'group by (%s) (kube_pod_status_phase{%s, phase="%s"} == 1)' % [keys, ns, name];
  local readiness = 'max by (%s) (kube_pod_status_ready{%s, condition="true"})' % [keys, ns];
  // A Running Pod is not necessarily ready. Termination takes precedence.
  local state = |||
    group by (%(keys)s) (kube_pod_deletion_timestamp{%(ns)s} > 0) * 6
    or %(failed)s * 3
    or %(pending)s * 2
    or %(succeeded)s * 4
    or %(unknown)s * 5
    or (%(ready)s and %(running)s)
    or %(running)s * 5
  ||| % {
    keys: keys, ns: ns, ready: readiness, running: phase('Running'),
    failed: phase('Failed'), pending: phase('Pending'),
    succeeded: phase('Succeeded'), unknown: phase('Unknown'),
  };
  // Keep unscheduled Pods and Pods with no restart samples in the table.
  local current = |||
    WITH (
      states = (%(state)s),
      nodes = group by (namespace, pod, node) (kube_pod_info{%(ns)s, node!=""}),
      placed = (states * on (namespace, pod) group_left(node) nodes) or on (namespace, pod) states,
      changes15m = sum by (namespace, pod) (
        max by (namespace, pod, container) (increase(kube_pod_container_status_restarts_total{%(ns)s}[15m]))
      ),
      counts = count_values by (namespace, pod) ("restarts", changes15m)
    )
    (placed * on (namespace, pod) group_left(restarts) counts) or on (namespace, pod) placed
  ||| % { ns: ns, state: state };
  local reasons = |||
    label_set(group by (namespace, pod, container, reason) (
      kube_pod_container_status_waiting_reason{%(ns)s} == 1
    ), "state", "Waiting")
    or label_set(group by (namespace, pod, container, reason) (
      kube_pod_container_status_terminated_reason{%(ns)s, reason!="Completed"} == 1
    ), "state", "Terminated")
  ||| % { ns: ns };
  local mappings = [{
    type: 'value',
    options: {
      '0': { text: 'Not ready', color: 'red', index: 0 },
      '1': { text: 'Ready', color: 'green', index: 1 },
      '2': { text: 'Pending', color: 'orange', index: 2 },
      '3': { text: 'Failed', color: 'dark-red', index: 3 },
      '4': { text: 'Succeeded', color: 'blue', index: 4 },
      '5': { text: 'Unknown', color: 'gray', index: 5 },
      '6': { text: 'Terminating', color: 'purple', index: 6 },
    },
  }];
  local target(expr, instant) = {
    datasource: ds, refId: 'A', expr: scoped(expr),
    instant: instant, range: !instant, format: if instant then 'table' else 'time_series',
  };
  local table(id, title, x, width, expr, columns) = {
    id: id, title: title, type: 'table', datasource: ds,
    gridPos: { x: x, y: y + 10, w: width, h: 8 },
    targets: [target(expr, true)],
    transformations: [{ id: 'organize', options: {
      excludeByName: { Time: true, namespace: true, Value: !std.member([c[0] for c in columns], 'Value') },
      indexByName: { [columns[i][0]]: i for i in std.range(0, std.length(columns) - 1) },
      renameByName: { [c[0]]: c[1] for c in columns },
    } }],
  };
  {
    variables: [
      part('pod_workload', @'([^"]+)\.[^."]+'),
      part('pod_namespace', @'[^"]+\.([^."]+)'),
    ],
    panels: [
      {
        id: 13, type: 'row', title: 'Kubernetes Pods', collapsed: false, panels: [],
        gridPos: { x: 0, y: y, w: 24, h: 1 },
      },
      {
        id: 14, type: 'state-timeline', title: 'Pod health · $service_name', datasource: ds,
        description: 'Kubernetes phase and readiness for each Pod, independent of application health checks.',
        gridPos: { x: 0, y: y + 1, w: 24, h: 9 },
        targets: [target(state, false) { legendFormat: '{{pod}}' }],
        fieldConfig: { defaults: { mappings: mappings, custom: { spanNulls: false } }, overrides: [] },
        options: { mergeValues: true, showValue: 'auto', rowHeight: 0.9,
                   legend: { showLegend: true, displayMode: 'list', placement: 'bottom' } },
      },
      table(15, 'Current Pods', 0, 14, current, [
        ['pod', 'Pod'], ['Value', 'Status'], ['node', 'Node'], ['restarts', 'Restarts · 15m'],
      ]) {
        fieldConfig: { defaults: {}, overrides: [{
          matcher: { id: 'byName', options: 'Status' },
          properties: [
            { id: 'mappings', value: mappings },
            { id: 'custom.cellOptions', value: { type: 'color-text' } },
          ],
        }] },
      },
      table(16, 'Container issues · now', 14, 10, reasons, [
        ['pod', 'Pod'], ['container', 'Container'], ['state', 'State'], ['reason', 'Reason'],
      ]) {
        description: 'Currently waiting or abnormally terminated containers. Check metric availability if empty.',
      },
    ],
  }
