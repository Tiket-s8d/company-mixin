local withTeam = import 'ownership.libsonnet';

function(upstream, c)
  assert std.isNumber(c.restartThreshold) && c.restartThreshold > 0 : 'restartThreshold must be positive';
  local containerAlert(name, summary, query, condition) = {
    alert: name,
    expr: 'max by (namespace, pod, container) (%s) %s' % [query, condition],
    annotations: { summary: summary },
    labels: {},
  };
  local custom = [
    containerAlert(
      'KubeContainerOOMKilled',
      'Container OOMKilled',
      'increase(container_oom_events_total{container!="",container!="POD",pod!=""}[5m])',
      '> 0'
    ),
    containerAlert(
      'KubeContainerFrequentRestarts',
      'Container restarts frequently',
      'increase(kube_pod_container_status_restarts_total[15m])',
      '>= ' + std.toString(c.restartThreshold)
    ),
    containerAlert(
      'KubeContainerImagePullFailed',
      'Container image pull failed',
      'kube_pod_container_status_waiting_reason{reason=~"ErrImagePull|ImagePullBackOff"}',
      '> 0'
    ),
  ];
  local application = (import 'service-alerts.libsonnet')(c);
  local pods = (import 'pod-alerts.libsonnet')(c, upstream.grafanaDashboards['k8s-resources-pod.json'].uid);
  local available = custom + application + pods.rules + [
    r
    for g in upstream.prometheusAlerts.groups
    for r in g.rules
    if std.objectHas(r, 'alert')
  ];
  local select(name) =
    local matches = [r for r in available if r.alert == name];
    assert std.length(matches) == 1 : 'Expected exactly one rule for ' + name;
    local rule = matches[0];
    local options = c.alerts[name];
    local expr = (import 'single-cluster.libsonnet').expr(rule.expr);
    local scoped = if name == 'KubePodNotReady' then pods.filterNotReady(expr) else expr;
    assert (options.scope == 'service') == std.member([a.alert for a in application], name)
           : 'Incorrect scope for ' + name;
    rule {
      expr: withTeam(scoped, options.scope, c.ownerLabel, c.serviceLabel),
      'for': options['for'],
      labels+: { severity: options.severity },
    };
  [select(name) for name in std.objectFields(c.alerts)]
