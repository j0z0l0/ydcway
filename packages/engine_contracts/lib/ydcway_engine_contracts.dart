/// ydcway engine contract (NW-003, TAD §3).
///
/// UI and domain code may depend on this package only — never on a
/// concrete engine implementation. Adapters live in engines/ and are
/// injected.
library ydcway_engine_contracts;

export 'src/engine_adapter.dart';
export 'src/engine_result.dart';
export 'src/capabilities.dart';
export 'src/mock_engine_adapter.dart';
