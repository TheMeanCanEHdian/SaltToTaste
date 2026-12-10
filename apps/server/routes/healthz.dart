import 'package:dart_frog/dart_frog.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/http/method_guard.dart';

/// Liveness probe: `GET /healthz` -> `200 {"status": "ok", "setup_required":
/// bool}`. No auth — `setup_required` tells a fresh client to show the
/// first-run setup screen (it only reveals whether the instance is claimed).
/// `HEAD /healthz` answers the same without a body (v138, 2026-12-09: what a
/// proxy's health check sends).
Response onRequest(RequestContext context) {
  requireMethods(context, {HttpMethod.get, HttpMethod.head});
  return Response.json(
    body: {
      'status': 'ok',
      'setup_required': context.read<SaltDatabase>().userCount() == 0,
    },
  );
}
