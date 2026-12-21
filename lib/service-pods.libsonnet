// The selected service is <workload>.<namespace>. Split on the last dot so
// Kubernetes selectors can use exact matches and stay inside one namespace.
function(ds, y)
  local part(name, pattern) = {
    name: name, type: 'query', datasource: ds, hide: 2, skipUrlSync: true,
    refresh: 1, multi: false, includeAll: false,
    query: 'query_result(label_set(vector(1), "qualified", "$service_name"))',
    regex: '/qualified="' + pattern + '"/',
  };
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
  // Drop the Pod cgroup and pause container. Apply rate/increase before
  // deduplicating multiple scrapes of the same counter.
  local containers = ns + ', container!="", container!="POD"';
  local perContainer(expr) = 'max by (namespace, pod, container) (%s)' % expr;
  local perPod(expr) = 'sum by (namespace, pod) (%s)' % expr;
  local counter(name, fn='rate') = '%s(%s{%s}[5m])' % [fn, name, containers];
  // Prefer the total when a container also has per-CPU series.
  local cpu = |||
    WITH (
      cores = max by (namespace, pod, container, cpu) (%s)
    )
    max by (namespace, pod, container) (label_match(cores, "cpu", "^(total|)$"))
    or sum by (namespace, pod, container) (cores)
  ||| % counter('container_cpu_usage_seconds_total');
  local ram = perContainer('container_memory_working_set_bytes{%s}' % containers);
  local relativeToLimit(usage, resource) =
    local limit = perContainer('kube_pod_container_resource_limits{%s, resource="%s"}' % [containers, resource]);
    '(%s) / (%s > 0)' % [usage, limit];
  local throttling = '%s / (%s > 0)' % [
    perContainer(counter('container_cpu_cfs_throttled_periods_total')),
    perContainer(counter('container_cpu_cfs_periods_total')),
  ];
  local oom = perPod(perContainer(counter('container_oom_events_total', 'increase')));
  // Keep unscheduled Pods and Pods with no restart samples in the table.
  local current = |||
    WITH (
      nodes = group by (namespace, pod, node) (kube_pod_info{%(ns)s, node!=""}),
      placed = nodes or on (namespace, pod) members,
      changes15m = sum by (namespace, pod) (
        max by (namespace, pod, container) (increase(kube_pod_container_status_restarts_total{%(ns)s}[15m]))
      ),
      counts = count_values by (namespace, pod) ("restarts", changes15m)
    )
    (placed * on (namespace, pod) group_left(restarts) counts) or on (namespace, pod) placed
  ||| % { ns: ns };
  local reasons = |||
    label_set(group by (namespace, pod, container, reason) (
      kube_pod_container_status_waiting_reason{%(ns)s} == 1
    ), "state", "Waiting")
    or label_set(group by (namespace, pod, container, reason) (
      kube_pod_container_status_terminated_reason{%(ns)s, reason!="Completed"} == 1
    ), "state", "Terminated")
  ||| % { ns: ns };
  local target(expr, instant) = {
    datasource: ds, refId: 'A', expr: scoped(expr),
    instant: instant, range: !instant, format: if instant then 'table' else 'time_series',
  };
  local chart(id, title, col, line, expr, unit, description) = {
    id: id, title: title, type: 'timeseries', datasource: ds, description: description,
    gridPos: { x: col * 8, y: y + 1 + 8 * line, w: 8, h: 8 },
    targets: [target(expr, false) {
      legendFormat: if unit == 'percentunit' then '{{pod}} / {{container}}' else '{{pod}}',
    }],
    fieldConfig: {
      defaults: {
        unit: unit, min: 0, color: { mode: 'palette-classic' },
        custom: {
          drawStyle: 'line', fillOpacity: 8, lineWidth: 2, showPoints: 'never', spanNulls: false,
        } + (if unit == 'percentunit' then { axisSoftMax: 1 } else {}),
      },
      overrides: [],
    },
    options: {
      legend: { showLegend: true, displayMode: 'table', placement: 'bottom', calcs: ['lastNotNull', 'max'] },
      tooltip: { mode: 'multi', sort: 'desc' },
    },
  };
  local table(id, title, x, width, expr, columns) = {
    id: id, title: title, type: 'table', datasource: ds,
    gridPos: { x: x, y: y + 17, w: width, h: 8 },
    targets: [target(expr, true)],
    transformations: [{ id: 'organize', options: {
      excludeByName: { Time: true, namespace: true, Value: true },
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
      chart(14, 'CPU usage · cores', 0, 0, perPod(cpu), 'cores',
            'Average CPU cores used by each Pod over the last 5 minutes.'),
      chart(17, 'CPU usage / limit', 1, 0, relativeToLimit(cpu, 'cpu'), 'percentunit',
            'Five-minute CPU usage per container relative to its configured CPU limit. Containers without a positive limit are omitted.'),
      chart(18, 'CPU throttling', 2, 0, throttling, 'percentunit',
            'Share of CFS periods with throttling per container over the last 5 minutes.'),
      chart(19, 'RAM · working set', 0, 1, perPod(ram), 'bytes',
            'Total container memory working set per Pod.'),
      chart(20, 'RAM usage / limit', 1, 1, relativeToLimit(ram, 'memory'), 'percentunit',
            'Working set per container relative to its configured memory limit. Containers without a positive limit are omitted.'),
      chart(21, 'OOM events · 5m', 2, 1, oom, 'short',
            'Increase in the cAdvisor OOM event counter per Pod over 5 minutes. A missing counter leaves a gap.'),
      table(15, 'Pods & restarts', 0, 12, current, [
        ['pod', 'Pod'], ['node', 'Node'], ['restarts', 'Restarts · 15m'],
      ]),
      table(16, 'Container issues · now', 12, 12, reasons, [
        ['pod', 'Pod'], ['container', 'Container'], ['state', 'State'], ['reason', 'Reason'],
      ]) {
        description: 'Currently waiting or abnormally terminated containers. Check metric availability if empty.',
      },
    ],
    nextY: std.foldl(std.max, [p.gridPos.y + p.gridPos.h for p in self.panels], y),
  }
