
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const json = (body: unknown, status = 200) =>
  Response.json(body, {
    status,
    headers: { "Content-Type": "application/json" },
  });

function valorEmCentavos(valor: unknown): number | null {
  const numero = Number(valor);

  if (!Number.isFinite(numero)) {
    return null;
  }

  return Math.round(numero * 100);
}

function compararEmTempoConstante(a: string, b: string): boolean {
  if (a.length !== b.length) {
    return false;
  }

  let diferenca = 0;

  for (let i = 0; i < a.length; i++) {
    diferenca |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }

  return diferenca === 0;
}

async function validarAssinatura(
  assinatura: string,
  requestId: string,
  dataId: string,
  segredo: string,
): Promise<boolean> {
  const partes = Object.fromEntries(
    assinatura.split(",").map((parte) => {
      const [chave, ...valor] = parte.trim().split("=");
      return [chave, valor.join("=")];
    }),
  );

  const timestamp = partes.ts;
  const hashRecebido = partes.v1;

  if (!timestamp || !hashRecebido) {
    return false;
  }

  const manifesto =
    `id:${dataId};request-id:${requestId};ts:${timestamp};`;

  const chave = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(segredo),
    {
      name: "HMAC",
      hash: "SHA-256",
    },
    false,
    ["sign"],
  );

  const assinaturaCalculada = await crypto.subtle.sign(
    "HMAC",
    chave,
    new TextEncoder().encode(manifesto),
  );

  const hashCalculado = Array.from(
    new Uint8Array(assinaturaCalculada),
  )
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");

  return compararEmTempoConstante(
    hashCalculado,
    hashRecebido.toLowerCase(),
  );
}

function obterChaveSupabase(): string | null {
  const secretKeys = Deno.env.get("SUPABASE_SECRET_KEYS");

  if (secretKeys) {
    try {
      const chaves = JSON.parse(secretKeys);

      if (chaves.default) {
        return chaves.default;
      }
    } catch {
      console.error(
        "Não foi possível interpretar SUPABASE_SECRET_KEYS.",
      );
    }
  }

  return Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? null;
}

