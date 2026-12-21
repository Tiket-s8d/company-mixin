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
local phase(p, state, values='1x5') = series('kube_pod_status_phase', p + { phase: state }, values);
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
assert target(14).range && target(15).instant && target(16).instant;
{
  interval: '1m',
  input_series: [
    rs('api-abc', 'api'), rs('api-def', 'api'), rs('api-worker-xyz', 'api-worker'),
    rs('api-abc', 'api', 'other'),
    owned(old, 'api-abc'), owned(new, 'api-def'), owned(side, 'api-worker-xyz'),
    owned(other, 'api-abc'), owned(db, 'db', 'StatefulSet'),
    phase(old, 'Running'),
    phase(new, 'Pending', '1 1 0 0 0 0'),
    phase(new, 'Running', '0 0 1 1 1 1'),
    phase(side, 'Failed'), phase(other, 'Failed'),
    phase(db, 'Unknown', '1 0 0 0 0 0'),
    phase(db, 'Running', '0 1 1 0 0 0'),
    phase(db, 'Failed', '0 0 0 1 1 1'),
    series('kube_pod_status_ready', old + { condition: 'true' }),
    series('kube_pod_status_ready', new + { condition: 'true' }, '0 0 0 0 1 1'),
    series('kube_pod_deletion_timestamp', old, '0 0 0 0 123 123'),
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
    check(query(14), [sample(old, 1), sample(new, 2)], '1m'),
    check(query(14), [sample(old, 1), sample(new, 0)]),
    check(query(14), [sample(old, 6), sample(new, 1)], '4m'),
    check(query(14, 'db'), [sample(db, 5)], '0m'),
    check(query(14, 'db'), [sample(db, 5)], '1m'),
    check(query(14, 'db'), [sample(db, 3)]),
    check(query(14, 'api', 'other'), [sample(other, 3)]),
    check(query(14, 'missing'), []),
    check(query(15), [sample(old, 1, { node: 'node-a' }), sample(new, 2)], '1m'),
    check(query(15), [sample(old, 1, { node: 'node-a' }), sample(new, 0, { node: 'node-b', restarts: '3' })]),
    check(query(16), [sample(container, 1, { reason: 'CrashLoopBackOff', state: 'Waiting' })]),
    check(query(16), [], '4m'),
    check(query(16, 'db'), [sample(db, 1, { container: 'db', reason: 'OOMKilled', state: 'Terminated' })]),
  ],
}
