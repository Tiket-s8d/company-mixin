local active = '1x18 0x3';
local series(metric, pod, extra={}, values=active, namespace='shop') =
  local labels = { pod: pod, namespace: namespace, job: 'kube-state-metrics' } + extra;
  {
    series: metric + '{' + std.join(',', [k + '=' + std.manifestJson(labels[k]) for k in std.objectFields(labels)]) + '}',
    values: values,
  };
local phase(pod, state, values=active, extra={}) = series('kube_pod_status_phase', pod, { phase: state } + extra, values);
local reason(pod, why, values=active) = series('kube_pod_status_reason', pod, { reason: why }, values);
local owner(pod, kind='ReplicaSet') = series('kube_pod_owner', pod, { owner_kind: kind }, '1x22');
local deleting(pod, values=active) = series('kube_pod_deletion_timestamp', pod, values=values);
local check(name, time, alerts=[]) = {
  groupname: 'company-kubernetes-apps', alertname: name, eval_time: time, exp_alerts: alerts,
};
local incident(pod, summary, action, team='unassigned', extra={}) = {
  exp_labels: { namespace: 'shop', pod: pod, severity: 'warning', team: team } + extra,
  exp_annotations: {
    summary: 'Pod shop/' + pod + ' ' + summary,
    description: action,
    dashboard_url: '/d/6581e46e4e5c7ba40a07646395ef7b23/kubernetes-compute-resources-pod?var-namespace=shop&var-pod=' + pod,
  },
};
local unknown(pod) = incident(pod, 'has an unknown status.',
                              'Check node readiness and connectivity between the kubelet and the API server.');
local unscheduled(pod) = incident(pod, 'cannot be scheduled.',
                                  'Check scheduler events, resource requests, node affinity and taints.');
local names = ['KubePodUnschedulable', 'KubePodPending', 'KubePodUnknown', 'KubePodStuckTerminating',
               'KubePodFailed', 'KubePodEvicted'];
// A single alert cannot rely on another rule covering the specific reason.
local single(name) =
  local c = (import '../defaults.libsonnet') { alerts: { [name]: {} } };
  (import '../lib/pod-alerts.libsonnet')(c, 'pod-test');
local standalone(name) = [r.expr for r in single(name).rules if r.alert == name][0];
assert single('KubePodNotReady').filterNotReady('upstream') == 'upstream';
local sample(pod, uid='') = {
  labels: '{namespace="shop",pod="' + pod + '"' + (if uid == '' then '' else ',uid="' + uid + '"') + '}',
  value: 1,
};
{
  interval: '1m',
  input_series: [
    phase('starting', 'Pending', '1x3 0x18'),
    phase('pending', 'Pending', extra={ uid: 'p1', instance: 'ksm-a' }),
    phase('pending', 'Pending', extra={ uid: 'p1', instance: 'ksm-b' }),
    owner('pending'),
    series('kube_pod_labels', 'pending', { label_owner: 'payments' }),
    series('kube_pod_labels', 'pending', { label_owner: 'ops' }, namespace='other'),
    series('kube_pod_status_unschedulable', 'pending', namespace='other', values='0x22'),
    // A new UID must not inherit the old Pod's time in Pending.
    phase('recreated', 'Pending', '1x6 0x15', { uid: 'old' }),
    phase('recreated', 'Pending', '0x6 1x6 0x8', { uid: 'new' }),
    phase('blocked', 'Pending'),
    series('kube_pod_status_unschedulable', 'blocked'),
    phase('no-node', 'Pending'),
    series('kube_pod_status_scheduled', 'no-node', { condition: 'false' }),
    phase('gated', 'Pending'),
    series('kube_pod_status_unschedulable', 'gated'),
    reason('gated', 'SchedulingGated'),
    phase('image', 'Pending'),
    series('kube_pod_container_status_waiting_reason', 'image', { reason: 'ImagePullBackOff', container: 'app' }),
    phase('lost', 'Unknown'),
    owner('lost'),
    deleting('lost-node'),
    reason('lost-node', 'NodeLost'),
    deleting('stuck'),
    reason('stuck', 'NodeLost', '0x22'),
    deleting('graceful', '9999999999x22'),
    deleting('normal', '1x4 0x17'),
    phase('failure', 'Failed'),
    reason('failure', 'Evicted', '0x22'),
    phase('eviction', 'Failed'),
    reason('eviction', 'Evicted'),
    owner('job-retry', 'Job'),
    phase('job-retry', 'Failed'),
    owner('job-done', 'Job'),
    phase('job-done', 'Succeeded'),
    phase('healthy', 'Running'),
    phase('healthy', 'Failed', '0x22'),
    phase('healthy', 'Unknown', '0x22'),
    phase('healthy', 'Pending', '0x22'),
    phase('wrong-target', 'Failed', extra={ job: 'another-exporter' }),
  ],
  metricsql_expr_test: [
    {
      expr: standalone('KubePodPending'), eval_time: '16m',
      exp_samples: [sample('pending', 'p1'), sample('blocked'), sample('no-node'), sample('image')],
    },
    {
      expr: standalone('KubePodFailed'), eval_time: '2m',
      exp_samples: [sample('failure'), sample('eviction')],
    },
  ],
  alert_rule_test: [
    check('KubePodFailed', '0m'),
    check('KubePodFailed', '2m', [
      incident('failure', 'has failed.',
               'Inspect termination reasons and exit codes. Check that the controller created a replacement.'),
    ]),
    check('KubePodEvicted', '0m'),
    check('KubePodEvicted', '2m', [
      incident('eviction', 'was evicted.', 'Inspect Pod events and check the node for memory, disk or PID pressure.'),
    ]),
    check('KubePodUnschedulable', '4m'),
    check('KubePodUnschedulable', '6m', [unscheduled('blocked'), unscheduled('no-node')]),
    check('KubePodPending', '9m'),
    check('KubePodPending', '12m', [
      incident('pending', 'is stuck in Pending.', 'Check Pod events, volume mounts, networking and init containers.',
               team='payments', extra={ uid: 'p1' }),
    ]),
    check('KubePodUnknown', '4m'),
    check('KubePodUnknown', '6m', [unknown('lost'), unknown('lost-node')]),
    check('KubePodStuckTerminating', '14m'),
    check('KubePodStuckTerminating', '17m', [
      incident('stuck', 'is stuck terminating.', 'Check finalizers, volume detach events and kubelet availability.'),
    ]),
    check('KubePodNotReady', '17m'),
  ] + [check(name, '21m') for name in names],
}
