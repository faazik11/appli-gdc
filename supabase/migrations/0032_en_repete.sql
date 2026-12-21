-- Playlist « En répète » : chants travaillés en ce moment, choisis par les éditeurs.
-- null = pas dans la liste ; sinon date d'ajout (ordre d'affichage).
alter table public.songs add column if not exists en_repete_depuis timestamptz;
