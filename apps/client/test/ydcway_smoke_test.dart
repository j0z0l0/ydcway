// NW-001 / Stage 0 acceptance: the app can read the shared node data model
// from plain JSON fixtures and drive the engine through the contract.
import 'dart:convert';
import 'dart:io';

import 'package:ydcway_domain/ydcway_domain.dart';
import 'package:ydcway_engine_contracts/ydcway_engine_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads shared node model from repo fixtures (vless + wireguard)', () {
    final vlessJson =
        File('../../tests/fixtures/node_vless.json').readAsStringSync();
    final wgJson =
        File('../../tests/fixtures/node_wireguard.json').readAsStringSync();

    final vless =
        Node.fromJson(jsonDecode(vlessJson) as Map<String, dynamic>);
    expect(vless.protocol, Protocol.vless);
    expect(vless.sourceTier, SourceTier.t1);
    expect(vless.serverPort, 443);
    expect(vless.protocolDetails['flow'], 'xtls-rprx-vision');

    final wg = Node.fromJson(jsonDecode(wgJson) as Map<String, dynamic>);
    expect(wg.protocol, Protocol.wireguard);
    expect(wg.serverPort, 51820);

    // Round-trip stability: the model we read is the model we write back.
    expect(
      jsonEncode(Node.fromJson(jsonDecode(jsonEncode(vless))
        as Map<String, dynamic>)),
      jsonEncode(vless),
    );
  });

  test('mock engine drives the full lifecycle for UI-independent tests',
      () async {
    final engine = MockEngineAdapter();
    final init = await engine.initialize();
    expect(init.success, isTrue);
    expect(init.value!.supports(Protocol.vless), isTrue);
    expect(init.value!.supports(Protocol.wireguard), isTrue);

    final start = await engine.start({'config_ref': 'local://fixture-vless'});
    expect(start.success, isTrue);
    final status = await engine.getStatus();
    expect(status.value!.state, EngineLifecycleState.running);

    final stop = await engine.stop();
    expect(stop.success, isTrue);
    await engine.dispose();
  });
}
