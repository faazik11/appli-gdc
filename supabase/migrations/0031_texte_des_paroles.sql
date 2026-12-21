-- Texte des paroles lu dans le PDF, pour chercher un chant par ses paroles.
alter table public.songs add column if not exists lyrics_text text;
