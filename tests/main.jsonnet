local files = (import '../build.libsonnet')(import '../defaults.libsonnet');
// Keep metric names such as cluster:namespace:... while checking the rendered queries.
local clean(s) = !std.member(std.strReplace(s, 'cluster:namespace:', ''), 'cluster');
assert std.all([clean(files[k]) for k in std.objectFields(files)]) :
  'Unexpected cluster dependency in the single-cluster profile';
files + {
  'test.yaml': std.manifestYamlDoc(import 'test.jsonnet'),
}
