
import "@supabase/functions-js/edge-runtime.d.ts";
import { withSupabase } from "@supabase/server";

const json = (body: unknown, status = 200) =>
  Response.json(body, {
    status,
    headers: { "Content-Type": "application/json" },
  });

const MP_URL = "https://api.mercadopago.com/v1/orders";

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

        // Não permite cancelar localmente se não sabemos qual Order
        // do Mercado Pago corresponde à tentativa pendente.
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
          // Bloqueia a operação se o ambiente não for explicitamente teste.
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

          const token = Deno.env.get("MERCADOPAGO_ACCESS_TOKEN");

          if (!token) {
            console.error("Access Token do Mercado Pago não configurado.");

            return json(
              { erro: "Credencial de teste não configurada." },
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

          // Confere o estado atual antes de solicitar cancelamento.
          const consulta = await consultarOrder();

          if (!consulta.ok) {
            console.error(
              "Erro ao consultar Order:",
              consulta.status,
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

          if (
            String(order?.id ?? "") !== orderId ||
            order?.external_reference !== pagamento.referencia_externa
          ) {
            return json(
              { erro: "A Order não corresponde ao pagamento do pedido." },
              409,
            );
          }

          if (order.status !== "canceled") {
            if (
              order.status !== "created" &&
              order.status !== "action_required"
            ) {
              return json(
                {
                  erro:
                    "O checkout não pode ser cancelado neste estado. Verifique o pagamento antes de continuar.",
                  status_mercado_pago: order.status ?? null,
                },
                409,
              );
            }

            // UUID do pagamento: chave estável e única para a tentativa.
            const cancelamento = await fetch(
              `${MP_URL}/${encodeURIComponent(orderId)}/cancel`,
              {
                method: "POST",
                headers: {
                  Authorization: `Bearer ${token}`,
                  "Content-Type": "application/json",
                  "X-Idempotency-Key": pagamento.id,
                },
              },
            );

            if (cancelamento.ok) {
              order = await cancelamento.json();
            } else {
              // Pode ter ocorrido uma falha de comunicação depois
              // de o Mercado Pago efetivar o cancelamento.
              const novaConsulta = await consultarOrder();

              if (!novaConsulta.ok) {
                console.error(
                  "Não foi possível confirmar o cancelamento remoto.",
                  cancelamento.status,
                  novaConsulta.status,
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

            if (
              String(order?.id ?? "") !== orderId ||
              order?.external_reference !== pagamento.referencia_externa ||
              order?.status !== "canceled"
            ) {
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
        // Usa a sessão do usuário para preservar auth.uid().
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
