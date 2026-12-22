local group = 'company-kubernetes-apps';
local series(metric, labels, values='1x20') = {
  series: metric + '{' + std.join(',', [k + '=' + std.manifestJson(labels[k]) for k in std.objectFields(labels)]) + '}',
  values: values,
};
local gauge(metric, service, instance, values='1x20') =
  series(metric, { service_name: service, instance: instance }, values);
local expect(alert, time, alerts=[]) = {
  groupname: group, alertname: alert, eval_time: time, exp_alerts: alerts,
};
local incident(service, team, severity, summary, description, labels={}) = {
  exp_labels: labels + { service_name: service, team: team, severity: severity },
  exp_annotations: {
    summary: summary, description: description,
    dashboard_url: '/d/company-service-dependencies/services-dependencies?var-service_name=' + service,
  },
};
local missing(service, team, metric) =
  incident(service, team, 'warning', service + ' stopped reporting ' + metric,
           'The workload still requests replicas. Check the exporter and scrape targets.', { missing_metric: metric });
local up = 'service_up_status';
local ready = 'service_ready_status';
local down = '0x13 1x6';
local gap = '1x2 _x14 1x3';
local ns = { namespace: 'shop' };
local pod = ns + { pod: 'checkout-a-0' };
local db = { component_type: 'database', component_name: 'orders', component_severity: 'major' };
local api = { component_type: 'service', component_name: 'orders', component_severity: 'minor' };
local partial = api + { component_name: 'MessaginService', component_severity: 'major' };
local component(labels, replica, values, service='checkout.shop') =
  series('service_component_health_status', labels + { service_name: service, instance: replica }, values);
local names = ['ServiceDown', 'ServiceNotReady', 'ServicePartiallyReady', 'ServiceMetricsMissing',
               'ServiceMajorDependencyDown', 'ServiceMinorDependencyDown', 'ServiceDependencyDegraded'];
// Exercise an alternate deployment without changing the default rule group.
local defaults = import '../defaults.libsonnet';
local alternate = defaults {
  serviceLabel: 'service', healthyValue: 0, ownerLabel: 'label_squad',
  grafanaUrl: 'https://grafana.example.org/ops/', serviceMetricsLookback: '10m',
  alerts: { [n]: defaults.alerts[n] for n in names },
};
local rules = (import '../lib/alerts.libsonnet')({ prometheusAlerts: { groups: [] } }, alternate);
local rule(name) = [r for r in rules if r.alert == name][0];
assert rule('ServiceDown').annotations.dashboard_url ==
       'https://grafana.example.org/ops/d/company-service-dependencies/services-dependencies?var-service_name={{ $labels.service | queryEscape }}';
