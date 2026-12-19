import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../modules/animais/animais_routes.dart';

/// Constrói o [Router] principal da API, centralizando o registro de todos os módulos REST.
Router buildApiRouter() {
  final router = Router()
    ..get(
      '/',
      (Request req) => Response.ok('API Diepe Register rodando com sucesso!'),
    );

  // Módulo de Animais (/animais)
  registerAnimaisRoutes(router);

  // Próximos módulos REST (descomentar/registrar conforme implementação):
  // registerInsumosRoutes(router);       // /insumos
  // registerProducaoLeiteRoutes(router); // /producao-leite
  // registerInseminacoesRoutes(router);  // /inseminacoes

  return router;
}
