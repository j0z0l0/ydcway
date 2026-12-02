import 'dart:convert';
import 'dart:io';

import 'package:ydcway_domain/ydcway_domain.dart';
import 'package:test/test.dart';

void main() {
  group('Node', () {
    test('round-trips through JSON with unknown fields preserved', () {
      final fixture =
          jsonDecode(File('test/fixtures/node_vless.json').readAsStringSync())
              as Map<String, dynamic>;
      // Simulate a future schema version that adds a field we don't know.
      fixture['future_field'] = {'x': 1};

      final node = Node.fromJson(fixture, where: 'fixture');
      expect(node.id, '3f2b1a6e-0000-4f21-9c6d-8a7b6c5d4e3f');
      expect(node.name, 'hk-demo-vless');
      expect(node.protocol, Protocol.vless);
      expect(node.sourceTier, SourceTier.t1);
      expect(node.serverPort, 443);
      expect(node.currentAsn, 7473);
      expect(node.ipType, IpType.datacenter);
      expect(node.protocolDetails['public_key'],
          'REPLACE_WITH_DEMO_PUBLIC_KEY');
      expect(node.unknownFields['future_field'], {'x': 1});

      final back = Node.fromJson(
        jsonDecode(jsonEncode(node.toJson())) as Map<String, dynamic>,
      );
      expect(back.toJson(), node.toJson());
    });

    test('wireguard fixture parses with null intelligence', () {
      final fixture = jsonDecode(
        File('test/fixtures/node_wireguard.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final node = Node.fromJson(fixture);
      expect(node.protocol, Protocol.wireguard);
      expect(node.currentAsn, isNull);
      expect(node.ipType, IpType.unknown);
    });

    test('invalid port produces a controlled error', () {
      final m = {
        'id': 'x', 'name': 'n', 'server_port': 99999,
      };
      expect(() => Node.fromJson(m), throwsA(isA<DomainModelException>()));
    });

    test('out-of-range source tier produces a controlled error', () {
      final m = {'id': 'x', 'name': 'n', 'source_tier': 9};
      expect(() => Node.fromJson(m), throwsA(isA<DomainModelException>()));
    });

    test('missing id or name produces a controlled error', () {
      expect(() => Node.fromJson({'id': '', 'name': 'n'}),
          throwsA(isA<DomainModelException>()));
      expect(() => Node.fromJson({'id': 'i', 'name': ''}),
          throwsA(isA<DomainModelException>()));
    });

    test('newer schema version is rejected, not silently accepted', () {
      final m = {
        'schema_version': 99,
        'id': 'i',
        'name': 'n',
      };
      expect(() => Node.fromJson(m), throwsA(isA<DomainModelException>()));
    });

    test('unknown protocol string degrades to unknown, not an error', () {
      final node = Node.fromJson({'id': 'i', 'name': 'n', 'protocol': 'gobgp99'});
      expect(node.protocol, Protocol.unknown);
    });

    test('non-JSON-safe protocol_details is rejected', () {
      final m = {
        'id': 'i',
        'name': 'n',
        'protocol_details': DateTime.now(), // not JSON-safe
      };
      expect(() => Node.fromJson(m), throwsA(isA<DomainModelException>()));
    });
  });

  group('NodeSource', () {
    test('round-trip + credential ref only (no secrets inline)', () {
      final s = NodeSource.create(
        name: 'demo-sub',
        sourceType: SourceType.authorizedSubscription,
        sourceUri: 'https://sub.example/feeds/demo',
        authorizationStatus: AuthorizationStatus.authorized,
        trustTier: SourceTier.t2,
      );
      expect(s.credentialRef, isNull);

      final back = NodeSource.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
      );
      expect(back, s);
      expect(back.sourceType, SourceType.authorizedSubscription);
      expect(back.trustTier, SourceTier.t2);
    });

    test('unknown source type is a controlled error', () {
      final m = {
        'id': 'i', 'name': 'n', 'source_type': 'magic',
      };
      expect(() => NodeSource.fromJson(m),
          throwsA(isA<DomainModelException>()));
    });
  });

  group('NodeHealth / NodeRiskAssessment', () {
    test('health records validate ranges', () {
      expect(() => NodeHealth.record('n', reachable: true, latencyMs: -5),
          throwsA(isA<DomainModelException>()));
      expect(() => NodeHealth.record('n', reachable: true, packetLoss: 101),
          throwsA(isA<DomainModelException>()));

      final h = NodeHealth.record(
        'n',
        reachable: true,
        latencyMs: 42,
        packetLoss: 0.0,
      );
      expect(h.id, isNotEmpty);
      final back =
          NodeHealth.fromJson(jsonDecode(jsonEncode(h.toJson())) as Map<String, dynamic>);
      expect(back.latencyMs, 42);
    });

    test('risk levels keep unknown first-class', () {
      final r = NodeRiskAssessment.evaluate(
        'n',
        riskLevel: RiskLevel.unknown,
        reasons: {'info_missing': true},
      );
      expect(r.riskLevel, RiskLevel.unknown);
      expect(
        NodeRiskAssessment.fromJson(
          jsonDecode(jsonEncode(r.toJson())) as Map<String, dynamic>,
        ).riskLevel,
        RiskLevel.unknown,
      );
    });

    test('availability and risk stay in separate objects', () {
      // No field on NodeHealth references risk and vice versa.
      final h = NodeHealth.record('n', reachable: true);
      final r = NodeRiskAssessment.evaluate('n', riskLevel: RiskLevel.high);
      expect(h.toJson().keys, isNot(contains('risk_level')));
      expect(r.toJson().keys, isNot(contains('reachable')));
      expect(h.toJson().keys, isNot(contains('latency_ms')));
    });
  });

  group('ConnectionSession', () {
    test('begin/close duration', () {
      final start = DateTime.utc(2026, 11, 16, 3, 0);
      final s = ConnectionSession.begin('n', startedAt: start);
      expect(s.status, ConnectionStatus.active);
      final closed =
          s.closed(endedAt: start.add(const Duration(minutes: 12)), status: ConnectionStatus.success);
      expect(closed.durationSeconds, 720);
      expect(closed.id, s.id);
    });

    test('accepts DATABASE session_id naming', () {
      final m = {
        'session_id': 's1',
        'node_id': 'n',
        'started_at': '2026-11-16T03:00:00Z',
        'connection_status': 'success',
      };
      final s = ConnectionSession.fromJson(m);
      expect(s.id, 's1');
      expect(s.status, ConnectionStatus.success);
    });

    test('missing session id is a controlled error', () {
      expect(
        () => ConnectionSession.fromJson({'node_id': 'n'}),
        throwsA(isA<DomainModelException>()),
      );
    });
  });

  group('EngineStatus / EngineError', () {
    test('status round-trips', () {
      final s = EngineStatus(
        state: EngineLifecycleState.running,
        observedAt: DateTime.utc(2026, 11, 16),
        engineName: 'mihomo',
        engineVersion: 'x.y.z',
        platformDetails: {'tun_device': 'wintun0'},
      );
      final back = EngineStatus.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
      );
      expect(back.state, EngineLifecycleState.running);
      expect(back.platformDetails['tun_device'], 'wintun0');
    });

    test('error round-trips; lifecycle parse is strict', () {
      final e = EngineError(
        code: EngineErrorCodes.startupTimeout,
        message: 'mihomo did not report within 10s',
        retryable: true,
        platform: {'exit_code': null},
      );
      final back = EngineError.fromJson(
        jsonDecode(jsonEncode(e.toJson())) as Map<String, dynamic>,
      );
      expect(back.code, e.code);
      expect(back.retryable, isTrue);

      expect(
        () => EngineStatus.fromJson(
          {'state': 'flying', 'observed_at': '2026-11-16T00:00:00Z'}
        ),
        throwsA(isA<DomainModelException>()),
      );
    });
  });

  group('Ids', () {
    test('uuidv4 shape and uniqueness', () {
      final ids = List.generate(200, (_) => Ids.uuidv4());
      for (final id in ids) {
        expect(id, matches(RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      }
      expect(ids.toSet().length, 200);
    });
  });
}
