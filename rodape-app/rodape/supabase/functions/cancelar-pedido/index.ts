
import "@supabase/functions-js/edge-runtime.d.ts";
import { withSupabase } from "@supabase/server";

const json = (body: unknown, status = 200) =>
  Response.json(body, {
    status,
    headers: { "Content-Type": "application/json" },
  });

const MP_URL = "https://api.mercadopago.com/v1/orders";

// Gera uma chave exclusiva para o cancelamento.
// É determinística: novas tentativas do mesmo pagamento reutilizam
// a mesma chave, sem reutilizar a chave da criação da Order.
const gerarChaveCancelamento = async (pagamentoId: string) => {
  const dados = new TextEncoder().encode(
    `rodape-cancelamento:${pagamentoId}`,
  );

  const hash = await crypto.subtle.digest("SHA-256", dados);
  const bytes = new Uint8Array(hash).slice(0, 16);

  bytes[6] = (bytes[6] & 0x0f) | 0x50;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;

  const hex = Array.from(bytes)
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");

  return [
    hex.slice(0, 8),
    hex.slice(8, 12),
    hex.slice(12, 16),
    hex.slice(16, 20),
    hex.slice(20, 32),
  ].join("-");
};

export default {
  fetch: withSupabase(
    { auth: ["user"] },
    async (req, ctx) => {
      if (req.method !== "POST") {
        return json({ erro: "Método não permitido." }, 405);
      }

      try {
        const body = await req.json();
        const pedidoId = body?.pedido_id;

        if (
          typeof pedidoId !== "string" ||
          !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
            pedidoId,
          )
        ) {
          return json({ erro: "ID do pedido inválido." }, 400);
        }

        // Identidade do usuário autenticado.
        const { data: authData, error: authError } =
          await ctx.supabase.auth.getUser();

        if (authError || !authData.user) {
          return json({ erro: "Usuário não autenticado." }, 401);
        }

        // Perfil associado à sessão.
        const { data: perfil, error: perfilError } =
          await ctx.supabase
            .from("profiles")
            .select("id")
            .eq("auth_user_id", authData.user.id)
            .maybeSingle();

        if (perfilError || !perfil) {
          console.error("Erro ao consultar perfil:", perfilError);
          return json({ erro: "Perfil não encontrado." }, 404);
        }

        // Confere se o usuário participa do pedido.
        const { data: pedido, error: pedidoError } =
          await ctx.supabase
            .from("pedidos")
            .select("id, solicitante_id, destinatario_id, status")
            .eq("id", pedidoId)
            .maybeSingle();

        if (pedidoError) {
          console.error("Erro ao consultar pedido:", pedidoError);
          return json({ erro: "Erro ao consultar pedido." }, 500);
        }

        if (!pedido) {
          return json({ erro: "Pedido não encontrado." }, 404);
        }

        if (
          pedido.solicitante_id !== perfil.id &&
          pedido.destinatario_id !== perfil.id
        ) {
          return json(
            { erro: "Você não participa deste pedido." },
            403,
          );
        }

        if (pedido.status !== "pendente") {
          return json(
            { erro: "Somente pedidos pendentes podem ser cancelados." },
            409,
          );
        }

        // Procura a tentativa de pagamento ativa mais recente.
        const { data: pagamento, error: pagamentoError } =
          await ctx.supabase
            .from("pagamentos")
            .select(
              "id, status, provedor, provedor_pagamento_id, referencia_externa",
            )
            .eq("pedido_id", pedidoId)
            .in("status", ["pendente", "aprovado"])
            .order("created_at", { ascending: false })
            .limit(1)
            .maybeSingle();

        if (pagamentoError) {
          console.error("Erro ao consultar pagamento:", pagamentoError);

          return json(
            { erro: "Não foi possível consultar o pagamento." },
            500,
          );
        }

        if (pagamento?.status === "aprovado") {
          return json(
            {
              erro:
                "O frete já foi pago. É necessário tratar o reembolso antes do cancelamento.",
            },
            409,
          );
        }

        // Não permite cancelar localmente sem identificar a Order.
        if (
          pagamento?.status === "pendente" &&
          pagamento?.provedor === "mercado_pago" &&
          !pagamento?.provedor_pagamento_id
        ) {
          return json(
            {
              erro:
                "Existe uma tentativa de pagamento sem identificação da Order. É necessário verificar essa tentativa antes de cancelar.",
            },
            409,
          );
        }

        // Se existe uma Order no Mercado Pago, cancela primeiro lá.
        if (
          pagamento?.provedor === "mercado_pago" &&
          pagamento.provedor_pagamento_id
        ) {
          const ambiente = Deno.env.get("MERCADOPAGO_ENVIRONMENT");

          if (ambiente !== "test") {
            console.error(
              "Ambiente Mercado Pago não está configurado como teste.",
            );

            return json(
              {
                erro:
                  "Cancelamento disponível somente no ambiente de teste.",
              },
              503,
            );
          }

          const tokenOriginal = Deno.env.get(
            "MERCADOPAGO_ACCESS_TOKEN",
          );
          const token = tokenOriginal?.trim();

          if (!token) {
            console.error("Access Token do Mercado Pago não configurado.");

            return json(
              { erro: "Credencial de teste não configurada." },
              500,
            );
          }

          if (/[\u0000-\u001F\u007F]/.test(token)) {
            console.error(
              "Access Token contém caracteres inválidos para um cabeçalho HTTP.",
            );

            return json(
              { erro: "Configuração inválida do pagamento." },
              500,
            );
          }

          const orderId = String(pagamento.provedor_pagamento_id);

          const consultarOrder = async () => {
            return await fetch(
              `${MP_URL}/${encodeURIComponent(orderId)}`,
              {
                method: "GET",
                headers: {
                  Authorization: `Bearer ${token}`,
                },
              },
            );
          };

          // Consulta o estado atual da Order.
          const consulta = await consultarOrder();

          if (!consulta.ok) {
            const detalheConsulta = await consulta.text();

            console.error(
              "Erro ao consultar Order no Mercado Pago:",
              consulta.status,
              detalheConsulta,
            );

            return json(
              {
                erro:
                  "Não foi possível verificar o checkout no Mercado Pago.",
              },
              502,
            );
          }

          let order = await consulta.json();

          // Confirma que a Order pertence a este pagamento.
          if (
            String(order?.id ?? "") !== orderId ||
            order?.external_reference !== pagamento.referencia_externa
          ) {
            console.error(
              "Order não corresponde ao pagamento:",
              orderId,
            );

            return json(
              { erro: "A Order não corresponde ao pagamento do pedido." },
              409,
            );
          }

          // Se já estiver cancelada, não solicita novamente.
          if (order.status !== "canceled") {
            if (
              order.status !== "created" &&
              order.status !== "action_required"
            ) {
              console.error(
                "Order em estado que não permite cancelamento:",
                order.status,
              );

              return json(
                {
                  erro:
                    "O checkout não pode ser cancelado neste estado. Verifique o pagamento antes de continuar.",
                  status_mercado_pago: order.status ?? null,
                },
                409,
              );
            }

            const chaveCancelamento =
              await gerarChaveCancelamento(pagamento.id);

            // Solicita cancelamento da Order.
            const cancelamento = await fetch(
              `${MP_URL}/${encodeURIComponent(orderId)}/cancel`,
              {
                method: "POST",
                headers: {
                  Authorization: `Bearer ${token}`,
                  "Content-Type": "application/json",
                  "X-Idempotency-Key": chaveCancelamento,
                },
              },
            );

            const cancelamentoTexto = await cancelamento.text();

            let cancelamentoData: any = null;

            try {
              cancelamentoData = cancelamentoTexto
                ? JSON.parse(cancelamentoTexto)
                : null;
            } catch {
              cancelamentoData = {
                resposta: cancelamentoTexto,
              };
            }

            if (cancelamento.ok) {
              order = cancelamentoData;
            } else {
              console.error(
                "Erro detalhado ao cancelar Order no Mercado Pago:",
                cancelamento.status,
                cancelamentoData,
              );

              // Verifica se o cancelamento ocorreu apesar da resposta de erro.
              const novaConsulta = await consultarOrder();

              if (!novaConsulta.ok) {
                const detalheNovaConsulta =
                  await novaConsulta.text();

                console.error(
                  "Não foi possível confirmar o cancelamento remoto:",
                  novaConsulta.status,
                  detalheNovaConsulta,
                );

                return json(
                  {
                    erro:
                      "Não foi possível confirmar o cancelamento no Mercado Pago. Tente novamente.",
                  },
                  502,
                );
              }

              order = await novaConsulta.json();
            }

            // Só prossegue se a Order estiver efetivamente cancelada.
            if (
              String(order?.id ?? "") !== orderId ||
              order?.external_reference !== pagamento.referencia_externa ||
              order?.status !== "canceled"
            ) {
              console.error(
                "Cancelamento não confirmado:",
                {
                  orderId: order?.id ?? null,
                  status: order?.status ?? null,
                  externalReferenceConfere:
                    order?.external_reference ===
                    pagamento.referencia_externa,
                },
              );

              return json(
                {
                  erro:
                    "O Mercado Pago não confirmou o cancelamento do checkout.",
                  status_mercado_pago: order?.status ?? null,
                },
                409,
              );
            }
          }
        }

        // Só cancela localmente depois da confirmação remota.
        const { error: cancelarError } = await ctx.supabase.rpc(
          "cancelar_pedido",
          {
            p_pedido: pedidoId,
            p_usuario: perfil.id,
          },
        );

        if (cancelarError) {
          console.error(
            "Erro na RPC cancelar_pedido:",
            cancelarError,
          );

          return json(
            {
              erro:
                "O checkout foi cancelado, mas o Rodapé não concluiu o cancelamento local. Tente novamente.",
            },
            500,
          );
        }

        return json({
          sucesso: true,
          mensagem: "Pedido cancelado e créditos devolvidos.",
        });
      } catch (error) {
        console.error("Erro inesperado ao cancelar pedido:", error);

        return json(
          { erro: "Erro interno ao cancelar pedido." },
          500,
        );
      }
    },
  ),
};
