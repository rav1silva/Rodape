# Rodapé — Documentação Técnica

Visão técnica do aplicativo: como o código está organizado, quais endpoints e serviços externos ele usa e o que ainda é simulado. Para a visão do produto, veja o [README](../README.md).

O Rodapé é um app de economia circular de livros físicos: *todo livro merece outro leitor*. A seção [5.6](#56-economia-circular-no-modelo-de-dados) mostra como o modelo de dados sustenta essa circulação e a liga às ODS 4, 10 e 12.

Todos os caminhos abaixo são relativos a `rodape-app/rodape/`.

## Sumário

1. [Arquitetura do front-end](#1-arquitetura-do-front-end)
2. [Navegação e controle de acesso](#2-navegação-e-controle-de-acesso)
3. [Offline-first e estado de rede](#3-offline-first-e-estado-de-rede)
4. [Banco de dados e modelo relacional](#4-banco-de-dados-e-modelo-relacional)
5. [Regras de negócio](#5-regras-de-negócio)
6. [Endpoints utilizados](#6-endpoints-utilizados)
7. [APIs e serviços externos](#7-apis-e-serviços-externos)
8. [Configuração e execução](#8-configuração-e-execução)
9. [Testes](#9-testes)
10. [Estado atual e pendências](#10-estado-atual-e-pendências)
11. [Glossário](#11-glossário)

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
| `services/pedido_service.dart` | Criar e avançar pedidos via funções SQL (RPC); abrir ou retomar o checkout do frete (`criar-pagamento`), cancelar pedidos (`cancelar-pedido`) e ler o status do pagamento em `pagamentos`. |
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
- **Assinatura:** `AssinaturaGate` envolve `/home`. Sem teste ativo ou assinatura em dia, mostra `AssinaturaScreen` no lugar do app, e reconsulta o status quando o app volta do segundo plano. O acesso fica liberado com status `teste` ou `ativa`, ou com `cancelada` até a data paga (`acessoAte`). O teste é de 30 dias, um por conta. Os planos são mensal (R$ 7,90) e anual (R$ 59,90, o equivalente a R$ 4,99/mês).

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

## 4. Banco de dados e modelo relacional

O banco é PostgreSQL gerenciado pelo Supabase. O diagrama abaixo foi montado a partir dos campos que os modelos do app (`lib/models/`) leem e gravam. Por isso é um **modelo lógico**: colunas que o app não usa podem existir no banco sem aparecer aqui. Para uma especificação física exata, confira o schema vigente no painel do Supabase.

```mermaid
erDiagram
    profiles ||--o{ exemplares : "é dono (dono_id)"
    profiles ||--o{ desejos : "deseja (user_id)"
    profiles ||--o{ pedidos : "solicita (solicitante_id)"
    profiles ||--o{ pedidos : "recebe pedido (destinatario_id)"
    profiles ||--o{ creditos : "movimenta (user_id)"
    profiles ||--o{ notificacoes : "recebe (user_id)"
    livros ||--o{ exemplares : "tem cópias (livro_id)"
    livros ||--o{ desejos : "é desejado (livro_id)"
    exemplares ||--o{ fotos_exemplares : "tem fotos (exemplar_id)"
    exemplares ||--o{ pedidos : "é pedido (exemplar_id)"
    rodas |o--o{ pedidos : "agrupa (roda_id)"
    pedidos ||--o{ pagamentos : "frete pago por (pedido_id)"

    profiles {
        uuid id PK
        uuid auth_user_id "auth.users"
        text nome
        text sobrenome
        text telefone "único (só dígitos)"
        text cep
        text rua
        text numero
        text complemento
        float latitude
        float longitude
        text localizacao_origem "gps | cep"
        int saldo_credito
        date validade_credito
        numeric frete_maximo
        bool aceita_uber
        bool aceita_transportadora
        int entregues
        int recebidos
        int rodas
        timestamptz created_at
    }
    livros {
        uuid id PK
        text isbn
        text titulo
        text autor
        text descricao
        text capa_url
        text cor_lombada
    }
    exemplares {
        uuid id PK
        uuid livro_id FK
        uuid dono_id FK
        text estado_conservacao
        text status "disponivel | reservado | caminho | entregue"
        int maos
        int creditos "custo; padrão 1"
        float distancia
        numeric frete
    }
    fotos_exemplares {
        uuid id PK
        uuid exemplar_id FK
        text url "bucket fotos-exemplares"
        timestamptz created_at
    }
    desejos {
        uuid id PK "gerado no aparelho"
        uuid user_id FK
        uuid livro_id FK
        int posicao
    }
    pedidos {
        uuid id PK
        uuid exemplar_id FK
        uuid solicitante_id FK
        uuid destinatario_id FK
        uuid roda_id FK
        text status "pendente | aceito | a_caminho | entregue | cancelado"
        int creditos_reservados
        numeric frete
        text modalidade_entrega "uber | transportadora"
        text status_pagamento
        date previsao_entrega
        text nota
        timestamptz created_at
    }
    creditos {
        uuid id PK
        uuid user_id FK
        int valor "+ ganho / - uso"
        text descricao
        timestamptz created_at
    }
    notificacoes {
        uuid id PK
        uuid user_id FK
        text tipo
        text titulo
        text mensagem
        bool urgente
        bool lida
        text icone
        text cor
        timestamptz created_at
    }
    rodas {
        uuid id PK
        text status
    }
    pagamentos {
        uuid id PK
        uuid pedido_id FK
        text provedor "mercado_pago"
        numeric valor
        text status "pendente | aprovado | recusado"
        text provedor_pagamento_id "id da Order"
        text referencia_externa
        text checkout_url
        timestamptz updated_at
    }
```

### 4.1 Entidades

| Tabela | Papel | Observações |
|---|---|---|
| `profiles` | Perfil do usuário | Ligado ao Supabase Auth por `auth_user_id`. Guarda endereço (CEP, rua, número, complemento), coordenadas e a origem da localização (`gps` ou `cep`), além do saldo de créditos, do frete máximo e das modalidades de entrega aceitas. O telefone é único, comparando só os dígitos (índice da migration `telefone_disponivel`). |
| `livros` | Catálogo bibliográfico | Uma linha por obra (ISBN). Compartilhado por todos os usuários. |
| `exemplares` | Cópia física individual | Pertence a um dono e a um livro. Guarda o estado de conservação, o status no fluxo de troca, a contagem de mãos e o custo em créditos. |
| `fotos_exemplares` | Fotos de uma cópia | Várias por exemplar. O arquivo fica no bucket público `fotos-exemplares` e a tabela guarda a URL pública. |
| `desejos` | Lista de desejos | Um livro por usuário, com `posicao` para a ordem. O `id` é gerado no aparelho por causa da sincronização offline. |
| `pedidos` | Solicitação de um exemplar | Liga o exemplar, quem pediu (`solicitante_id`) e o dono (`destinatario_id`). Guarda os créditos reservados, o frete e a modalidade de entrega. |
| `creditos` | Histórico de créditos | Lançamentos exibidos no Perfil. |
| `notificacoes` | Avisos ao usuário | Criadas pelo banco (por exemplo, em `criar_pedido`). O app lista e marca como lidas. |
| `pagamentos` | Pagamento do frete de um pedido | Uma tentativa por pedido no Mercado Pago: `valor`, `status` (`pendente`, `aprovado` ou `recusado`), `provedor` (`mercado_pago`), `provedor_pagamento_id` (id da Order), `referencia_externa` e `checkout_url`. Escrita só pelas Edge Functions (seção 6.4); o app apenas lê o status. **A definição não está versionada** em `supabase/migrations/`. |
| `rodas` | Agrupamento de pedidos | Referenciada por `pedidos.roda_id`. O fluxo de rodas ainda não foi portado para o app. |

As tabelas locais (SQLite) e o estado da assinatura (por enquanto no `SharedPreferences`, pelo gateway simulado) não fazem parte deste banco; veja as seções 3 e 2.

---

## 5. Regras de negócio

### 5.1 Créditos

- **1 crédito por exemplar.** O custo fica em `exemplares.creditos`, com padrão 1.
- **Ganhar:** quem entrega um livro a quem pediu ganha +1 crédito quando a entrega é concluída.
- **Usar:** `criar_pedido` confere o saldo (`profiles.saldo_credito`) e reserva o custo em `pedidos.creditos_reservados`.
- **Devolver:** `cancelar_pedido` devolve o crédito reservado.
- O histórico fica em `creditos`.
- Os créditos não têm valor em dinheiro. O que é cobrado em dinheiro é a **assinatura** do app (seção 2) e o **frete**, pago por quem resgata pelo checkout do Mercado Pago (seção 6.4).

### 5.2 Pedidos e disponibilidade

- Só é possível pedir um exemplar `disponivel`, de outro usuário, com uma modalidade de entrega que o dono aceite (`aceita_uber` / `aceita_transportadora`). Tudo isso é validado dentro de `criar_pedido`.
- Ao criar o pedido, o exemplar passa para `reservado`, e o dono e o solicitante recebem uma notificação.
- O pedido segue `pendente` → `aceito` → `a_caminho` → `entregue` pela função `avancar_pedido`, ou vai para `cancelado` por `cancelar_pedido`.
- **Frete:** logo após criar o pedido, o app abre o checkout do Mercado Pago para pagar o frete (seção 6.4). Enquanto o pedido está `pendente`, o pagamento pode ser retomado em **Meus pedidos › Pagar frete / Retomar checkout**. Com o pagamento aprovado, o pedido mostra "Frete pago! Aguardando aceitação do dono.". O valor é fixo em **R$ 10,00** para demonstração (`v_frete` em `criar_pedido`, migration `20261130190000_frete_fixo_demo.sql`).
- **Cancelamento com frete:** se o frete ainda não foi pago, a Order é cancelada no Mercado Pago e só então o crédito é devolvido. Se o frete já foi pago, o cancelamento é bloqueado até que o reembolso seja tratado.
- O pedido aponta para uma **cópia específica**: o usuário escolhe o exemplar, não só o título.

### 5.3 Apresentação

| Tela | Regra |
|---|---|
| Início | Os livros desejados são agrupados por título. A "próxima ação" avisa quando um livro da lista está disponível por perto. |
| Perto de você | Cada exemplar disponível aparece individualmente, mesmo com várias cópias do mesmo título. Filtros: **Só minha lista**, **Até 3 km** e **Bom ou melhor** (conservação bom, excelente ou novo). O serviço também aceita filtrar por frete máximo. |
| Estante | Todos os exemplares do usuário aparecem individualmente. |
| Lista de desejos | Cada título aparece uma vez. Ao abrir um título, o usuário escolhe entre as cópias disponíveis (dono, conservação, distância, frete e fotos) e o pedido vai para a cópia escolhida. |
| Fotos do exemplar | Miniaturas com galeria em tela cheia. Sem fotos, mostra "Este exemplar não tem fotos."; falhas de carregamento são tratadas. |

### 5.4 Cadastro

- Login por e-mail e senha, com confirmação por e-mail.
- Endereço: CEP (BrasilAPI) ou GPS (com geocodificação reversa). **Rua** e **número** são obrigatórios; complemento é opcional.
- O telefone não pode estar em uso por outra conta. Isso é conferido antes do `signUp`, de novo após a confirmação do e-mail e antes de gravar o perfil; o índice único no banco é a garantia final.

### 5.5 Assinatura e precificação

Os planos estão em `models/assinatura.dart` (`PlanoAssinatura.mensal` e `PlanoAssinatura.anualPlano`). A tela de planos calcula a partir desses valores o desconto do anual e o "equivale a R$ X/mês".

| Plano | Id | Valor | Cobrança |
|---|---|---|---|
| Mensal | `rodape-mensal` | R$ 7,90 | a cada mês |
| Anual | `rodape-anual` | R$ 59,90 (R$ 4,99/mês) | à vista, a cada 12 meses |

- **Teste grátis:** 30 dias, um por conta, na primeira assinatura.
- **Frete:** fica fora da assinatura. Quem resgata paga o envio pelo checkout do Mercado Pago (seção 6.4), e o Rodapé não lucra nem subsidia o frete.
- **Custos previstos por assinatura (~12%):** gateway de pagamento ~4% (Mercado Pago: Pix 0,99%; cartão de 3,99% a 4,98%, conforme o prazo de recebimento) e servidor ~8% (reserva para banco, fotos dos exemplares e back-end no Supabase). A margem operacional prevista é de 88%: R$ 6,95 por mês no plano mensal e R$ 52,71 no anual.
- **Gateway:** um gateway com tarifa fixa por cobrança encarece demais o plano de R$ 7,90. Por isso a integração escolhida é o Mercado Pago, que cobra só percentual: ela já está em uso no frete (seção 6.4) e prevista para a assinatura (seção 6.5).
- **Fora da conta:** impostos (Simples Nacional, a partir de 6%) e a taxa de 15% das lojas, caso a assinatura seja vendida dentro do app pela Apple ou pelo Google.

A justificativa dos preços, a projeção de receita e a estratégia de divulgação estão no [README](../README.md#21-modelo-de-assinatura-e-precificação) e na [apresentação de divulgação e monetização](divulgacao/Rodape_Modelo_de_Assinatura_e_Precificacao.pptx).

### 5.6 Economia circular no modelo de dados

O Rodapé aplica a economia circular à leitura. O lema é *todo livro merece outro leitor*: cada exemplar físico deve continuar circulando em vez de parar na estante. O código sustenta isso de cinco formas:

| Princípio | Como o app implementa |
|---|---|
| Reuso, não compra nova | O catálogo vem só dos `exemplares` cadastrados pelos usuários (ISBN pelo `isbn_scanner_screen.dart`). Não há estoque próprio nem venda de livro novo. |
| Cópia rastreada individualmente | O pedido aponta para uma cópia específica (seção 5.2). Cada exemplar tem dono, estado de conservação, fotos e histórico próprios. |
| Contagem de mãos | `exemplares` guarda quantos leitores já tiveram aquela cópia. O `carimbo_stamp.dart` exibe o número: azul até a 4ª mão, vermelho da 5ª em diante. |
| Corrente contínua | O crédito (seção 5.1) separa o ato de entregar do ato de resgatar. O exemplar segue adiante sem depender de uma troca que feche dos dois lados. |
| Circulação local | O filtro **Até 3 km** e a ordenação por distância priorizam exemplares próximos, o que encurta a entrega. |

**ODS atendidas.** A contagem de mãos é o indicador direto da **ODS 12** (Meta 12.5, reuso). O acesso a partir de R$ 4,99/mês, sem compra de livro novo, apoia a **ODS 10** (Meta 10.2) e a **ODS 4** (acesso à leitura). Uma próxima etapa é agregar essa contagem em métricas de impacto: exemplares reaproveitados e média de leitores por cópia. O apelo completo está no [README](../README.md#4-economia-circular-todo-livro-merece-outro-leitor).

---

## 6. Endpoints utilizados

### 6.1 Supabase — tabelas (PostgREST)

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

### 6.2 Supabase — funções SQL (RPC)

| Função | Parâmetros | O que faz |
|---|---|---|
| `criar_pedido` | `p_exemplar`, `p_solicitante`, `p_modalidade_entrega` (`uber` ou `transportadora`) | Valida o usuário autenticado, o saldo, a disponibilidade do exemplar e se o dono aceita a modalidade. Cria o pedido `pendente`, reserva o exemplar e notifica as duas partes. Retorna o `id` do pedido. Definida em `supabase/migrations/20261129170000_modalidade_entrega.sql`. |
| `cancelar_pedido` | `p_pedido`, `p_usuario` | Cancela o pedido e devolve o crédito. |
| `avancar_pedido` | `p_pedido`, `p_usuario`, `p_novo` (`aceito`, `a_caminho` ou `entregue`) | Avança o status do pedido. |
| `telefone_disponivel` | `p_telefone` | Retorna `true` se nenhum perfil usa o número; compara só os dígitos. Roda como `security definer` e devolve apenas o booleano. Definida em `20261122000000_telefone_disponivel.sql`, que também cria o índice único de telefone. |

`cancelar_pedido` e `avancar_pedido` existem no banco do projeto, mas suas definições **não estão versionadas** em `supabase/migrations/`.

### 6.3 Supabase — Auth, Storage, Realtime e Edge Functions

| Recurso | Uso |
|---|---|
| Auth | `signUp` (com `emailRedirectTo`), `signInWithPassword`, `resend` (reenviar confirmação), `signOut`, `onAuthStateChange`. |
| Storage | Bucket `fotos-exemplares` (upload, URL pública e remoção das fotos dos exemplares). |
| Realtime | Canais `estante-<userId>` (tabela `pedidos`) e `wishlist-exemplares-<userId>` (novos exemplares de livros desejados). |
| Edge Function `consultar-livro` | Chamada por `livro_service.dart` com `{ isbn }`. Consulta o Google Books e devolve `items`. **O código não está no repositório.** |
| Edge Function `gerenciar-pedido` | `supabase/functions/gerenciar-pedido/index.ts` (Deno). Recebe `POST { acao, pedido_id }`, com `acao` em `aceitar`, `recusar`, `enviar` ou `confirmar_entrega`. Hoje é um **esqueleto**: valida a entrada, exige a chave *secret* e responde sem alterar o banco. O app não a chama; os pedidos avançam pelas RPCs acima. |
| Edge Functions `criar-pagamento`, `webhook-mercadopago` e `cancelar-pedido` | Checkout do frete pelo Mercado Pago. Detalhadas na seção 6.4. |

### 6.4 Checkout do frete (Mercado Pago)

O frete de cada pedido é cobrado por um checkout real do Mercado Pago, pela **API de Orders** (`/v1/orders`). Hoje ele roda **só no ambiente de teste (sandbox)**: as três funções recusam qualquer chamada se `MERCADOPAGO_ENVIRONMENT` não for `test`. O *Access Token* fica apenas nos *secrets* do Supabase, nunca no app.

```
App (nearby_screen)            Edge Functions                    Mercado Pago
criar_pedido (RPC) ─┐
                    └─► criar-pagamento ──POST /v1/orders──────► Order + checkout_url
   abre checkout_url ◄── { checkout_url }
   usuário paga ───────────────────────────────────────────────► processa
                         webhook-mercadopago ◄── notificação ──── (assinada)
                           GET /v1/orders/{id} ────────────────►
                           confirmar_pagamento_webhook (RPC) → pagamentos.status = aprovado
Meus pedidos › cancelar ► cancelar-pedido ──cancela a Order────► canceled
                           cancelar_pedido (RPC) → devolve o crédito
```

| Função | Chamada por | O que faz |
|---|---|---|
| `criar-pagamento` | `PedidoService` (`functions.invoke`), com JWT do usuário (`verify_jwt = true`). Corpo: `{ pedido_id }`. | Confere se o pedido é do usuário e está `pendente` e se o frete é válido. Reaproveita a tentativa `pendente` existente (mesmo `checkout_url`) ou cria uma linha em `pagamentos`. Cria a Order "Frete do pedido Rodapé" com `X-Idempotency-Key` igual ao id do pagamento, grava `provedor_pagamento_id` e `checkout_url` e devolve `{ pagamento_id, checkout_url, reutilizado }`. Erros 4xx do Mercado Pago marcam a tentativa como `recusado`; erros 5xx e 429 mantêm a tentativa para reaproveitar a chave. |
| `webhook-mercadopago` | Mercado Pago (`verify_jwt = false`). | Valida a assinatura `x-signature` (HMAC-SHA256 de `id`, `request-id` e `ts` com `MERCADOPAGO_WEBHOOK_SECRET`, comparada em tempo constante). Consulta a Order na API e confere se o valor total e o valor pago batem com o pagamento registrado. Só confirma quando a Order está `processed`, pela RPC `confirmar_pagamento_webhook` (transação SQL que também verifica se o pedido continua pendente e grava o método de pagamento). Notificações repetidas de um pagamento já aprovado são ignoradas. |
| `cancelar-pedido` | `PedidoService`, com JWT do usuário. Corpo: `{ pedido_id }`. | Bloqueia o cancelamento se o frete já foi pago (reembolso ainda não implementado) ou se há tentativa sem id de Order. Se há Order, cancela primeiro no Mercado Pago e confirma o estado `canceled`. Só depois chama a RPC `cancelar_pedido`, que devolve o crédito. |

A URL do webhook é cadastrada no painel do Mercado Pago (a Order não envia `notification_url`).

### 6.5 Backend de assinaturas (contrato previsto)

Com `MP_MODO=api`, o `MercadoPagoGateway` espera um backend em `ASSINATURA_API_URL` (pensado como a Edge Function `assinaturas`), autenticado com o JWT do Supabase:

| Método e rota | Uso |
|---|---|
| `GET /atual` | Assinatura do usuário e se o teste já foi usado. |
| `POST /cartao` | Cria a assinatura (*preapproval*) com o token do cartão. |
| `POST /pix` | Inicia o Pix Automático e retorna o QR code e o código copia-e-cola. |
| `POST /{id}/cancelar` | Cancela a assinatura. |

O backend guarda o *Access Token* do Mercado Pago e recebe os webhooks. O contrato completo está documentado no topo de `lib/services/pagamento/mercado_pago_gateway.dart`. **Esse backend ainda não existe**; hoje a assinatura usa o gateway simulado. Ao contrário do frete (seção 6.4), que já usa o Mercado Pago de verdade em sandbox, a assinatura ainda não passa pelo Mercado Pago.

---

## 7. APIs e serviços externos

| Serviço | Endpoint | Uso |
|---|---|---|
| **Supabase** | `SUPABASE_URL` do `.env` | Auth, banco, Storage, Realtime e Edge Functions. |
| **BrasilAPI** | `GET https://brasilapi.com.br/api/cep/v2/{cep}` | Endereço e coordenadas a partir do CEP (`cep_service.dart`). |
| **Nominatim (OpenStreetMap)** | `GET https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=..&lon=..` | Endereço a partir da localização do aparelho (`reverse_geocoding_service.dart`). |
| **Google Books** | via Edge Function `consultar-livro`; capas em `https://books.google.com/books/content?vid=ISBN{isbn}&printsec=frontcover&img=1&zoom=1` | Dados do livro e capa. |
| **Leitura** | `https://simpleset.leitura.com.br/capas/{isbn}.jpg` | Capa alternativa, testada com `HEAD`. |
| **Open Library Covers** | `https://covers.openlibrary.org/b/isbn/{isbn}-L.jpg?default=false` | Última alternativa de capa. |
| **Mercado Pago** | `POST https://api.mercadopago.com/v1/card_tokens?public_key=..`; `GET https://api.mercadopago.com/v1/payment_methods/search?bins=..` | Assinatura: tokenização do cartão no aparelho e identificação da bandeira. Só no modo `api`. |
| **Mercado Pago (Orders)** | `POST https://api.mercadopago.com/v1/orders`; `GET /v1/orders/{id}`; cancelamento da Order | Checkout do frete, chamado só pelas Edge Functions (seção 6.4), em sandbox. |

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

## 8. Configuração e execução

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

**Secrets das Edge Functions** (no Supabase, em *Edge Functions › Secrets*, nunca no `.env` do app):

```env
MERCADOPAGO_ENVIRONMENT=test          # obrigatório; qualquer outro valor desliga o checkout
MERCADOPAGO_ACCESS_TOKEN=<access token de teste do Mercado Pago>
MERCADOPAGO_WEBHOOK_SECRET=<assinatura secreta do webhook>
```

`SUPABASE_URL` e a chave de serviço (`SUPABASE_SECRET_KEYS` ou `SUPABASE_SERVICE_ROLE_KEY`) já são fornecidas pelo Supabase. Para publicar as funções:

```bash
supabase functions deploy criar-pagamento
supabase functions deploy webhook-mercadopago
supabase functions deploy cancelar-pedido
```

Depois, cadastre a URL `https://<projeto>.supabase.co/functions/v1/webhook-mercadopago` nas notificações (webhooks) da aplicação de teste no painel do Mercado Pago. Para pagar no sandbox, use os cartões e usuários de teste do Mercado Pago.

**Simulador de pagamento da assinatura** (`MockPagamentoGateway`):
- o estado fica no `SharedPreferences`;
- o Pix fica pendente até tocar em "Já autorizei no banco", que ativa a assinatura;
- os nomes de titular `OTHE`, `FUND` e `CALL` simulam cartão recusado.

---

## 9. Testes

| Arquivo | Cobertura |
|---|---|
| `test/assinatura_test.dart` | Validadores de cartão e CPF, regra de acesso, mapeamento de status do Mercado Pago e cenários do gateway simulado (cartão aprovado e recusado, Pix, cancelamento, teste único). |
| `test/estante_store_test.dart` | Cache, tempo limite e atualização da `EstanteStore`. |
| `test/widget_test.dart` | Teste de fumaça do app. |

---

## 10. Estado atual e pendências

**Integrado em sandbox:**
- checkout do frete pelo Mercado Pago (API de Orders, webhook e cancelamento), só com `MERCADOPAGO_ENVIRONMENT=test`.

**Simulado hoje:**
- pagamento da assinatura (gateway mock);
- valor do frete, fixo em R$ 10,00, e entregas por Uber ou transportadora (só a escolha da modalidade é registrada);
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
2. Versionar em `supabase/migrations/` a tabela `pagamentos`, as funções `cancelar_pedido`, `avancar_pedido` e `confirmar_pagamento_webhook`, além da Edge Function `consultar-livro`. Sem isso, um banco montado a partir do repositório não tem o checkout do frete.
3. Implementar o backend de assinaturas: *preapproval* no Mercado Pago, Pix Automático, webhooks e aviso antes da 1ª cobrança. Depois, ativar `MP_MODO=api`.
4. Integrar uma API de entregas (Uber ou Mercado Livre) para calcular o frete real, no lugar dos R$ 10,00 fixos, e fazer as entregas.
5. Completar ou remover a Edge Function `gerenciar-pedido` (esqueleto).
6. Versionar as políticas de RLS das tabelas e do bucket `fotos-exemplares`, que hoje existem só no painel do Supabase.
7. Checkout do frete em produção: tratar o reembolso de frete já pago ao cancelar, revisar o fluxo com credenciais de produção e só então liberar um `MERCADOPAGO_ENVIRONMENT` diferente de `test`.

---

## 11. Glossário

| Termo | Significado |
|---|---|
| Livro | A obra (título/ISBN). Um livro pode ter vários exemplares. |
| Exemplar | Uma cópia física específica, de um dono. |
| Mãos | Quantas pessoas já tiveram aquele exemplar; aparece no carimbo (azul até a 4ª, vermelho da 5ª em diante). |
| Crédito | Unidade interna de troca: 1 crédito resgata 1 exemplar. Não tem valor em dinheiro. |
| Pedido | Solicitação de um exemplar específico por um usuário. |
| Frete | Custo do transporte, pago por quem resgata pelo checkout do Mercado Pago (hoje fixo em R$ 10,00, em sandbox). |
| Pagamento | Tentativa de pagamento do frete de um pedido (tabela `pagamentos`), ligada a uma Order do Mercado Pago. |
| Modalidade de entrega | Como o livro chega: `uber` ou `transportadora`. |
| Assinatura | Pagamento mensal ou anual que libera o uso do app, com 30 dias de teste. |
| RLS | *Row Level Security*: políticas do Postgres/Supabase que controlam quem acessa cada linha. |
| RPC | Função SQL chamada pelo app via `supabase.rpc(...)`. |
