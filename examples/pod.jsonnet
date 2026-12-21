local base = import '../config.libsonnet';
local selected = [
  'KubePodCrashLooping',
  'KubeContainerOOMKilled',
  'KubeContainerFrequentRestarts',
];
(import '../build.libsonnet')(base {
  alerts: { [name]: base.alerts[name] for name in selected },
  dashboards: ['k8s-resources-pod.json'],
})
