// Override defaults here. Use alerts: { ... } to replace the full selection.
(import 'defaults.libsonnet') {
  namespace: 'monitoring',
  ownerLabel: 'label_owner',
  // grafanaUrl: 'https://grafana.example.com',
  // serviceMetricsLookback: '24h',
  // alerts+: { KubePodCrashLooping+: { 'for': '10m' } },
}
