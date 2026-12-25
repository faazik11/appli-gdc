-- Fonction de chaque membre dans le groupe : icône de sa pastille (présences d'un événement).
-- Les valeurs des membres actuels ont été saisies à part ; l'admin les change dans Membres.
alter table public.profiles
  add column if not exists fonction text not null default 'chant'
  check (fonction in ('chant', 'percussion', 'responsable', 'sono'));
