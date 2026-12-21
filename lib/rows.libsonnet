// Section boundaries use the first panel title from Kubernetes Mixin 1.6.0.
local sections = {
  'k8s-resources-namespace.json': [
    ['Overview', 'CPU Utilisation (from requests)'],
    ['CPU', 'CPU Usage'],
    ['Memory', 'Memory Usage (w/o cache)'],
    ['Network', 'Current Network Usage'],
    ['Storage I/O', 'IOPS(Reads+Writes)'],
  ],
  'k8s-resources-pod.json': [
    ['CPU', 'CPU Usage'],
    ['Memory', 'Memory Usage (WSS)'],
    ['Network', 'Receive Bandwidth'],
    ['Storage I/O', 'IOPS (Pod)'],
  ],
  'k8s-resources-workload.json': [
    ['CPU', 'CPU Usage'],
    ['Memory', 'Memory Usage'],
    ['Network', 'Current Network Usage'],
  ],
};

function(name, dashboard)
  if !std.objectHas(sections, name) then dashboard else
  local panels = dashboard.panels;
  local layout = sections[name];
  local first(title) =
    local matches = std.find(title, [p.title for p in panels]);
    assert std.length(matches) == 1 : 'Check row boundary in ' + name + ': ' + title;
    matches[0];
  local starts = [first(s[1]) for s in layout] + [std.length(panels)];
  local maxID = std.foldl(std.max, [p.id for p in panels], 0);
  local append(state, i) =
    assert starts[i] < starts[i + 1] : 'Unexpected panel order in ' + name;
    local group = panels[starts[i]:starts[i + 1]];
    local offset = state.y + 1 - group[0].gridPos.y;
    // Expanded Grafana rows own all following top-level panels until the next row.
    local row = {
      id: maxID + i + 1,
      type: 'row',
      title: layout[i][0],
      collapsed: false,
      panels: [],
      gridPos: { x: 0, y: state.y, w: 24, h: 1 },
    };
    local moved = [p { gridPos+: { y: p.gridPos.y + offset } } for p in group];
    {
      panels: state.panels + [row] + moved,
      y: std.foldl(std.max, [p.gridPos.y + p.gridPos.h for p in moved], 0),
    };
  assert starts[0] == 0 : 'Unexpected first panel in ' + name;
  local result = std.foldl(append, std.range(0, std.length(layout) - 1), { panels: [], y: 0 });
  dashboard { panels: result.panels }
