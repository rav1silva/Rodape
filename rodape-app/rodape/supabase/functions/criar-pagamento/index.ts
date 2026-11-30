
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
        // Proteção: integração disponível somente em ambiente de teste.
        const ambiente = Deno.env.get("MERCADOPAGO_ENVIRONMENT");

        if (ambiente !== "test") {
          console.error(
            "Ambiente Mercado Pago não está configurado como teste.",
          );

          return json(
            {
              erro: "Integração disponível somente no ambiente de teste.",
            },
            503,
          );
        }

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

        // Lê e valida o token sem expor seu conteúdo nos logs.
        const tokenOriginal = Deno.env.get("MERCADOPAGO_ACCESS_TOKEN");
        const token = tokenOriginal?.trim();

        if (token && /[\u0000-\u001F\u007F]/.test(token)) {
          console.error(
            "Access Token contém caracteres inválidos para um cabeçalho HTTP.",
          );

          return json(
            { erro: "Configuração inválida do pagamento." },
            500,
          );
        }

        if (!token) {
          console.error("Access Token do Mercado Pago não configurado.");

          return json(
            { erro: "Pagamento não configurado no servidor." },
            500,
          );
        }

        // Confirma a identidade do usuário autenticado.
        const { data: authData, error: authError } =
          await ctx.supabase.auth.getUser();

        if (authError || !authData.user) {
          return json({ erro: "Usuário não autenticado." }, 401);
        }

        const email = authData.user.email;

        if (!email) {
          return json(
            { erro: "A conta não possui e-mail cadastrado." },
            400,
          );
        }

        // Localiza o perfil vinculado à conta autenticada.
        const { data: perfil, error: perfilError } = await ctx.supabase
          .from("profiles")
          .select("id")
          .eq("auth_user_id", authData.user.id)
          .maybeSingle();

        if (perfilError) {
          console.error("Erro ao consultar perfil:", perfilError);
          return json({ erro: "Não foi possível consultar o perfil." }, 500);
        }

        if (!perfil) {
          return json({ erro: "Perfil do usuário não encontrado." }, 404);
        }

        // Confirma que o pedido pertence ao comprador autenticado.
        const { data: pedido, error: pedidoError } = await ctx.supabase
          .from("pedidos")
          .select("id, solicitante_id, frete, status")
          .eq("id", pedidoId)
          .eq("solicitante_id", perfil.id)
          .maybeSingle();

        if (pedidoError) {
          console.error("Erro ao consultar pedido:", pedidoError);
          return json({ erro: "Não foi possível consultar o pedido." }, 500);
        }

        if (!pedido) {
          return json(
            { erro: "Pedido não encontrado para este usuário." },
            404,
          );
        }

        if (pedido.status !== "pendente") {
          return json(
            { erro: "Este pedido não está aguardando pagamento." },
            409,
          );
        }

        const valor = Number(pedido.frete);

        if (!Number.isFinite(valor) || valor <= 0) {
          return json({ erro: "O valor do frete é inválido." }, 400);
        }

        const valorFormatado = valor.toFixed(2);

        // Procura uma tentativa pendente ou já aprovada.
        const { data: pagamentoExistente, error: buscaPagamentoError } =
          await ctx.supabase
            .from("pagamentos")
            .select("id, referencia_externa, checkout_url, status")
            .eq("pedido_id", pedidoId)
            .in("status", ["pendente", "aprovado"])
            .maybeSingle();

        if (buscaPagamentoError) {
          console.error(
            "Erro ao consultar pagamento:",
            buscaPagamentoError,
          );

          return json(
            { erro: "Não foi possível consultar o pagamento." },
            500,
          );
        }

        if (pagamentoExistente?.status === "aprovado") {
          return json({ erro: "Este pedido já foi pago." }, 409);
        }

        if (pagamentoExistente?.checkout_url) {
          return json({
            pagamento_id: pagamentoExistente.id,
            checkout_url: pagamentoExistente.checkout_url,
            reutilizado: true,
          });
        }

        let pagamentoId: string;
        let referenciaExterna: string;

        if (pagamentoExistente) {
          // Reaproveita a tentativa pendente sem checkout salvo.
          pagamentoId = pagamentoExistente.id;
          referenciaExterna = pagamentoExistente.referencia_externa;
        } else {
          // Cria o registro local antes de solicitar a Order.
          const { data: novoPagamento, error: inserirError } =
            await ctx.supabase
              .from("pagamentos")
              .insert({
                pedido_id: pedidoId,
                provedor: "mercado_pago",
                valor: valorFormatado,
                status: "pendente",
              })
              .select("id, referencia_externa")
              .single();

          if (inserirError || !novoPagamento) {
            console.error("Erro ao criar pagamento:", inserirError);

            if (inserirError?.code === "23505") {
              return json(
                {
                  erro:
                    "Já existe uma tentativa de pagamento para este pedido. Tente novamente.",
                },
                409,
              );
            }

            return json(
              { erro: "Não foi possível iniciar o pagamento." },
              500,
            );
          }

          pagamentoId = novoPagamento.id;
          referenciaExterna = novoPagamento.referencia_externa;
        }

        // A mesma tentativa sempre utiliza a mesma chave.
        const idempotencyKey = pagamentoId;

        const mpResponse = await fetch(MP_URL, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${token}`,
            "Content-Type": "application/json",
            "X-Idempotency-Key": idempotencyKey,
          },
          body: JSON.stringify({
            type: "online",
            processing_mode: "manual",
            total_amount: valorFormatado,
            external_reference: referenciaExterna,
            payer: {
              email,
            },
            items: [
              {
                title: "Frete do pedido Rodapé",
                quantity: 1,
                unit_price: valorFormatado,
              },
            ],
          }),
        });

        const mpData = await mpResponse.json();

        if (!mpResponse.ok) {
          console.error(
            "Erro retornado pelo Mercado Pago:",
            mpResponse.status,
            mpData,
          );

          // Erros temporários mantêm a tentativa para reutilizar a chave.
          // Erros de requisição podem ser corrigidos em uma nova tentativa.
          if (mpResponse.status < 500 && mpResponse.status !== 429) {
            await ctx.supabase
              .from("pagamentos")
              .update({
                status: "recusado",
                updated_at: new Date().toISOString(),
              })
              .eq("id", pagamentoId);
          }

          return json(
            {
              erro: "O Mercado Pago não conseguiu criar o checkout.",
              detalhe:
                mpData?.message ?? "Verifique os dados da requisição.",
            },
            502,
          );
        }

        const checkoutUrl = mpData?.checkout_url;
        const mercadoPagoOrderId = mpData?.id;

        if (
          typeof checkoutUrl !== "string" ||
          !checkoutUrl.startsWith("https://") ||
          !mercadoPagoOrderId
        ) {
          console.error("Resposta inesperada do Mercado Pago:", mpData);

          return json(
            {
              erro: "O Mercado Pago não retornou um checkout válido.",
            },
            502,
          );
        }

        // Salva o identificador da Order e o endereço do checkout.
        const { error: atualizarError } = await ctx.supabase
          .from("pagamentos")
          .update({
            provedor_pagamento_id: String(mercadoPagoOrderId),
            checkout_url: checkoutUrl,
            updated_at: new Date().toISOString(),
          })
          .eq("id", pagamentoId);

        if (atualizarError) {
          console.error(
            "Erro ao salvar os dados do checkout:",
            atualizarError,
          );

          return json(
            {
              erro:
                "O checkout foi criado, mas não foi possível salvar seus dados. Tente novamente.",
            },
            500,
          );
        }

        return json({
          pagamento_id: pagamentoId,
          checkout_url: checkoutUrl,
          reutilizado: false,
        });
      } catch (error) {
        console.error("Erro inesperado ao criar pagamento:", error);

        return json(
          { erro: "Erro interno ao criar pagamento." },
          500,
        );
      }
    },
  ),
};
