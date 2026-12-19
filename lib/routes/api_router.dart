import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../modules/animais/animais_routes.dart';
import '../modules/inseminacoes/inseminacoes_routes.dart';
import '../modules/insumos/insumos_routes.dart';
import '../modules/producao_leite/producao_leite_routes.dart';

Router buildApiRouter() {
  final router = Router()
    ..get(
      '/',
          (Request req) => Response.ok('API Diepe Register rodando com sucesso!'),
    );

  registerAnimaisRoutes(router);
  registerInsumosRoutes(router);
  registerProducaoLeiteRoutes(router);
  registerInseminacoesRoutes(router);

  return router;
}