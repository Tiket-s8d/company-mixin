// Keep expected results independent of the generated alert expression.
local cases = [
  { namespace: 'shop', owners: ['checkout'], expected: 'checkout' },
  { namespace: 'orders', owners: ['shipping'], expected: 'shipping' },
  { namespace: 'mixed', owners: ['catalog'], expected: 'catalog' },
  { namespace: 'missing', owners: [], expected: 'unassigned' },
  { namespace: 'ambiguous', owners: ['one', 'two'], expected: 'unassigned' },
  { namespace: 'healthy', owners: ['checkout'], expected: null },
];

// Reuse the Pod name to catch accidental joins across namespaces.
local key(c) = 'namespace="%s",pod="api-0"' % c.namespace;
local counters = [
  {
    series: 'container_oom_events_total{%s,container="app"}' % (key(c) + (if c.namespace == 'mixed' then ',cluster="east"' else '')),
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
  tests: [
    {
      interval: '1m',
      input_series: counters + owners,
      alert_rule_test: [
        check('2m', []),
        check('6m', firing),
        check('12m', []),
      ],
    },
    import 'scenarios.libsonnet',
    import 'pod-alerts.libsonnet',
    import 'service-alerts.libsonnet',
    import 'dependencies.libsonnet',
    import 'service-pods.libsonnet',
    import 'service-http.libsonnet',
    import 'service-http-client.libsonnet',
    import 'middleware.libsonnet',
  ],
}
