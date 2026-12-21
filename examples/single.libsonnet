local config = import '../config.libsonnet';
local defaults = import '../defaults.libsonnet';
local build = import '../build.libsonnet';

// Keep examples runnable even when the main profile selects fewer alerts.
function(name)
  local options = if std.objectHas(config.alerts, name) then config.alerts[name] else defaults.alerts[name];
  local files = build(config {
    alerts: { [name]: options },
    dashboards: [],
  }, 'example-' + std.asciiLower(name));
  { [file]: files[file] for file in ['rules.yaml', 'vmrule.yaml'] }
