// Run the generated expressions with Grafana's selectors resolved.
local boards = import '../lib/middleware/catalog.libsonnet';
local fields(labels) = '{' + std.join(',', [k + '=' + std.manifestJson(labels[k]) for k in std.objectFields(labels)]) + '}';
local sample(value, labels={}) = { value: value, labels: fields(labels) };
local target = { job: 'exporter', instance: 'node.1:9000' };
local metric(name, value, labels={}) = { series: name + fields(target + labels), values: std.toString(value) + 'x6' };
local counter(name, increment, labels={}) = metric(name, '0+' + increment, labels);
local app = 'orders.shop';
local vars = target + { topic: '.*', consumergroup: '.*', queue: '.*', vhost: '.*', cmd: '.*', keyspace: '.*', app: app };
local check(query, expected, overrides={}) =
  local expr = std.foldl(function(q, v) std.strReplace(q, '$' + v, (vars + overrides)[v]), std.objectFields(vars), query);
  assert !std.member(std.strReplace(expr, '^$', ''), '$') : 'Unresolved variable in ' + expr;
  { expr: expr, eval_time: '6m', exp_samples: expected };
local panel(key, id, expected, index=0, overrides={}) =
  local p = [p for p in boards[key + '.json'].panels if p.id == id][0];
  check(p.targets[index].expr, expected, overrides);
local partition = { topic: 'orders', partition: '0' };
local group = { consumergroup: 'etl', topic: 'orders' };
local queue = { queue: 'invoices', vhost: '/' };
local mongo = 'dd_service_mongo_request_duration_seconds_';
local reads = { op_type: 'reads' };
local ks = { keyspace: 'catalog' };
// Catch syntax errors in every target, and unexpected results when a target
// has no data. In particular, absent data must not look like a healthy zero.
local empty = [
  check(t.expr, [], { instance: 'missing', app: 'missing' })
  for name in std.objectFields(boards)
  for p in boards[name].panels if p.type != 'row'
  for t in p.targets
];
{
  interval: '1m',
  input_series: [
    metric('kafka_brokers', 3),
    metric('kafka_brokers', 9, { instance: 'nodeX1:9000' }),
    metric('kafka_brokers', 9, { job: 'another' }),
    metric('kafka_consumergroup_lag', 25, group + partition),
    metric('kafka_consumergroup_lag', 8, group + { partition: '1' }),
    metric('kafka_consumergroup_lag', -1, group + { partition: '2' }),
    metric('kafka_consumergroup_lag', 400, group + { consumergroup: 'other', partition: '0' }),
    counter('kafka_topic_partition_current_offset', 120, partition),
    metric('kafka_topic_partition_oldest_offset', 100, partition),
    metric('kafka_topic_partition_leader', -1, partition),
    metric('rabbitmq_queue_messages_ready', 31, queue),
    metric('rabbitmq_queue_messages_ready', 13, queue + { vhost: 'dev' }),
    metric('rabbitmq_queue_messages_ready', 71, { instance: 'aggregated' }),
    counter('rabbitmq_channel_messages_published_total', 360),
    counter('redis_keyspace_hits_total', 180),
    counter('redis_keyspace_misses_total', 60),
    counter('redis_keyspace_hits_total', 0, { instance: 'idle' }),
    counter('redis_keyspace_misses_total', 0, { instance: 'idle' }),
    counter('redis_commands_total', 600, { cmd: 'get' }),
    counter('redis_commands_duration_seconds_total', 3, { cmd: 'get' }),
    metric('redis_memory_max_bytes', 0),
    counter('mongodb_ss_opLatencies_ops', 120, reads),
    counter('mongodb_ss_opLatencies_latency', 300000, reads),
    metric('mongodb_rs_members_optimeDate', 15000, { rs_nm: 'a', member_state: 'PRIMARY' }),
    metric('mongodb_rs_members_optimeDate', 55000, { rs_nm: 'b', member_state: 'PRIMARY' }),
    metric('mongodb_rs_members_optimeDate', 12000, { rs_nm: 'a', member_state: 'SECONDARY', member_idx: '2' }),
    counter(mongo + 'count', 120, { service: app, db_statement: 'find', job: 'api', 'error': 'false' }),
    counter(mongo + 'count', 60, { service: app, db_statement: 'find', job: 'api', 'error': 'True' }),
    counter(mongo + 'sum', 45, { service: app, db_statement: 'find', job: 'api' }),
    counter(mongo + 'count', 600, { service: 'ordersXshop', db_statement: 'find' }),
    counter(mongo + 'bucket', 570, { service: app, le: '0.2' }),
    counter(mongo + 'bucket', 594, { service: app, le: '0.4' }),
    counter(mongo + 'bucket', 600, { service: app, le: '+Inf' }),
    counter('cassandra_keyspace_readlatency_seconds_count', 60, ks),
    counter('cassandra_keyspace_readlatency_seconds_count_total', 60, ks),
    counter('cassandra_keyspace_readlatency_seconds_count', 300, { keyspace: 'users' }),
    counter('cassandra_keyspace_writelatency_seconds_count_total', 120, ks),
    metric('cassandra_keyspace_readlatency_seconds', 0.02, ks + { quantile: '0.99' }),
  ],
  metricsql_expr_test: empty + [
    panel('kafka', 2, [sample(3)]),
    panel('kafka', 5, [sample(33)], overrides={ consumergroup: 'etl' }),
    panel('kafka', 11, [sample(1)], 1),
    panel('kafka', 21, [sample(2, { topic: 'orders' })]),
    panel('kafka', 22, [sample(620, { topic: 'orders' })]),
    panel('kafka', 41, [sample(25, partition + group), sample(8, group + { partition: '1' })], overrides={ consumergroup: 'etl' }),
    panel('rabbitmq', 3, [sample(44)]),
    panel('rabbitmq', 11, [sample(6)]),
    panel('rabbitmq', 31, [sample(31, queue)], overrides={ vhost: '/' }),
    panel('rabbitmq', 31, [sample(71, { queue: 'All queues' })], overrides={ instance: 'aggregated' }),
    panel('redis', 5, [sample(0.75)]),
    panel('redis', 5, [], overrides={ instance: 'idle' }),
    panel('redis', 31, [], 2),
    panel('redis', 52, [sample(0.005, { cmd: 'get' })]),
    panel('mongodb', 12, [sample(0.0025, reads)]),
    panel('mongodb', 32, [sample(3, target + { rs_nm: 'a', member_state: 'SECONDARY', member_idx: '2' })]),
    panel('mongodb', 41, [sample(3, { db_statement: 'find' })]),
    panel('mongodb', 42, [sample(1)], 1),
    panel('mongodb', 51, [sample(0.25, { db_statement: 'find' })]),
    panel('mongodb', 52, [sample(0.2)]),
    panel('mongodb', 52, [sample(0.4)], 1),
    panel('cassandra', 3, [sample(6)]),
    panel('cassandra', 11, [sample(1, ks)], overrides={ keyspace: 'catalog' }),
    panel('cassandra', 12, [sample(2, ks)]),
    panel('cassandra', 21, [], 0),
    panel('cassandra', 21, [sample(0.02, target + ks + { __name__: 'cassandra_keyspace_readlatency_seconds', quantile: '0.99' })], 1),
  ],
}