export default {
  async fetch(req: Request): Promise<Response> {
    if (req.method !== "POST") {
      return json(
        { erro: "Método não permitido." },
        405,
      );
    }

    try {
      // Aceita notificações somente quando o servidor está
      // explicitamente configurado para o ambiente de testes.
      const ambiente = Deno.env.get("MERCADOPAGO_ENVIRONMENT");

      if (ambiente !== "test") {
        console.error(
          "Ambiente Mercado Pago não está configurado como teste.",
        );

        return json(
          { erro: "Webhook disponível somente no ambiente de teste." },
          503,
        );
      }

      const segredoWebhook = Deno.env.get(
        "MERCADOPAGO_WEBHOOK_SECRET",
      );

      const tokenMercadoPago = Deno.env.get(
        "MERCADOPAGO_ACCESS_TOKEN",
      );

      const supabaseUrl = Deno.env.get("SUPABASE_URL");
      const supabaseKey = obterChaveSupabase();

      if (
        !segredoWebhook ||
        !tokenMercadoPago ||
        !supabaseUrl ||
        !supabaseKey
      ) {
        console.error("Configuração do webhook incompleta.");

        return json(
          { erro: "Webhook não configurado." },
          500,
        );
      }

      const url = new URL(req.url);

      const dataId = url.searchParams.get("data.id");
      const tipo = url.searchParams.get("type");

      const assinatura = req.headers.get("x-signature");
      const requestId = req.headers.get("x-request-id");

      if (!dataId || !assinatura || !requestId) {
        return json(
          { erro: "Notificação incompleta." },
          400,
        );
      }

      const corpo = await req.json();

      if (corpo?.type !== "order" || tipo !== "order") {
        return json({
          recebido: true,
          ignorado: true,
        });
      }

      if (String(corpo?.data?.id ?? "") !== dataId) {
        return json(
          { erro: "Identificação da ordem divergente." },
          400,
        );
      }

      // Proteção adicional: rejeita notificações de produção.
      if (corpo?.live_mode !== false) {
        console.error(
          "Notificação fora do ambiente de testes.",
        );

        return json(
          { erro: "Ambiente de notificação inválido." },
          403,
        );
      }

      const assinaturaValida = await validarAssinatura(
        assinatura,
        requestId,
        dataId,
        segredoWebhook,
      );

      if (!assinaturaValida) {
        return json(
          { erro: "Assinatura inválida." },
          401,
        );
      }

      const supabase = createClient(
        supabaseUrl,
        supabaseKey,
        {
          auth: {
            autoRefreshToken: false,
            persistSession: false,
          },
        },
      );

      // Localiza o pagamento registrado no Rodapé.
      const {
        data: pagamento,
        error: pagamentoError,
      } = await supabase
        .from("pagamentos")
        .select(
          [
            "id",
            "pedido_id",
            "valor",
            "status",
            "referencia_externa",
            "provedor_pagamento_id",
          ].join(", "),
        )
        .eq("provedor", "mercado_pago")
        .eq("provedor_pagamento_id", dataId)
        .maybeSingle();

      if (pagamentoError) {
        console.error(
          "Erro ao localizar pagamento:",
          pagamentoError,
        );

        return json(
          { erro: "Erro ao consultar pagamento." },
          500,
        );
      }

      if (!pagamento) {
        console.error(
          "Pagamento ainda não localizado:",
          dataId,
        );

        return json(
          { erro: "Pagamento ainda não localizado." },
          500,
        );
      }

      if (pagamento.status === "aprovado") {
        return json({
          recebido: true,
          ja_processado: true,
        });
      }

      if (pagamento.status !== "pendente") {
        return json({
          recebido: true,
          ignorado: true,
        });
      }

      // Consulta a ordem diretamente na API do Mercado Pago.
      const respostaMercadoPago = await fetch(
        `https://api.mercadopago.com/v1/orders/${encodeURIComponent(dataId)}`,
        {
          method: "GET",
          headers: {
            Authorization: `Bearer ${tokenMercadoPago}`,
          },
        },
      );

      if (!respostaMercadoPago.ok) {
        console.error(
          "Erro na consulta da ordem:",
          respostaMercadoPago.status,
        );

        return json(
          { erro: "Não foi possível validar a ordem." },
          502,
        );
      }

      const ordem = await respostaMercadoPago.json();

      // Confere se a ordem retornada é a mesma registrada no Rodapé.
      if (
        String(ordem?.id ?? "") !== dataId ||
        ordem?.external_reference !== pagamento.referencia_externa
      ) {
        return json(
          { erro: "Ordem não corresponde ao pagamento." },
          409,
        );
      }

      // Confere a moeda.
      if (ordem?.currency_id !== "BRL") {
        return json(
          { erro: "Moeda da ordem inválida." },
          409,
        );
      }

      const valorEsperado = valorEmCentavos(
        pagamento.valor,
      );

      const valorTotal = valorEmCentavos(
        ordem?.total_amount,
      );

      const valorPago = valorEmCentavos(
        ordem?.total_paid_amount,
      );

      if (
        valorEsperado === null ||
        valorTotal !== valorEsperado
      ) {
        return json(
          { erro: "Valor da ordem divergente." },
          409,
        );
      }

      // Só confirma quando o Mercado Pago informa que a ordem
      // foi processada.
      if (ordem?.status !== "processed") {
        return json({
          recebido: true,
          pagamento_pendente: true,
          status_mercado_pago: ordem?.status ?? null,
        });
      }

      if (valorPago !== valorEsperado) {
        return json(
          { erro: "Valor pago divergente." },
          409,
        );
      }

      const primeiroPagamento =
        ordem?.transactions?.payments?.[0];

      const metodo =
        primeiroPagamento?.payment_method?.type ??
        primeiroPagamento?.payment_method?.id ??
        null;

      // A confirmação é feita dentro de uma transação SQL.
      // A função também verifica se o pedido continua pendente.
      const {
        data: confirmado,
        error: confirmarError,
      } = await supabase.rpc(
        "confirmar_pagamento_webhook",
        {
          p_pagamento: pagamento.id,
          p_metodo: metodo ? String(metodo) : null,
        },
      );

      if (confirmarError) {
        console.error(
          "Erro ao confirmar pagamento pela função SQL:",
          confirmarError,
        );

        return json(
          { erro: "Não foi possível confirmar o pagamento." },
          500,
        );
      }

      return json({
        recebido: true,
        aprovado: confirmado === true,
      });
    } catch (error) {
      console.error(
        "Erro inesperado no webhook:",
        error,
      );

      return json(
        { erro: "Erro interno no webhook." },
        500,
      );
    }
  },
};

