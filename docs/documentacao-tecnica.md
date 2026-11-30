# Rodapé — Documentação Técnica

Visão técnica do aplicativo: como o código está organizado, quais endpoints e serviços externos ele usa e o que ainda é simulado. Para a visão do produto, veja o [README](../README.md).

Todos os caminhos abaixo são relativos a `rodape-app/rodape/`.

## Sumário

1. [Arquitetura do front-end](#1-arquitetura-do-front-end)
2. [Navegação e controle de acesso](#2-navegação-e-controle-de-acesso)
3. [Offline-first e estado de rede](#3-offline-first-e-estado-de-rede)
4. [Endpoints utilizados](#4-endpoints-utilizados)
5. [APIs e serviços externos](#5-apis-e-serviços-externos)
6. [Configuração e execução](#6-configuração-e-execução)
7. [Testes](#7-testes)
8. [Estado atual e pendências](#8-estado-atual-e-pendências)

---

## 1. Arquitetura do front-end

O cliente é uma aplicação multiplataforma em **Flutter/Dart** (SDK `^3.13`). Há alvos para `android/`, `ios/`, `web/`, `windows/`, `macos/` e `linux/`. O backend é o **Supabase** (Auth, Postgres com PostgREST, Realtime, Storage e Edge Functions).

O código em `lib/` está dividido em camadas. As telas falam com os *services*, e os *services* falam com o Supabase, com o banco local ou com as APIs externas.

```
Telas (screens/) ──► Services (services/) ──► Supabase · SQLite local · APIs HTTP
      │                    │
  widgets/             models/
```

### 1.1 Ponto de entrada e tema

| Arquivo | Responsabilidade |
|---|---|
| `lib/main.dart` | Ponto de entrada da aplicação. `inicializarApp()` carrega o `.env`, abre o banco local, inicializa o Supabase, a conectividade (`Net`) e o cache. O arquivo também define as rotas nomeadas (`AppRoutes` + `onGenerateRoute`, com transição *fade*), decide a rota inicial pela sessão (`rotaInicialPelaSessao`) e contém o `RootShell` com as 5 abas. |
| `lib/theme/` | `app_colors.dart` (paleta: tinta, papel, lombadas e carimbos), `app_text_styles.dart` (Saira Condensed, IBM Plex Sans e IBM Plex Mono via `google_fonts`) e `app_theme.dart` (tema global). |

### 1.2 Telas (`lib/screens/`)

| Grupo | Arquivos |
|---|---|
| Abertura | `splash_screen.dart` |
| Onboarding e acesso | `onboarding_screen.dart`, `cep_step_screen.dart`, `nearby_books_step_screen.dart`, `phone_step_screen.dart`, `name_step_screen.dart`, `onboarding_complete_screen.dart` |
| Abas principais | `home_screen.dart`, `nearby_screen.dart`, `shelf_screen.dart`, `wishlist_screen.dart`, `profile_screen.dart` |
| Livros e exemplares | `book_details_screen.dart`, `exemplar_details_screen.dart`, `isbn_scanner_screen.dart` |
| Pedidos | `meus_pedidos_screen.dart`, `pedidos_recebidos_screen.dart` |
| Conta | `edit_profile_screen.dart`, `notifications_screen.dart`, `settings_screen.dart`, `legal_screen.dart` |
| Assinatura e checkout (`assinatura/`) | `assinatura_screen.dart` (planos), `forma_pagamento_screen.dart`, `pix_screen.dart`, `cartao_screen.dart`, `assinatura_confirmada_screen.dart`, `minha_assinatura_screen.dart` e `checkout_args.dart` (rotas e argumentos) |

`phone_step_screen.dart` cuida do cadastro e do login **por e-mail e senha**, incluindo a espera pela confirmação do e-mail. O telefone é coletado como dado do perfil e não pode estar em uso por outra conta.

### 1.3 Componentes (`lib/widgets/`)

- **Estrutura:** `rodape_header.dart`, `step_progress_header.dart`, `rodape_bottom_nav.dart`, `offline_banner.dart`, `rodape_notification.dart`.
- **Entrada e ação:** `rodape_button.dart` (variantes primary, accent e quiet), `rodape_text_field.dart`, `filter_chip_pill.dart`, `otp_input_field.dart`.
- **Livros:** `book_cover.dart`, `book_row.dart`, `carimbo_stamp.dart` (contagem de mãos: azul até a 4ª, vermelho da 5ª em diante), `status_badge.dart`.
- **Dados:** `credit_balance_card.dart`, `stat_indicator.dart`, `field_row.dart`, `section_label.dart`, `dashed_divider.dart`, `public_profile_badge.dart`.
- **Assinatura:** `assinatura_gate.dart` (bloqueio de acesso) e `checkout_widgets.dart` (cartões, opções de pagamento, faixa de lombadas e avisos).

### 1.4 Modelos de domínio (`lib/models/`)

`livro.dart`, `exemplar.dart` + `exemplar_status.dart`, `pedido.dart` + `pedido_status.dart`, `credito.dart`, `desejo.dart`, `roda.dart` + `roda_status.dart`, `profile.dart`, `address.dart`, `address_location.dart`, `coordinates.dart`, `notificacao.dart`, `onboarding_args.dart` e `assinatura.dart` (planos, status, cartão, Pix e erros de pagamento).

Estados usados no banco:

| Entidade | Estados |
|---|---|
| Exemplar | `disponivel` → `reservado` → `caminho` → `entregue` |
| Pedido | `pendente` → `aceito` → `a_caminho` → `entregue` (ou `cancelado`) |
| Assinatura | `pendente`, `teste`, `ativa`, `pausada`, `cancelada`, `expirada` |

`lib/helpers/models/` guarda modelos **legados** da primeira versão mockada do app (`book.dart`, `book_status.dart`, `cep_info.dart`, `circulation_entry.dart`, `credit_transaction.dart`, `delivery_request.dart`, `user_profile.dart`, `onboarding_args.dart`, `app_notification.dart`).

### 1.5 Serviços, persistência e utilitários

| Pasta / arquivo | Responsabilidade |
|---|---|
| `services/auth_service.dart` | Perfil logado em memória (`perfilNotifier`). |
| `services/profile_service.dart` | Criação e edição do perfil, frete máximo, modalidades de entrega e checagem de telefone disponível. |
| `services/livro_service.dart` | Busca do livro por ISBN (catálogo próprio, depois a Edge Function `consultar-livro`) e procura de capa em fontes externas. |
| `services/exemplar_service.dart` | Cadastro, edição e remoção de exemplares, busca de exemplares próximos e fotos (Storage). |
| `services/estante_service.dart` | `EstanteStore`: estante e pedidos do usuário com cache local, prazo máximo por busca e atualização em tempo real (Realtime). |
| `services/pedido_service.dart` | Criar, cancelar e avançar pedidos via funções SQL (RPC). |
| `services/desejo_service.dart` | Lista de desejos *offline-first* com fila de sincronização. |
| `services/credito_service.dart` | Histórico de créditos. |
| `services/notificacao_service.dart` | Listar notificações e marcar todas como lidas. |
| `services/cep_service.dart` | Consulta de CEP (BrasilAPI). |
| `services/location_service.dart` | Localização do aparelho (`geolocator`). |
| `services/reverse_geocoding_service.dart` | Coordenadas → endereço (Nominatim/OpenStreetMap). |
| `services/net_service.dart` | `Net`: estado de conexão (`internet_connection_checker_plus`). |
| `services/assinatura_service.dart` | Estado da assinatura, regra de acesso e ações de checkout. |
| `services/pagamento/` | Interface `PagamentoGateway` com duas implementações: `MockPagamentoGateway` (padrão) e `MercadoPagoGateway`. |
| `data/local_db.dart` | Banco SQLite local (`sqflite`; `sqflite_common_ffi` no desktop). |
| `data/legal_texts.dart` | Textos dos termos de uso e da política de privacidade. |
| `helpers/auth_helper.dart` | Cadastro e login por e-mail (Supabase Auth), reenvio da confirmação e logout (limpa a sessão, o cache da estante e a assinatura). |
| `helpers/helper_pref.dart` | Wrapper do `SharedPreferences`. |
| `helpers/input_formatters.dart` | Máscaras (CEP, telefone, cartão, validade, CPF) e validadores (Luhn, validade, CPF, bandeira). |
| `extensions/` | `datetime_extensions.dart` e `string_extensions.dart`. |

### 1.6 Assets

- `lib/assets/images/`: capas locais usadas como exemplo (`duna.jpg`, `torto arado.jpg`, `vidas secas.jpg` etc.), além de `app-icon.png`, `logo.png` e `splash.png`.
- `assets/branding/`: `logo-transparente.png` (estante vazia e tela de assinatura) e `app-icon-padded.png` (ícone adaptativo do Android).
- O ícone e a splash nativa são gerados com `dart run flutter_launcher_icons` e `dart run flutter_native_splash:create`.

---

## 2. Navegação e controle de acesso

**Rotas** (`AppRoutes` em `main.dart` e `CheckoutRoutes` em `screens/assinatura/checkout_args.dart`):

```
/splash → /  (abertura)
  ├─ "Começar"        → /cep → /nearby-books → /phone → /name → /onboarding-complete → /home
  └─ "Já tenho conta" → /phone (login) → /home

/home  = AssinaturaGate(RootShell)   — abas: Início · Perto · Estante · Desejos · Perfil
/assinatura → /assinatura/pagamento → /assinatura/pix | /assinatura/cartao → /assinatura/confirmada
/assinatura/minha   (Configurações › Assinatura)
```

- **Rota inicial:** `rotaInicialPelaSessao()` lê a sessão do Supabase. Sem sessão, abre a abertura. Com sessão mas sem perfil, retoma em `/name`. Com perfil, sincroniza a assinatura e abre `/home`.
- **Confirmação de e-mail:** o link abre o app pelo esquema `com.example.rodape://login-callback/`. O deep linking nativo do Flutter fica desligado para que a URL não seja empilhada como rota. A tela de cadastro conclui sozinha: ela escuta `onAuthStateChange` e reconfere a confirmação a cada 15 s.
- **Assinatura:** `AssinaturaGate` envolve `/home`. Sem teste ativo ou assinatura em dia, mostra `AssinaturaScreen` no lugar do app, e reconsulta o status quando o app volta do segundo plano. O acesso fica liberado com status `teste` ou `ativa`, ou com `cancelada` até a data paga (`acessoAte`). O teste é de 30 dias, um por conta. Os planos são mensal (R$ 14,90) e anual (R$ 149,00).

---

## 3. Offline-first e estado de rede

### 3.1 Conectividade

`Net.i` (`services/net_service.dart`) é um `ChangeNotifier` que acompanha a conexão. O `OfflineBanner` (`widgets/offline_banner.dart`) mostra a faixa "sem conexão", e as telas consultam `Net.i.online` antes de ações que exigem rede, exibindo `Net.falhaMsg` quando falham.

### 3.2 Lista de desejos (SQLite + fila)

O banco local (`data/local_db.dart`) tem três tabelas:

| Tabela | Conteúdo |
|---|---|
| `livros` | Cópia local do catálogo usado pela lista (título, autor, ISBN, capa, cor da lombada). |
| `desejos` | Lista de desejos do usuário, com `posicao`. |
| `fila` | Alterações pendentes, em ordem (`seq`), com `op` (`upsert` ou `delete`) e `payload` em JSON. |

Funcionamento do `DesejoService`:

1. **Leitura:** a tela sempre lê do SQLite. Se o banco local estiver vazio, a primeira leitura baixa os dados do Supabase.
2. **Escrita** (adicionar, remover, reordenar): numa mesma transação, grava no SQLite e enfileira a operação. Em seguida tenta sincronizar.
3. **`sync()`** roda quando há conexão e nenhuma outra sincronização está em andamento:
   - envia a fila **um item por vez, na ordem**. O `id` do desejo é gerado no aparelho (`uuid`), então reenviar um `upsert` não duplica o registro;
   - item aceito ou recusado pelo servidor sai da fila. O recusado é descartado para não travar a fila;
   - por fim, baixa a lista oficial e só substitui a cópia local **se nada novo entrou na fila** durante o envio.
4. `DesejoService.versao` (`ValueNotifier`) avisa as telas para recarregar.

### 3.3 Estante e pedidos (cache + Realtime)

`EstanteStore` (`services/estante_service.dart`) guarda no `SharedPreferences` (prefixo `estante_cache_v1_`) a última estante e os pedidos do usuário. A tela abre com o cache na hora e atualiza em segundo plano. Toda busca tem tempo limite e nunca deixa a tela presa em carregamento. Um canal Realtime (`estante-<userId>`) escuta mudanças em `pedidos` e invalida o cache.

---

## 4. Endpoints utilizados

### 4.1 Supabase — tabelas (PostgREST)

| Tabela | Operações | Onde |
|---|---|---|
| `profiles` | select, insert, update; busca por telefone | `profile_service.dart` |
| `livros` | select por ISBN, insert, update de capa | `livro_service.dart` |
| `exemplares` | select (por livro, por dono, próximos), insert, update, delete | `exemplar_service.dart`, `estante_service.dart` |
| `fotos_exemplares` | select, insert, delete | `exemplar_service.dart` |
| `pedidos` | select (feitos e recebidos) | `exemplar_service.dart`, `estante_service.dart`, `pedido_service.dart` |
| `desejos` | select, upsert, insert, delete | `desejo_service.dart` |
| `creditos` | select (histórico) | `credito_service.dart` |
| `notificacoes` | select, update (marcar como lidas) | `notificacao_service.dart` |

### 4.2 Supabase — funções SQL (RPC)

| Função | Parâmetros | O que faz |
|---|---|---|
| `criar_pedido` | `p_exemplar`, `p_solicitante`, `p_modalidade_entrega` (`uber` ou `transportadora`) | Valida o usuário autenticado, o saldo, a disponibilidade do exemplar e se o dono aceita a modalidade. Cria o pedido `pendente`, reserva o exemplar e notifica as duas partes. Retorna o `id` do pedido. Definida em `supabase/migrations/20261129170000_modalidade_entrega.sql`. |
| `cancelar_pedido` | `p_pedido`, `p_usuario` | Cancela o pedido e devolve o crédito. |
| `avancar_pedido` | `p_pedido`, `p_usuario`, `p_novo` (`aceito`, `a_caminho` ou `entregue`) | Avança o status do pedido. |
| `telefone_disponivel` | `p_telefone` | Retorna `true` se nenhum perfil usa o número; compara só os dígitos. Roda como `security definer` e devolve apenas o booleano. Definida em `20261122000000_telefone_disponivel.sql`, que também cria o índice único de telefone. |

`cancelar_pedido` e `avancar_pedido` existem no banco do projeto, mas suas definições **não estão versionadas** em `supabase/migrations/`.

### 4.3 Supabase — Auth, Storage, Realtime e Edge Functions

| Recurso | Uso |
|---|---|
| Auth | `signUp` (com `emailRedirectTo`), `signInWithPassword`, `resend` (reenviar confirmação), `signOut`, `onAuthStateChange`. |
| Storage | Bucket `fotos-exemplares` (upload, URL pública e remoção das fotos dos exemplares). |
| Realtime | Canais `estante-<userId>` (tabela `pedidos`) e `wishlist-exemplares-<userId>` (novos exemplares de livros desejados). |
| Edge Function `consultar-livro` | Chamada por `livro_service.dart` com `{ isbn }`. Consulta o Google Books e devolve `items`. **O código não está no repositório.** |
| Edge Function `gerenciar-pedido` | `supabase/functions/gerenciar-pedido/index.ts` (Deno). Recebe `POST { acao, pedido_id }`, com `acao` em `aceitar`, `recusar`, `enviar` ou `confirmar_entrega`. Hoje é um **esqueleto**: valida a entrada, exige a chave *secret* e responde sem alterar o banco. O app não a chama; os pedidos avançam pelas RPCs acima. |
| `criar-pagamento`, `webhook-mercadopago`, `cancelar-pedido` | Declaradas em `supabase/config.toml`, mas **sem código** no repositório. |

### 4.4 Backend de assinaturas (contrato previsto)

Com `MP_MODO=api`, o `MercadoPagoGateway` espera um backend em `ASSINATURA_API_URL` (pensado como a Edge Function `assinaturas`), autenticado com o JWT do Supabase:

| Método e rota | Uso |
|---|---|
| `GET /atual` | Assinatura do usuário e se o teste já foi usado. |
| `POST /cartao` | Cria a assinatura (*preapproval*) com o token do cartão. |
| `POST /pix` | Inicia o Pix Automático e retorna o QR code e o código copia-e-cola. |
| `POST /{id}/cancelar` | Cancela a assinatura. |

O backend guarda o *Access Token* do Mercado Pago e recebe os webhooks. O contrato completo está documentado no topo de `lib/services/pagamento/mercado_pago_gateway.dart`. **Esse backend ainda não existe**; hoje o app usa o gateway simulado.

---

## 5. APIs e serviços externos

| Serviço | Endpoint | Uso |
|---|---|---|
| **Supabase** | `SUPABASE_URL` do `.env` | Auth, banco, Storage, Realtime e Edge Functions. |
| **BrasilAPI** | `GET https://brasilapi.com.br/api/cep/v2/{cep}` | Endereço e coordenadas a partir do CEP (`cep_service.dart`). |
| **Nominatim (OpenStreetMap)** | `GET https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=..&lon=..` | Endereço a partir da localização do aparelho (`reverse_geocoding_service.dart`). |
| **Google Books** | via Edge Function `consultar-livro`; capas em `https://books.google.com/books/content?vid=ISBN{isbn}&printsec=frontcover&img=1&zoom=1` | Dados do livro e capa. |
| **Leitura** | `https://simpleset.leitura.com.br/capas/{isbn}.jpg` | Capa alternativa, testada com `HEAD`. |
| **Open Library Covers** | `https://covers.openlibrary.org/b/isbn/{isbn}-L.jpg?default=false` | Última alternativa de capa. |
| **Mercado Pago** | `POST https://api.mercadopago.com/v1/card_tokens?public_key=..`; `GET https://api.mercadopago.com/v1/payment_methods/search?bins=..` | Tokenização do cartão no aparelho e identificação da bandeira. Só no modo `api`. |

**Recursos do aparelho:**

| Pacote | Uso |
|---|---|
| `mobile_scanner` | Leitura do código de barras (ISBN) em `isbn_scanner_screen.dart`. |
| `image_picker` | Fotos do exemplar. |
| `geolocator` | Localização no passo do CEP. |
| `sqflite` / `sqflite_common_ffi` | Banco local. |
| `shared_preferences` | Preferências e caches. |
| `internet_connection_checker_plus` | Estado da rede. |

---

## 6. Configuração e execução

Crie `rodape-app/rodape/.env`. Ele já está no `.gitignore`; **nunca** versione as chaves.

```env
SUPABASE_URL=https://<projeto>.supabase.co
SUPABASE_KEY=<publishable/anon key>

# Opcional — pagamento real (sem estas variáveis o app usa o gateway simulado)
MP_MODO=api
MP_PUBLIC_KEY=<public key do Mercado Pago>
ASSINATURA_API_URL=https://<projeto>.supabase.co/functions/v1/assinaturas
```

```bash
cd rodape-app/rodape
flutter pub get
flutter run -d chrome     # ou -d windows / um dispositivo Android
flutter analyze
flutter test
flutter build web --release
```

**Simulador de pagamento** (`MockPagamentoGateway`):
- o estado fica no `SharedPreferences`;
- o Pix é autorizado sozinho após 12 s;
- os nomes de titular `OTHE`, `FUND` e `CALL` simulam cartão recusado.

---

## 7. Testes

| Arquivo | Cobertura |
|---|---|
| `test/assinatura_test.dart` | Validadores de cartão e CPF, regra de acesso, mapeamento de status do Mercado Pago e cenários do gateway simulado (cartão aprovado e recusado, Pix, cancelamento, teste único). |
| `test/estante_store_test.dart` | Cache, tempo limite e atualização da `EstanteStore`. |
| `test/widget_test.dart` | Teste de fumaça do app. |

---

## 8. Estado atual e pendências

**Simulado hoje:**
- pagamento da assinatura (gateway mock);
- cálculo de frete e entregas por Uber ou transportadora (só a escolha da modalidade é registrada);
- Edge Function `gerenciar-pedido` (esqueleto).

**Código legado sem uso** (pode ser removido):
- `helpers/dio.dart` (`DioClient`, `https://api.rodape.app`);
- `helpers/mocks/`;
- `helpers/models/`;
- `widgets/otp_input_field.dart`;
- duplicatas antigas `data/net_service.dart` e `data/offline_banner.dart` (as versões em uso ficam em `services/` e `widgets/`);
- login com Google (`signInWithGoogle` em `auth_helper.dart`), que existe mas não está ligado a nenhuma tela.

**Pendências:**
1. Aplicar no Supabase a migration `20261122000000_telefone_disponivel.sql`. Depois, restringir o RLS de `profiles`, que hoje pode ser lido sem login.
2. Versionar em `supabase/migrations/` as funções `cancelar_pedido` e `avancar_pedido`, além da Edge Function `consultar-livro`.
3. Implementar o backend de assinaturas: *preapproval* no Mercado Pago, Pix Automático, webhooks e aviso antes da 1ª cobrança. Depois, ativar `MP_MODO=api`.
4. Integrar uma API de entregas (Uber ou Mercado Livre) para calcular o frete e fazer as entregas.
5. Completar ou remover `gerenciar-pedido` e as funções declaradas sem código no `config.toml`.
