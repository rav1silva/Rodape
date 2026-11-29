-- Adiciona a modalidade de entrega aos pedidos.
ALTER TABLE public.pedidos
ADD COLUMN IF NOT EXISTS modalidade_entrega text;

-- Garante que somente as modalidades permitidas sejam utilizadas.
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conname = 'pedidos_modalidade_entrega_check'
    ) THEN
        ALTER TABLE public.pedidos
        ADD CONSTRAINT pedidos_modalidade_entrega_check
        CHECK (
            modalidade_entrega IS NULL
            OR modalidade_entrega IN ('uber', 'transportadora')
        );
    END IF;
END;
$$;

-- Remove a versão antiga da função.
DROP FUNCTION IF EXISTS public.criar_pedido(uuid, uuid);

-- Cria a função com validação da modalidade escolhida.
CREATE OR REPLACE FUNCTION public.criar_pedido(
    p_exemplar uuid,
    p_solicitante uuid,
    p_modalidade_entrega text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
    v_auth_id uuid;
    v_comprador_id uuid;
    v_saldo integer;
    v_destinatario_id uuid;
    v_custo integer;
    v_frete numeric;
    v_status text;
    v_pedido_id uuid;
    v_titulo text;
    v_aceita_uber boolean;
    v_aceita_transportadora boolean;
BEGIN
    v_auth_id := auth.uid();

    IF v_auth_id IS NULL THEN
        RAISE EXCEPTION 'Usuário não autenticado.';
    END IF;

    IF p_modalidade_entrega NOT IN ('uber', 'transportadora')
       OR p_modalidade_entrega IS NULL THEN
        RAISE EXCEPTION 'Modalidade de entrega inválida.';
    END IF;

    SELECT id, saldo_credito
    INTO v_comprador_id, v_saldo
    FROM public.profiles
    WHERE auth_user_id = v_auth_id
    FOR UPDATE;

    IF v_comprador_id IS NULL THEN
        RAISE EXCEPTION 'Perfil do comprador não encontrado.';
    END IF;

    IF v_comprador_id <> p_solicitante THEN
        RAISE EXCEPTION 'Perfil do solicitante inválido.';
    END IF;

    SELECT dono_id, creditos, frete, status
    INTO v_destinatario_id, v_custo, v_frete, v_status
    FROM public.exemplares
    WHERE id = p_exemplar
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Exemplar não encontrado.';
    END IF;

    IF v_destinatario_id = v_comprador_id THEN
        RAISE EXCEPTION 'Você não pode solicitar seu próprio exemplar.';
    END IF;

    IF v_status <> 'disponivel' THEN
        RAISE EXCEPTION 'Este exemplar não está disponível.';
    END IF;

    SELECT aceita_uber, aceita_transportadora
    INTO v_aceita_uber, v_aceita_transportadora
    FROM public.profiles
    WHERE id = v_destinatario_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Perfil do proprietário não encontrado.';
    END IF;

    IF p_modalidade_entrega = 'uber'
       AND NOT COALESCE(v_aceita_uber, false) THEN
        RAISE EXCEPTION 'O proprietário não aceita entrega por Uber.';
    END IF;

    IF p_modalidade_entrega = 'transportadora'
       AND NOT COALESCE(v_aceita_transportadora, false) THEN
        RAISE EXCEPTION 'O proprietário não aceita transportadora.';
    END IF;

    IF v_custo IS NULL OR v_custo <= 0 THEN
        RAISE EXCEPTION 'Custo do exemplar inválido.';
    END IF;

    IF v_saldo < v_custo THEN
        RAISE EXCEPTION 'Saldo de créditos insuficiente.';
    END IF;

    SELECT l.titulo
    INTO v_titulo
    FROM public.exemplares e
    JOIN public.livros l ON l.id = e.livro_id
    WHERE e.id = p_exemplar;

    v_titulo := COALESCE(v_titulo, 'seu exemplar');

    UPDATE public.profiles
    SET saldo_credito = saldo_credito - v_custo
    WHERE id = v_comprador_id;

    INSERT INTO public.creditos (
        user_id, descricao, valor
    )
    VALUES (
        v_comprador_id,
        'Reserva de créditos para pedido',
        -v_custo
    );

    INSERT INTO public.pedidos (
        exemplar_id,
        solicitante_id,
        destinatario_id,
        frete,
        status,
        creditos_reservados,
        modalidade_entrega
    )
    VALUES (
        p_exemplar,
        v_comprador_id,
        v_destinatario_id,
        v_frete,
        'pendente',
        v_custo,
        p_modalidade_entrega
    )
    RETURNING id INTO v_pedido_id;

    UPDATE public.exemplares
    SET status = 'reservado'
    WHERE id = p_exemplar;

    INSERT INTO public.notificacoes (
        user_id,
        tipo,
        titulo,
        mensagem,
        urgente,
        lida,
        icone,
        cor
    )
    VALUES (
        v_destinatario_id,
        'novo_pedido',
        'Novo pedido recebido',
        'Alguém solicitou seu exemplar de ' || v_titulo || '.',
        true,
        false,
        'group_outlined',
        '4291314991'
    );

    INSERT INTO public.notificacoes (
        user_id,
        tipo,
        titulo,
        mensagem,
        urgente,
        lida,
        icone,
        cor
    )
    VALUES (
        v_comprador_id,
        'pedido_criado',
        'Pedido realizado',
        'Seu pedido de ' || v_titulo || ' foi criado com sucesso.',
        false,
        false,
        'check_circle_outline',
        '4282346319'
    );

    RETURN v_pedido_id;
END;
$function$;

GRANT EXECUTE ON FUNCTION public.criar_pedido(uuid, uuid, text)
TO authenticated;
