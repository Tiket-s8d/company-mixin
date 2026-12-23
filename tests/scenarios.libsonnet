// One workload and two Pods. Pod and Deployment belong to different teams.
local common = { namespace: 'shop' };
local pod = common + { pod: 'api-0' };
local deployment = common + { deployment: 'api' };
local job = { job: 'kube-state-metrics' };
local ctr = pod + { container: 'app' };
local crash = ctr + job + { reason: 'CrashLoopBackOff' };
local image = ctr + job + { pod: 'api-1', reason: 'ImagePullBackOff' };
local stalled = deployment + job + { condition: 'Progressing', status: 'false' };
local series(metric, labels, values='1x62') = {
  series: metric + '{' + std.join(',', [k + '=' + std.manifestJson(labels[k]) for k in std.objectFields(labels)]) + '}',
  values: values,
};
local expect(name, time, labels, summary, description=null, severity='warning', team='ops') = {
  groupname: 'company-kubernetes-apps',
  alertname: name,
  eval_time: time,
  exp_alerts: [{
    exp_labels: labels + { severity: severity, team: team },
    exp_annotations: { summary: summary } + (if description == null then {} else {
      description: description,
      runbook_url: 'https://github.com/kubernetes-sigs/kubernetes-mixin/tree/master/runbook.md#alert-name-' + std.asciiLower(name),
    }),
  }],
};
{
  interval: '1m',
  input_series: [
    series('kube_pod_labels', pod + { label_owner: 'ops' }),
    series('kube_pod_labels', pod + { pod: 'api-1', label_owner: 'ops' }),
    series('kube_deployment_labels', deployment + { label_owner: 'platform' }),
    series('kube_pod_container_status_restarts_total', ctr, '0+1x62'),
    series('kube_pod_container_status_waiting_reason', crash),
    series('kube_pod_container_status_waiting_reason', image),
    series('kube_pod_status_phase', pod + job + { phase: 'Running' }),
    series('kube_pod_status_ready', pod + job + { condition: 'true' }, '0x62'),
    series('kube_pod_owner', pod + { owner_kind: 'ReplicaSet' }),
    series('kube_deployment_status_condition', stalled),
    series('kube_deployment_spec_replicas', deployment + job, '3x62'),
    series('kube_deployment_status_replicas_available', deployment + job),
    series('kube_deployment_status_replicas_updated', deployment + job),
  ],
  alert_rule_test: [
    { groupname: 'company-kubernetes-apps', alertname: 'KubePodCrashLooping', eval_time: '3m', exp_alerts: [] },
    expect('KubeContainerFrequentRestarts', '10m', ctr, 'Container restarts frequently'),
    expect('KubeContainerImagePullFailed', '6m', ctr + { pod: 'api-1' }, 'Container image pull failed'),
    expect('KubePodCrashLooping', '6m', crash, 'Pod is crash looping.',
           'Pod shop/api-0 (app) is in waiting state (reason: "CrashLoopBackOff").', 'critical'),
    expect('KubePodNotReady', '17m', pod + job, 'Pod has been in a non-ready state for more than 15 minutes.',
           'Pod shop/api-0 has been in a non-ready state for longer than 15 minutes.'),
    expect('KubeDeploymentRolloutStuck', '17m', stalled, 'Deployment rollout is not progressing.',
           'Rollout of deployment shop/api is not progressing for longer than 15 minutes.', team='platform'),
    expect('KubeDeploymentReplicasMismatch', '27m', deployment + job, 'Deployment has not matched the expected number of replicas.',
           'Deployment shop/api has not matched the expected number of replicas for longer than 15 minutes.', team='platform'),
    expect('KubeContainerWaiting', '61m', image, 'Pod container waiting longer than 1 hour',
           'pod/api-1 in namespace shop on container app has been in waiting state for longer than 1 hour. (reason: "ImagePullBackOff").'),
  ],
}

