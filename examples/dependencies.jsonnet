local config = import '../config.libsonnet';
local dashboard = (import '../lib/dependencies.libsonnet')(config.healthyValue, config.serviceLabel);
{ 'service-dependencies.json': std.manifestJsonEx(dashboard, '  ') }
