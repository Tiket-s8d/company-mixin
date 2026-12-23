local m = import 'common.libsonnet';
local calls = m.rate('redis_commands_total', 'cmd=~"$cmd"');
local duration = m.rate('redis_commands_duration_seconds_total', 'cmd=~"$cmd"');
local byCmd(expr) = 'sum by (cmd) (' + expr + ')';
local total(name) = 'sum(' + m.rate('redis_' + name + '_total') + ')';
local hits = total('keyspace_hits');
local misses = total('keyspace_misses');
local ratio = m.ratio(hits, hits + ' + ' + misses);
local used = m.metric('redis_memory_used_bytes');
local limit = m.metric('redis_memory_max_bytes');
local clients = m.metric('redis_connected_clients');
local blocked = m.metric('redis_blocked_clients');
local ops = total('commands_processed');
m.board('redis', 'Redis', 'redis_up', [
  m.variable('cmd', 'Command', m.metric('redis_commands_total')),
], [
  m.stat('Redis', 'min(' + m.metric('redis_up') + ')', mode='up'),
  m.stat('Connected clients', clients),
  m.stat('Commands', ops, 'ops'),
  m.stat('Cache hit ratio', ratio, 'percentunit', description='No data when there are no lookups in the last five minutes.'),
], [
  ['Activity', [
    m.chart('Commands processed', 'ops', [['Commands', ops, 'blue']]),
    m.chart('Cache hit ratio', 'percentunit', [['Hits / lookups', ratio, 'green']],
            'Hits divided by hits and misses. Gaps mean there were no lookups or no data.'),
  ]],
  ['Clients & throughput', [
    m.chart('Clients', 'short', [['Connected', clients, 'blue'], ['Blocked', blocked, 'orange']]),
    m.chart('Network throughput', 'Bps', [
      ['Received', total('net_input_bytes'), 'green'], ['Sent', total('net_output_bytes'), 'blue'],
    ]),
  ]],
  ['Memory & eviction', [
    m.chart('Memory usage', 'bytes', [
      ['Allocated', used, 'blue'], ['Resident', m.metric('redis_memory_used_rss_bytes'), 'purple'],
      ['Maxmemory', limit + ' > 0', 'red'],
    ], 'Maxmemory is hidden when the configured value is zero.'),
    m.chart('Key removals', 'ops', [
      ['Expired', total('expired_keys'), 'blue'], ['Evicted', total('evicted_keys'), 'red'],
    ]),
  ]],
  ['Cache & keys', [
    m.chart('Keyspace lookups', 'ops', [['Hits', hits, 'green'], ['Misses', misses, 'orange']]),
    m.chart('Keys by database', 'short', [['{{db}}', 'sum by (db) (' + m.metric('redis_db_keys') + ')']]),
  ]],
  ['Commands', [
    m.chart('Command rate', 'ops', [['{{cmd}}', 'topk(10, ' + byCmd(calls) + ')']]),
    m.chart('Mean execution time', 's', [
      ['{{cmd}}', 'topk(10, ' + m.ratio(byCmd(duration), byCmd(calls)) + ')'],
    ], 'Server execution time per call. Excludes idle commands.'),
  ]],
])
