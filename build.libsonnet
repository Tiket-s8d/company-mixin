function(c, groupName='company-kubernetes-apps')
local upstream = (import 'github.com/kubernetes-sigs/kubernetes-mixin/mixin.libsonnet') {
  _config+:: c.upstream,
};
local alerts = (import 'lib/alerts.libsonnet')(upstream, c);
local boards = (import 'lib/dashboards.libsonnet')(upstream, c);
local rules = { groups: [{ name: groupName, rules: alerts }] };
local recordings = {
  groups: [g {
    rules: [r { expr: (import 'lib/single-cluster.libsonnet').expr(r.expr) } for r in g.rules],
  } for g in upstream.prometheusRules.groups if std.startsWith(g.name, 'k8s.rules.')],
};
local vm(name, spec) = {
  apiVersion: 'operator.victoriametrics.com/v1beta1',
  kind: 'VMRule',
  metadata: { name: name, namespace: c.namespace, labels: c.ruleLabels },
  spec: spec,
};
assert std.length(alerts) > 0 : 'No alerts selected';
assert std.length(recordings.groups) > 0 : 'Missing Kubernetes recording rules';
assert (import 'tests/check.libsonnet')(alerts, boards, c);
{
  'rules.yaml': std.manifestYamlDoc(rules),
  'vmrule.yaml': std.manifestYamlDoc(vm(groupName, rules)),
  'recording-rules.yaml': std.manifestYamlDoc(recordings),
  'vmrule-recording.yaml': std.manifestYamlDoc(vm('company-kubernetes-recording', recordings)),
} + {
  ['dashboards/' + name]: std.manifestJsonEx(boards[name], '  ')
  for name in std.objectFields(boards)
}
