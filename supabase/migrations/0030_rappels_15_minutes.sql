-- Rappels de l'agenda : la veille à 20 h, 1 h avant, relances J-3/J-2/J-1.
-- Le service d'envoi est maintenant appelé toutes les 15 minutes (chaque envoi n'est fait qu'une fois grâce à notification_log).
select cron.alter_job((select jobid from cron.job where jobname = 'gdc-rappels'), schedule := '*/15 * * * *');
-- L'ancienne relance (J-3) s'appelait « relance » : on ne la renvoie pas.
insert into public.notification_log (event_id, kind)
select event_id, 'relance-3' from public.notification_log where kind = 'relance'
on conflict do nothing;
