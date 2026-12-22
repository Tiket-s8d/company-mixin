// Match the caller exactly by <workload>.<namespace>. The dependency's name
// and the dashboard's prefix search never participate in alert routing.
function(expr, serviceLabel, ownerLabel)
  |||
    WITH (
      firing = (%(expr)s),
      replicasets = group by (namespace, replicaset, workload) (
        label_copy(kube_replicaset_owner{owner_kind="Deployment",owner_name!=""}, "owner_name", "workload")
      ),
      pods = group by (namespace, pod, workload) (
        (label_copy(kube_pod_owner{owner_kind="ReplicaSet"}, "owner_name", "replicaset")
         * on (namespace, replicaset) group_left(workload) replicasets)
        or label_copy(kube_pod_owner{owner_kind="StatefulSet",owner_name!=""}, "owner_name", "workload")
      ),
      workload_owners = group by (namespace, workload, %(owner)s) (
        label_copy(kube_deployment_labels{%(owner)s!=""}, "deployment", "workload")
        or label_copy(kube_statefulset_labels{%(owner)s!=""}, "statefulset", "workload")
        or (kube_pod_labels{%(owner)s!=""} * on (namespace, pod) group_left(workload) pods)
      ),
      owners = group by (%(key)s, %(owner)s) (
        label_join(workload_owners, "%(key)s", ".", "workload", "namespace")
      ),
      unique_owners = owners unless on (%(key)s) (count by (%(key)s) (owners) > 1)
    )
    (firing * on (%(key)s) group_left(team) label_copy(unique_owners, "%(owner)s", "team"))
    or on (%(key)s) label_set(firing, "team", "unassigned")
  ||| % { expr: expr, key: serviceLabel, owner: ownerLabel }
