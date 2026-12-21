(import '../build.libsonnet')(import '../defaults.libsonnet') + {
  'test.yaml': std.manifestYamlDoc(import 'test.jsonnet'),
}
