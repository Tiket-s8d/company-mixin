// Prometheus JMX Exporter with examples/cassandra.yml. Some versions append
// _total to counters. Select a single spelling before aggregating.
local m = import 'common.libsonnet';
local ks = 'keyspace=~"$keyspace"';
local counter(name, filter='', rate=true) =
  local query = if rate then m.rate else m.metric;
  '(' + query(name, filter) + ' or on () ' + query(name + '_total', filter) + ')';
local operations(op) = counter('cassandra_keyspace_' + op + 'latency_seconds_count', ks);
local percentile(op, q) =
  m.metric('cassandra_keyspace_' + op + 'latency_seconds', ks + ',quantile="' + q + '"');
local latency(op, caption) =
  m.chart(caption + ' latency by keyspace', 's', [
    ['{{keyspace}} · p95', percentile(op, '0.95')],
    ['{{keyspace}} · p99', percentile(op, '0.99')],
  ], 'Quantiles reported by the selected node. Each keyspace is displayed separately.');
local pending = m.metric('cassandra_compaction_pendingtasks');
m.board('cassandra', 'Apache Cassandra', 'cassandra_compaction_pendingtasks', [
  m.variable('keyspace', 'Keyspace', m.metric('cassandra_keyspace_pendingcompactions')),
], [
  m.stat('JMX scrape', 'min(' + m.metric('up') + ')', mode='up', description='Reachability of the selected scrape target.'),
  m.stat('Reads', 'sum(' + operations('read') + ')', 'ops'),
  m.stat('Writes', 'sum(' + operations('write') + ')', 'ops'),
  m.stat('Pending compactions', pending),
], [
  ['Throughput', [
    m.chart('Reads by keyspace', 'ops', [['{{keyspace}}', 'sum by (keyspace) (' + operations('read') + ')']]),
    m.chart('Writes by keyspace', 'ops', [['{{keyspace}}', 'sum by (keyspace) (' + operations('write') + ')']]),
  ]],
  ['Latency', [latency('read', 'Read'), latency('write', 'Write')]],
  ['Storage & compaction', [
    m.chart('Local data size', 'bytes', [['Load', counter('cassandra_storage_load_count', rate=false), 'blue']]),
    m.chart('Pending compactions', 'short', [
      ['Node total', pending, 'orange'],
      ['{{keyspace}}', m.metric('cassandra_keyspace_pendingcompactions', ks)],
    ]),
  ]],
  ['Node errors', [
    m.chart('Dropped messages by verb', 'ops', [
      ['{{droppedmessage}}', 'sum by (droppedmessage) (' + counter('cassandra_droppedmessage_dropped_count') + ')'],
    ]),
    m.chart('Timeouts and storage exceptions', 'ops', [
      ['Connection timeouts', 'sum(' + counter('cassandra_connection_timeouts_count') + ')', 'orange'],
      ['Storage exceptions', 'sum(' + counter('cassandra_storage_exceptions_count') + ')', 'red'],
    ]),
  ]],
])
