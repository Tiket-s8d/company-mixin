// Keep expected results independent of the generated alert expression.
local cases = [
  { cluster: 'east', namespace: 'shop', owners: ['checkout'], expected: 'checkout' },
  { cluster: 'east', namespace: 'orders', owners: ['shipping'], expected: 'shipping' },
  { cluster: 'west', namespace: 'shop', owners: ['catalog'], expected: 'catalog' },
  { cluster: 'east', namespace: 'missing', owners: [], expected: 'unassigned' },
  { cluster: 'east', namespace: 'ambiguous', owners: ['one', 'two'], expected: 'unassigned' },
  { cluster: 'east', namespace: 'healthy', owners: ['checkout'], expected: null },
];

// Reuse the Pod name to catch accidental joins across namespaces or clusters.
local key(c) = 'cluster="%s",namespace="%s",pod="api-0"' % [c.cluster, c.namespace];
local counters = [
  {
    series: 'container_oom_events_total{%s,container="app"}' % key(c),
    values: if c.expected == null then '0x12' else '0x3 1x8',
  }
  for c in cases
];
local owners = [
  {
    series: 'kube_pod_labels{%s,label_owner="%s"}' % [key(c), owner],
    values: '1x12',
  }
  for c in cases
  for owner in c.owners
];
local firing = [
  {
    exp_labels: {
      cluster: c.cluster,
      namespace: c.namespace,
      pod: 'api-0',
      container: 'app',
      team: c.expected,
      severity: 'critical',
    },
    exp_annotations: { summary: 'Container OOMKilled' },
  }
  for c in cases
  if c.expected != null
];
local check(time, expected) = {
  eval_time: time,
  groupname: 'company-kubernetes-apps',
  alertname: 'KubeContainerOOMKilled',
  exp_alerts: expected,
};

{
  rule_files: ['rules.yaml', 'recording-rules.yaml'],
  evaluation_interval: '1m',
  tests: [{
    interval: '1m',
    input_series: counters + owners,
    alert_rule_test: [
      check('2m', []),
      check('6m', firing),
      check('12m', []),
    ],
  }, import 'scenarios.libsonnet'],
}
