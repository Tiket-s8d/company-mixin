// Exercise the generated panel queries, including both ReplicaSets of a rollout.
local board = (import '../lib/dependencies.libsonnet')(1);
local target(id) = [p for p in board.panels if p.id == id][0].targets[0];
local variables = [v for v in board.templating.list if std.startsWith(v.name, 'pod_')];
assert [v.name for v in variables] == ['pod_workload', 'pod_namespace'];
assert std.all([v.hide == 2 && v.skipUrlSync && v.query == 'query_result(label_set(vector(1), "qualified", "$service_name"))' for v in variables]);
local query(id, workload='api', namespace='shop') =
  std.strReplace(std.strReplace(target(id).expr, '$pod_workload', workload), '$pod_namespace', namespace);
local series(metric, labels, values='1x5') = {
  series: metric + '{' + std.join(',', [k + '=' + std.manifestJson(labels[k]) for k in std.objectFields(labels)]) + '}',
  values: values,
};
local pod(name, ns='shop') = { namespace: ns, pod: name };
local rs(name, owner, ns='shop') =
  series('kube_replicaset_owner', { namespace: ns, replicaset: name, owner_kind: 'Deployment', owner_name: owner });
local owned(p, name, kind='ReplicaSet') =
  series('kube_pod_owner', p + { owner_kind: kind, owner_name: name });
local sample(p, value, extra={}) = {
  labels: series('', p + extra).series, value: value,
};
local check(expr, samples, time='3m') = { expr: expr, eval_time: time, exp_samples: samples };
local old = pod('api-abc-1');
local new = pod('api-def-2');
local side = pod('api-worker-xyz-3');
local other = pod('api-abc-1', 'other');
local db = pod('db-0');
local container = new + { container: 'app' };
local sidecar = new + { container: 'sidecar' };
local first = old + { container: 'app' };
local cpu = 'container_cpu_usage_seconds_total';
local ram = 'container_memory_working_set_bytes';
local limit = 'kube_pod_container_resource_limits';
local charts = [p for p in board.panels if std.member([14, 17, 18, 19, 20, 21], p.id)];
assert std.length([p for p in board.panels if p.type == 'state-timeline']) == 1;
assert std.length(charts) == 6 && std.all([p.type == 'timeseries' && target(p.id).range for p in charts]);
assert target(15).instant && target(16).instant;
{
  interval: '1m',
  input_series: [
    rs('api-abc', 'api'), rs('api-def', 'api'), rs('api-worker-xyz', 'api-worker'),
    rs('api-abc', 'api', 'other'),
    owned(old, 'api-abc'), owned(new, 'api-def'), owned(side, 'api-worker-xyz'),
    owned(other, 'api-abc'), owned(db, 'db', 'StatefulSet'),
    // One-minute samples. CPU rates are in cores, summed over CPUs and containers.
    series(cpu, first, '0+60x5'),
    series(cpu, first + { cpu: 'total' }, '0+60x5'),
    series(cpu, first + { cpu: 'cpu00' }, '0+60x5'),
    series(cpu, container + { cpu: 'cpu00' }, '0+15x5'),
    series(cpu, container + { cpu: 'cpu01' }, '0+15x5'),
    series(cpu, container + { cpu: 'cpu00', instance: 'duplicate' }, '0+15x5'),
    series(cpu, sidecar, '0+15x5'),
    series(cpu, new + { container: 'POD' }, '0+90x5'),
    series(cpu, new + { container: '' }, '0+90x5'),
    series(cpu, side + { container: 'app' }, '0+120x5'),
    series(cpu, other + { container: 'app' }, '0+180x5'),
    series(cpu, db + { container: 'db' }, '0+240x5'),
    series(ram, container, '134217728x5'),
    series(ram, container + { instance: 'duplicate' }, '134217728x5'),
    series(ram, sidecar, '67108864x5'),
    series(ram, new + { container: 'POD' }, '1024x5'),
    series(ram, first, '268435456x5'),
    // Zero limits and missing limits must not produce a ratio.
    series(limit, container + { resource: 'cpu' }, '2x5'),
    series(limit, sidecar + { resource: 'cpu' }, '0x5'),
    series(limit, container + { resource: 'memory' }, '268435456x5'),
    series(limit, first + { resource: 'memory' }, '0x5'),
    series('container_cpu_cfs_periods_total', container, '0+600x5'),
    series('container_cpu_cfs_throttled_periods_total', container, '0+60x5'),
    series('container_cpu_cfs_periods_total', sidecar, '0x5'),
    series('container_cpu_cfs_throttled_periods_total', sidecar, '0x5'),
    series('container_oom_events_total', container, '0 0 1 2 2 2'),
    series('container_oom_events_total', sidecar, '0 0 0 1 1 1'),
    series('kube_pod_info', old + { node: 'node-a' }),
    series('kube_pod_info', new + { node: 'node-b' }, '_ _ 1 1 1 1'),
    series('kube_pod_container_status_restarts_total', container, '_ _ 0 2 2 2'),
    series('kube_pod_container_status_restarts_total', container + { instance: 'duplicate' }, '_ _ 0 2 2 2'),
    series('kube_pod_container_status_restarts_total', new + { container: 'sidecar' }, '_ _ 0 1 1 1'),
    series('kube_pod_container_status_waiting_reason', container + { reason: 'CrashLoopBackOff' }, '0 0 0 1 0 0'),
    series('kube_pod_container_status_waiting_reason', side + { container: 'app', reason: 'ImagePullBackOff' }),
    series('kube_pod_container_status_terminated_reason', old + { container: 'init', reason: 'Completed' }),
    series('kube_pod_container_status_terminated_reason', db + { container: 'db', reason: 'OOMKilled' }),
  ],
  metricsql_expr_test: [
    check('label_set(vector(1), "qualified", "api.shop")', [sample({}, 1, { qualified: 'api.shop' })]),
    check(query(14), [sample(old, 1), sample(new, 0.75)]),
    check(query(14, 'db'), [sample(db, 4)]),
    check(query(14, 'api', 'other'), [sample(other, 3)]),
    check(query(14, 'missing'), []),
    check(query(17), [sample(container, 0.25)]),
    check(query(18), [sample(container, 0.1)]),
    check(query(19), [sample(old, 268435456), sample(new, 201326592)]),
    check(query(20), [sample(container, 0.5)]),
    check(query(21), [sample(new, 3)]),
    check(query(15), [sample(old, 1, { node: 'node-a' }), sample(new, 1)], '1m'),
    check(query(15), [sample(old, 1, { node: 'node-a' }), sample(new, 1, { node: 'node-b', restarts: '3' })]),
    check(query(16), [sample(container, 1, { reason: 'CrashLoopBackOff', state: 'Waiting' })]),
    check(query(16), [], '4m'),
    check(query(16, 'db'), [sample(db, 1, { container: 'db', reason: 'OOMKilled', state: 'Terminated' })]),
  ],
}
