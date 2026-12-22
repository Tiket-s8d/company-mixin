function(c)
  local service = c.serviceLabel;
  local health = (import 'service-health.libsonnet')(c.healthyValue, service);
  local name = '{{ $labels.' + service + ' }}';
  local dashboard = std.rstripChars(c.grafanaUrl, '/') + health.path +
                    '?var-service_name={{ $labels.' + service + ' | queryEscape }}';
  local rule(alert, expr, summary, description) = {
    alert: alert, expr: expr,
    annotations: { summary: summary, description: description, dashboard_url: dashboard },
  };
  local up = 'service_up_status';
  local ready = 'service_ready_status';
  local dependency = 'service_component_health_status';
  local component = '{{ $labels.component_type }} {{ $labels.component_name }}';
  local selector(metric, extra='') = metric + '{' + service + '!=""' + extra + '}';

  // Keep changing counts and percentages in the value, never in labels:
  // a replica change must not reset the pending timer.
  local condition(metric, partial=false, importance=null) =
    local keys = if metric == dependency then health.componentKeys else service;
    local filter = if importance == null then '' else ',component_severity="' + importance + '"';
    local value = if partial then '100 * avg by (%s) (passing)' else 'count by (%s) (passing)';
    health.states(selector(metric, filter), keys,
                  (value % keys) + ' and on (' + keys + ') (states == ' + (if partial then '1' else '0') + ')');

  // Only expect metrics previously seen on workloads still requesting replicas.
  // Keep Up and Ready independent, even if the other gauge is still reporting.
  local missing(metric) = |||
    label_set(
      group by (%(key)s) (present_over_time(%(selector)s[%(lookback)s]))
      unless on (%(key)s) group by (%(key)s) (%(selector)s),
      "missing_metric", "%(metric)s"
    )
  ||| % { key: service, selector: selector(metric), lookback: c.serviceMetricsLookback, metric: metric };
  local missingMetrics = |||
    (
      %(up)s or %(ready)s
    ) and on (%(key)s) (
      label_join(kube_deployment_spec_replicas{namespace!="",deployment!=""} > 0,
                 "%(key)s", ".", "deployment", "namespace")
      or label_join(kube_statefulset_replicas{namespace!="",statefulset!=""} > 0,
                    "%(key)s", ".", "statefulset", "namespace")
    )
  ||| % { key: service, up: missing(up), ready: missing(ready) };
  local dependencyDown(alert, importance) =
    rule(alert, condition(dependency, importance=importance),
         name + ' cannot reach ' + component,
         '0/{{ $value }} reporting instances pass the ' + importance + ' dependency check.');
  [
    rule('ServiceDown', condition(up), name + ' is down',
         '0/{{ $value }} reporting instances are up.'),
    rule('ServiceNotReady', condition(ready), name + ' is not ready',
         '0/{{ $value }} reporting instances are ready.'),
    rule('ServicePartiallyReady', condition(ready, partial=true), name + ' is partially ready',
         '{{ printf "%.1f" $value }}% of reporting instances are ready.'),
    rule('ServiceMetricsMissing', missingMetrics, name + ' stopped reporting {{ $labels.missing_metric }}',
         'The workload still requests replicas. Check the exporter and scrape targets.'),
    dependencyDown('ServiceMajorDependencyDown', 'major'),
    dependencyDown('ServiceMinorDependencyDown', 'minor'),
    rule('ServiceDependencyDegraded', condition(dependency, partial=true),
         name + ' has degraded access to ' + component,
         '{{ printf "%.1f" $value }}% of reporting instances pass the dependency check.'),
  ]
