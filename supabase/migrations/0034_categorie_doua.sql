-- Nouvelle catégorie de chants « دعاء Dou^a » (avant les Livrets).
update public.categories set position = 6 where name = 'Livrets';
insert into public.categories (name, position) values ('دعاء Dou^a', 5)
  on conflict (name) do nothing;
