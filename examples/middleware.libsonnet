local boards = import '../lib/middleware/catalog.libsonnet';
function(name=null)
  local files = if name == null then std.objectFields(boards) else [name + '.json'];
  { [file]: std.manifestJsonEx(boards[file], '  ') for file in files }
