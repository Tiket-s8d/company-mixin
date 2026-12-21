local config = import '../config.libsonnet';
local dashboard = (import '../lib/dependencies.libsonnet')(config.healthyValue);
{ 'service-dependencies.json': std.manifestJsonEx(dashboard, '  ') }
