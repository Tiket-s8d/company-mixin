local m = import 'common.libsonnet';
local topic = 'topic=~"$topic"';
local group = 'consumergroup=~"$consumergroup"';
local byTopic = 'topic, partition';
local byGroup = 'consumergroup, topic, partition';
local current = m.metric('kafka_topic_partition_current_offset', topic);
local oldest = m.metric('kafka_topic_partition_oldest_offset', topic);
local partitions = m.metric('kafka_topic_partitions', topic);
local lag = m.metric('kafka_consumergroup_lag', topic + ',' + group) + ' >= 0';
local under = m.metric('kafka_topic_partition_under_replicated_partition', topic);
local leader = m.metric('kafka_topic_partition_leader', topic);
local member = m.metric('kafka_consumergroup_members', group);
local growth = 'clamp_min(deriv(' + current + '[5m]), 0)';
local retained = 'clamp_min(max by (%s) (%s >= 0) - max by (%s) (%s >= 0), 0)' % [byTopic, current, byTopic, oldest];
m.board('kafka', 'Apache Kafka', 'kafka_brokers', [
  m.variable('topic', 'Topic', m.metric('kafka_topic_partitions')),
  m.variable('consumergroup', 'Consumer group', m.metric('kafka_consumergroup_lag', topic)),
], [
  m.stat('Brokers', 'max(' + m.metric('kafka_brokers') + ')'),
  m.stat('Partitions', 'sum(' + partitions + ')'),
  m.stat('Under-replicated', 'sum(' + under + ')', mode='faults'),
  m.stat('Consumer lag', 'sum(' + lag + ')', description='Sum of non-negative offsets across the selected groups and topics.'),
], [
  ['Brokers & replication', [
    m.chart('Brokers and leaderless partitions', 'short', [
      ['Brokers', 'max(' + m.metric('kafka_brokers') + ')', 'blue'],
      ['No leader', 'sum(' + leader + ' < bool 0)', 'red'],
    ]),
    m.chart('Under-replicated partitions by topic', 'short', [
      ['{{topic}}', 'topk(10, sum by (topic) (' + under + '))'],
    ]),
  ]],
  ['Topics', [
    m.chart('Offset growth by topic', 'ops', [['{{topic}}', 'topk(10, sum by (topic) (' + growth + '))']],
            'Five-minute slope of partition end offsets. This is an estimate of write activity.'),
    m.chart('Retained offset span', 'short', [['{{topic}}', 'topk(10, sum by (topic) (' + retained + '))']],
            'End offset minus oldest offset. Compacted topics may contain gaps.'),
  ]],
  ['Consumer groups', [
    m.chart('Lag by group and topic', 'short', [
      ['{{consumergroup}} · {{topic}}', 'topk(10, sum by (consumergroup, topic) (' + lag + '))'],
    ], 'A negative lag indicates an unknown offset and is excluded.'),
    m.chart('Group members', 'short', [['{{consumergroup}}', 'max by (consumergroup) (' + member + ')']],
            'Membership applies to the whole group, independent of topic.'),
  ]],
  ['Partition detail', [
    m.table('Highest lag · current', 'topk(20, max by (' + byGroup + ') (' + lag + '))',
            [['consumergroup', 'Consumer group'], ['topic', 'Topic'], ['partition', 'Partition']], 'Lag'),
  ]],
])