local check(name, results, time='7m') = {
  expr: rule(name).expr, eval_time: time, exp_samples: results,
};
{
  interval: '1m',
  input_series: [
    // Deployment with ownership only on its Pod. A same-named deployment in
    // another namespace must not affect routing or mask this outage.
    series('kube_pod_labels', pod + { label_owner: 'payments' }),
    series('kube_pod_owner', pod + { owner_kind: 'ReplicaSet', owner_name: 'checkout-a' }),
    series('kube_replicaset_owner', ns + { replicaset: 'checkout-a', owner_kind: 'Deployment', owner_name: 'checkout' }),
    series('kube_deployment_labels', { deployment: 'checkout', namespace: 'other', label_owner: 'other' }),
    series('kube_statefulset_labels', ns + { statefulset: 'cache', label_owner: 'platform' }),
    gauge(up, 'checkout.shop', 'a', down),
    gauge(up, 'checkout.shop', 'b', down),
    gauge(up, 'checkout.shop', 'bad', '9x20'),
    gauge(up, 'checkout.other', 'a'),
    gauge(up, 'cache.shop', 'a'),
    gauge(up, 'cache.shop', 'b', down),
    gauge(ready, 'checkout.shop', 'a', down),
    gauge(ready, 'cache.shop', 'a'),
    gauge(ready, 'cache.shop', 'b', down),
    gauge(ready, 'cache.shop', 'c', '9x3 1x16'),
    gauge(ready, 'invalid.shop', 'a', '7x20'),
    gauge(up, '', 'a', down),
    component(db, 'a', down),
    component(db, 'b', down),
    component(db, 'a', '1x20', 'checkout.other'),
    component(api, 'a', down),
    component(partial, 'a', down),
    component(partial, 'b', '1x20'),
    // Only an active workload with historical samples is expected to report.
    series('kube_deployment_spec_replicas', ns + { deployment: 'portal' }),
    series('kube_deployment_labels', ns + { deployment: 'portal', label_owner: 'web' }),
    series('kube_statefulset_replicas', ns + { statefulset: 'store' }),
    series('kube_deployment_spec_replicas', ns + { deployment: 'disabled' }, '0x20'),
    series('kube_deployment_spec_replicas', ns + { deployment: 'never-instrumented' }),
    gauge(up, 'portal.shop', 'a', gap),
    gauge(ready, 'portal.shop', 'a'),
    gauge(ready, 'store.shop', 'a', gap),
    gauge(up, 'disabled.shop', 'a', gap),
    gauge(up, 'removed.shop', 'a', gap),
    series(up, { service: 'worker.shop' }),
    series(up, { service: 'worker.other' }, '0x20'),
    series(ready, { service: 'worker.shop' }, gap),
    series('kube_statefulset_replicas', ns + { statefulset: 'worker' }),
    series('kube_statefulset_labels', ns + { statefulset: 'worker', label_squad: 'batch' }),
    series('kube_pod_owner', ns + { pod: 'worker-0', owner_kind: 'StatefulSet', owner_name: 'worker' }),
    series('kube_pod_labels', ns + { pod: 'worker-0', label_squad: 'another-team' }),
    series('service_component_health_status', api + { service: 'worker.shop' }),
  ],
  metricsql_expr_test: [
    check('ServiceDown', [{ labels: '{service="worker.shop",team="unassigned"}', value: 1 }]),
    check('ServiceMinorDependencyDown', [{
      labels: '{service="worker.shop",team="unassigned",component_type="service",component_name="orders",component_severity="minor"}',
      value: 1,
    }]),
    check('ServiceMetricsMissing', [{
      labels: '{service="worker.shop",team="unassigned",missing_metric="service_ready_status"}', value: 1,
    }], '10m'),
    check('ServiceMetricsMissing', [], '15m'),
  ],
  alert_rule_test: [
    expect('ServiceDown', '1m'),
    expect('ServiceDown', '3m', [
      incident('checkout.shop', 'payments', 'critical', 'checkout.shop is down', '0/2 reporting instances are up.'),
    ]),
    expect('ServiceNotReady', '2m'),
    expect('ServiceNotReady', '4m', [
      incident('checkout.shop', 'payments', 'critical', 'checkout.shop is not ready', '0/1 reporting instances are ready.'),
    ]),
    expect('ServicePartiallyReady', '4m'),
    expect('ServicePartiallyReady', '6m', [
      incident('cache.shop', 'platform', 'warning', 'cache.shop is partially ready', '66.7% of reporting instances are ready.'),
    ]),
    expect('ServiceMajorDependencyDown', '2m'),
    expect('ServiceMajorDependencyDown', '4m', [
      incident('checkout.shop', 'payments', 'critical', 'checkout.shop cannot reach database orders',
               '0/2 reporting instances pass the major dependency check.', db),
    ]),
    expect('ServiceMinorDependencyDown', '9m'),
    expect('ServiceMinorDependencyDown', '11m', [
      incident('checkout.shop', 'payments', 'warning', 'checkout.shop cannot reach service orders',
               '0/1 reporting instances pass the minor dependency check.', api),
    ]),
    expect('ServiceDependencyDegraded', '4m'),
    expect('ServiceDependencyDegraded', '6m', [
      incident('checkout.shop', 'payments', 'warning', 'checkout.shop has degraded access to service MessaginService',
               '50.0% of reporting instances pass the dependency check.', partial),
    ]),
    expect('ServiceMetricsMissing', '6m'),
    expect('ServiceMetricsMissing', '15m', [
      missing('portal.shop', 'web', up),
      missing('store.shop', 'unassigned', ready),
    ]),
  ] + [expect(name, '20m') for name in names],
}
