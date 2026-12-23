// Pod lifecycle signals from kube-state-metrics. Test actual gauge values:
// phase and reason series can exist with a value of zero.
function(c, dashboardUid)
  local selected(name) = std.objectHas(c.alerts, name);
  local metric(name, matcher='') =
    name + '{' + std.join(', ', [m for m in [c.upstream.kubeStateMetricsSelector, matcher] if m != '']) + '}';
  local active(name, matcher='') = metric(name, matcher) + ' == 1';
  local phase(value) = active('kube_pod_status_phase', 'phase="' + value + '"');
  local reason(value) = active('kube_pod_status_reason', 'reason="' + value + '"');
  local job = active('kube_pod_owner', 'owner_kind="Job"');
  local gated = reason('SchedulingGated');
  local deletion = metric('kube_pod_deletion_timestamp') + ' > 0';
  local unknown = phase('Unknown') + '\nor ((' + deletion + ') and on (namespace, pod) ' + reason('NodeLost') + ')';
  local unschedulable = active('kube_pod_status_unschedulable') +
                        '\nor ' + active('kube_pod_status_scheduled', 'condition="false"');
  local skip(expr, exclusions) =
    local filters = [q for q in exclusions if q != null];
    if filters == [] then expr else
    '(%s)\nunless on (namespace, pod) (\n  %s\n)' % [expr, std.join('\n  or ', filters)];
  local handled(name, query) = if selected(name) then query;
  local imagePull = handled('KubeContainerImagePullFailed',
                            active('kube_pod_container_status_waiting_reason', 'reason=~"ErrImagePull|ImagePullBackOff"'));
  local alert(name, expr, summary, action, exclusions=[]) = {
    alert: name,
    // A replacement Pod should start its own pending timer when UID is available.
    expr: 'max by (namespace, pod, uid) (\n%s\n)' % skip(expr, [job] + exclusions),
    annotations: {
      summary: 'Pod {{ $labels.namespace }}/{{ $labels.pod }} ' + summary,
      description: action,
      dashboard_url: std.rstripChars(c.grafanaUrl, '/') + '/d/' + dashboardUid +
                     '/kubernetes-compute-resources-pod?var-namespace={{ $labels.namespace | queryEscape }}' +
                     '&var-pod={{ $labels.pod | queryEscape }}',
    },
  };
  {
    // Keep the upstream catch-all intact when it is built on its own.
    filterNotReady(expr): skip(expr, [
      if selected('KubePodPending') then phase('Pending') else handled('KubePodUnschedulable', unschedulable),
      handled('KubePodUnknown', unknown),
      handled('KubePodStuckTerminating', deletion),
    ]),
    rules: [
      alert('KubePodPending', phase('Pending'),
            'is stuck in Pending.',
            'Check Pod events, volume mounts, networking and init containers.',
            [gated, deletion, handled('KubePodUnschedulable', unschedulable), imagePull]),
      alert('KubePodUnschedulable', unschedulable,
            'cannot be scheduled.',
            'Check scheduler events, resource requests, node affinity and taints.',
            [gated, deletion]),
      alert('KubePodUnknown', unknown,
            'has an unknown status.',
            'Check node readiness and connectivity between the kubelet and the API server.'),
      alert('KubePodFailed', phase('Failed'),
            'has failed.',
            'Inspect termination reasons and exit codes. Check that the controller created a replacement.',
            [deletion, handled('KubePodEvicted', reason('Evicted'))]),
      alert('KubePodEvicted', reason('Evicted'),
            'was evicted.',
            'Inspect Pod events and check the node for memory, disk or PID pressure.', [deletion]),
      alert('KubePodStuckTerminating', '(' + deletion + ') <= time()',
            'is stuck terminating.',
            'Check finalizers, volume detach events and kubelet availability.',
            [reason('NodeLost'), phase('Unknown')]),
    ],
  }
