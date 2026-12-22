// A missing owner or conflicting owners must never suppress an alert.
function(expr, scope, ownerLabel, serviceLabel='service_name')
  assert std.member(['pod', 'deployment', 'service'], scope) : 'Unknown scope: ' + scope;
  local letters = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_';
  assert std.length(ownerLabel) > 0 &&
         std.member(letters, ownerLabel[0]) &&
         std.all([std.member(letters + '0123456789', ch) for ch in std.stringChars(ownerLabel)])
         : 'Invalid owner label: ' + ownerLabel;
  if scope == 'service' then (import 'service-ownership.libsonnet')(expr, serviceLabel, ownerLabel) else
  local keys = 'namespace, ' + scope;
  // Collapse replicas of kube-state-metrics before counting distinct owners.
  local owners = 'max by (%s, %s) (kube_%s_labels{%s!=""})' %
                 [keys, ownerLabel, scope, ownerLabel];
  |||
    (
      (%(expr)s)
      * on (%(keys)s) group_left(team)
      label_replace(
        %(owners)s
        unless on (%(keys)s) (count by (%(keys)s) (%(owners)s) > 1),
        "team", "$1", "%(label)s", "(.+)"
      )
    )
    or on (%(keys)s)
    label_replace((%(expr)s), "team", "unassigned", "namespace", ".*")
  ||| % { expr: expr, keys: keys, owners: owners, label: ownerLabel }
