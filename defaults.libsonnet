local rule(scope, severity, duration) = { scope: scope, severity: severity, 'for': duration };
{
  namespace: 'monitoring',
  // Metadata for VMAlert.spec.ruleSelector, not labels on firing alerts.
  ruleLabels: {},
  ownerLabel: 'label_owner',
  restartThreshold: 5,
  healthyValue: 1,
  serviceLabel: 'service_name',
  grafanaUrl: '',
  serviceMetricsLookback: '24h',
  upstream: {
    kubeStateMetricsSelector: 'job="kube-state-metrics"',
    cadvisorSelector: 'job="kubelet", metrics_path="/metrics/cadvisor"',
    showMultiCluster: false,
  },
  alerts: {
    KubePodCrashLooping: rule('pod', 'critical', '5m'),
    KubePodNotReady: rule('pod', 'warning', '15m'),
    KubePodPending: rule('pod', 'warning', '10m'),
    KubePodUnschedulable: rule('pod', 'warning', '5m'),
    KubePodUnknown: rule('pod', 'warning', '5m'),
    KubePodFailed: rule('pod', 'warning', '1m'),
    KubePodEvicted: rule('pod', 'warning', '1m'),
    KubePodStuckTerminating: rule('pod', 'warning', '15m'),
    KubeContainerWaiting: rule('pod', 'warning', '1h'),
    KubeDeploymentReplicasMismatch: rule('deployment', 'warning', '15m'),
    KubeDeploymentRolloutStuck: rule('deployment', 'warning', '15m'),

    KubeContainerOOMKilled: rule('pod', 'critical', '0m'),
    KubeContainerFrequentRestarts: rule('pod', 'warning', '1m'),
    KubeContainerImagePullFailed: rule('pod', 'warning', '5m'),

    ServiceDown: rule('service', 'critical', '2m'),
    ServiceNotReady: rule('service', 'critical', '3m'),
    ServicePartiallyReady: rule('service', 'warning', '5m'),
    ServiceMetricsMissing: rule('service', 'warning', '5m'),
    ServiceMajorDependencyDown: rule('service', 'critical', '3m'),
    ServiceMinorDependencyDown: rule('service', 'warning', '10m'),
    ServiceDependencyDegraded: rule('service', 'warning', '5m'),
  },
  dashboards: [
    'service-dependencies.json',
    'k8s-resources-namespace.json',
    'k8s-resources-workload.json',
    'k8s-resources-pod.json',
  ] + std.objectFields(import 'lib/middleware/catalog.libsonnet'),
}
