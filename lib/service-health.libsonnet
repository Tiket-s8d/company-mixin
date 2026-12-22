// The dashboard and vmalert must interpret the same samples identically.
function(healthy, serviceLabel)
  assert healthy == 0 || healthy == 1 : 'healthyValue must be 0 or 1';
  assert std.member(['service_name', 'service'], serviceLabel) : 'Expected service_name or service';
  {
    uid: 'company-service-dependencies',
    path: '/d/' + self.uid + '/services-dependencies',
    componentKeys: serviceLabel + ', component_type, component_name, component_severity',
    // Only binary readings count. No samples produce no state. For reporting
    // instances min + max is 0 for none healthy, 1 for some and 2 for all.
    states(selector, labels, expr='states'): |||
      WITH (
        raw = %(selector)s,
        passing = ((raw == 0 or raw == 1) == bool %(healthy)d),
        states = min by (%(keys)s) (passing) + max by (%(keys)s) (passing)
      )
      %(expr)s
    ||| % { selector: selector, healthy: healthy, keys: labels, expr: expr },
  }
