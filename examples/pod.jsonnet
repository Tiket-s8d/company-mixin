local base = import '../config.libsonnet';
local available = (import '../defaults.libsonnet').alerts + base.alerts;
(import '../build.libsonnet')(base {
  alerts: { [name]: available[name] for name in std.objectFields(available) if available[name].scope == 'pod' },
  dashboards: ['k8s-resources-pod.json'],
})
