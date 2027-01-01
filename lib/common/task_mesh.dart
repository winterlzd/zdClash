part of 'task.dart';

typedef TailnetProxies = ({
  Map<String, String> groups,
  Map<String, String> nodes,
});

extension TailnetTargets on TailnetProxies {
  bool contains(String name) =>
      groups.containsKey(name) || nodes.containsKey(name);
}

TailnetProxies tailnetProxiesOf(Map raw) {
  Map<String, String> names(String key) => {
    for (final entry in raw[key] as List? ?? const [])
      if (entry case {'name': final String name, 'type': final String type})
        if (isTailnetProxy(name) &&
            !const {
              'direct',
              'pass',
              'pass-rule',
              'rematch',
              'reject',
              'reject-drop',
              'dns',
              'compatible',
            }.contains(type.toLowerCase()) &&
            (key == 'proxy-groups' || name != GroupName.GLOBAL.name))
          name: type,
  };
  return (groups: names('proxy-groups'), nodes: names('proxies'));
}
