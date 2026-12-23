local m = import 'common.libsonnet';
local conn(kind) = m.metric('mongodb_ss_connections', 'conn_type="' + kind + '"');
local byOp(metric) = 'sum by (op_type) (' + m.rate('mongodb_ss_opLatencies_' + metric) + ')';
local ops = byOp('ops');
local cache(metric) = m.metric('mongodb_ss_wt_cache_' + metric);
local used = cache('bytes_currently_in_the_cache');
local limit = cache('maximum_bytes_configured');
local optime(state) = m.metric('mongodb_rs_members_optimeDate', 'member_state="' + state + '"');
local lag = |||
  clamp_min(
    max by (rs_nm, set) (%s > 0)
    - on (rs_nm, set) group_right()
    (%s > 0), 0
  ) / 1000
||| % [optime('PRIMARY'), optime('SECONDARY')];
// These application histograms have their own scrape target. The source data
// has service and db_statement labels but no link to an exporter instance.
local client = 'dd_service_mongo_request_duration_seconds_';
local clientRate(suffix, labels) =
  'sum by (' + labels + ') (rate(' + client + suffix + '{service="$app"}[5m]))';
local byStatement = clientRate('count', 'db_statement');
local failed = 'sum(rate(' + client + 'count{service="$app",error=~"(?i:true|1)"}[5m]))';
local latency(q) = 'histogram_quantile(' + q + ', ' + clientRate('bucket', 'le') + ')';
local clientNote = 'Calls made by the selected application across all MongoDB targets. Independent of the server selector.';
m.board('mongodb', 'MongoDB', 'mongodb_up', [
  m.variable('app', 'Client service', client + 'count', false, 'service'),
], [
  m.stat('MongoDB', 'min(' + m.metric('mongodb_up') + ')', mode='up'),
  m.stat('Connections', conn('current')),
  m.stat('Operations', 'sum(' + ops + ')', 'ops'),
  m.stat('WiredTiger cache used', m.ratio(used, limit), 'percentunit'),
], [
  ['Operations', [
    m.chart('Operation rate', 'ops', [['{{op_type}}', ops]]),
    m.chart('Mean server latency', 's', [['{{op_type}}', m.ratio(byOp('latency'), ops) + ' / 1e6']],
            'Cumulative server latency in microseconds divided by the operation count.'),
  ]],
  ['Connections & network', [
    m.chart('Connection capacity', 'short', [
      ['Current', conn('current'), 'blue'], ['Available', conn('available'), 'green'],
    ]),
    m.chart('Network throughput', 'Bps', [
      ['Received', m.rate('mongodb_ss_network_bytesIn'), 'green'],
      ['Sent', m.rate('mongodb_ss_network_bytesOut'), 'blue'],
    ]),
  ]],
  ['WiredTiger & replication', [
    m.chart('WiredTiger cache', 'bytes', [
      ['Used', used, 'blue'], ['Dirty', cache('tracked_dirty_bytes_in_the_cache'), 'orange'],
      ['Configured', limit, 'purple'],
    ]),
    m.chart('Replication lag', 's', [['Member {{member_idx}}', lag]],
            'Secondary vs primary optime from the same replica set. Requires replSetGetStatus.'),
  ]],
  ['Application calls · $app', [
    m.chart('Calls by statement', 'ops', [['{{db_statement}}', 'topk(10, ' + byStatement + ')']], clientNote),
    m.chart('Calls and errors', 'ops', [
      ['Calls', 'sum(' + byStatement + ')', 'blue'], ['Errors', failed, 'red'],
    ], clientNote + ' Errors use the error flag. A missing error series leaves a gap.'),
  ]],
  ['Application latency · $app', [
    m.chart('Mean latency by statement', 's', [
      ['{{db_statement}}', 'topk(10, ' + m.ratio(clientRate('sum', 'db_statement'), byStatement) + ')'],
    ], clientNote),
    m.chart('Client latency', 's', [['p95', latency('0.95'), 'blue'], ['p99', latency('0.99'), 'orange']], clientNote),
  ]],
])
