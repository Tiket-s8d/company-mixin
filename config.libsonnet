// Override defaults here. Use alerts: { ... } to replace the full selection.
(import 'defaults.libsonnet') {
  namespace: 'monitoring',
  ownerLabel: 'label_owner',
  // alerts+: { KubePodCrashLooping+: { 'for': '10m' } },
}
