-- Uber e transportadora ligados por padrão 

ALTER TABLE public.profiles
    ALTER COLUMN aceita_uber SET DEFAULT true,
    ALTER COLUMN aceita_transportadora SET DEFAULT true;

UPDATE public.profiles
SET aceita_uber = true
WHERE aceita_uber IS NULL;

UPDATE public.profiles
SET aceita_transportadora = true
WHERE aceita_transportadora IS NULL;
