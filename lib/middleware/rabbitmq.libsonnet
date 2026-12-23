local m = import 'common.libsonnet';
local host = 'vhost=~"$vhost"';
local filter = host + ',queue=~"$queue"';
local ready = m.metric('rabbitmq_queue_messages_ready', filter);
local unacked = m.metric('rabbitmq_queue_messages_unacked', filter);
local consumers = m.metric('rabbitmq_queue_consumers', filter);
local total(metric) = 'sum(' + metric + ')';
local flow(event) = total(m.rate('rabbitmq_channel_messages_' + event + '_total'));
local perQueue(expr) =
  'label_replace(sum by (vhost, queue) (' + expr + '), "queue", "All queues", "queue", "^$")';
local memory = m.metric('rabbitmq_process_resident_memory_bytes');
local limit = m.metric('rabbitmq_resident_memory_limit_bytes');
m.board('rabbitmq', 'RabbitMQ', 'rabbitmq_process_resident_memory_bytes', [
  m.variable('vhost', 'Virtual host', m.metric('rabbitmq_queue_messages_ready')),
  m.variable('queue', 'Queue', m.metric('rabbitmq_queue_messages_ready', host)),
], [
  m.stat('Connections', total(m.metric('rabbitmq_connections'))),
  m.stat('Ready', total(ready)),
  m.stat('Unacknowledged', total(unacked)),
  m.stat('Consumers', total(consumers)),
], [
  ['Message flow · node', [
    m.chart('Published and acknowledged', 'suffix:msg/s', [
      ['Published', flow('published'), 'blue'], ['Acknowledged', flow('acked'), 'green'],
    ], 'Channel counters cover the node. Auto-ack deliveries have no separate acknowledgement.'),
    m.chart('Redeliveries and routing failures', 'suffix:msg/s', [
      ['Redelivered', flow('redelivered'), 'orange'],
      ['Unroutable · dropped', flow('unroutable_dropped'), 'red'],
      ['Unroutable · returned', flow('unroutable_returned'), 'purple'],
    ]),
  ]],
  ['Queues', [
    m.chart('Backlog', 'short', [
      ['Ready', total(ready), 'orange'], ['Unacknowledged', total(unacked), 'blue'],
    ]),
    m.chart('Queue consumers', 'short', [['{{vhost}} · {{queue}}', 'topk(10, ' + perQueue(consumers) + ')']]),
  ]],
  ['Queue detail', [
    m.table('Highest ready message counts · current', 'topk(20, ' + perQueue(ready) + ')',
            [['vhost', 'Virtual host'], ['queue', 'Queue']], 'Ready',
            description='The aggregated endpoint shows one total. Per-queue results require vhost and queue labels.'),
  ]],
  ['Node resources', [
    m.chart('Resident memory', 'bytes', [
      ['Used', memory, 'blue'], ['High watermark', limit, 'red'],
    ]),
    m.chart('Free disk space', 'bytes', [
      ['Free', m.metric('rabbitmq_disk_space_available_bytes'), 'green'],
      ['Low watermark', m.metric('rabbitmq_disk_space_available_limit_bytes'), 'red'],
    ]),
  ]],
])
