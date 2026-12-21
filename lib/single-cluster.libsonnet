// Kubernetes Mixin 1.6.0 emits cluster matchers even with showMultiCluster=false.
// Preserve recording metric names such as cluster:namespace:pod_cpu:...
local rewrite(s) =
  if !std.member(s, 'cluster') then s else
  std.foldl(function(acc, pair) std.strReplace(acc, pair[0], pair[1]), [
    ['(cluster, ', '('],
    [', cluster)', ')'],
    ['cluster="$cluster", ', ''],
    ['cluster="$cluster",', ''],
    [', cluster="$cluster"', ''],
    ['&var-cluster=$cluster', ''],
  ], s);
local walk(x) =
  if std.isString(x) then rewrite(x)
  else if std.isArray(x) then std.map(walk, x)
  else if std.isObject(x) then { [k]: walk(x[k]) for k in std.objectFields(x) }
  else x;
{
  expr: rewrite,
  dashboard(d): walk(d {
    templating+: { list: [v for v in super.list if v.name != 'cluster'] },
  }),
}
