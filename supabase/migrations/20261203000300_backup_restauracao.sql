-- =============================================================================
-- Meu Financeiro — migração 3 (Fase 9): backup e restauração
--
-- public.export_backup()        devolve TODOS os dados do proprietário num JSON
--                               (um retrato consistente, lido numa só consulta).
-- public.restore_backup(jsonb)  substitui todos os dados do proprietário pelos
--                               do arquivo, numa única transação: se qualquer
--                               linha for recusada, nada é alterado.
--
-- As duas rodam com os privilégios de quem chama (SECURITY INVOKER): a RLS
-- continua valendo, então só o proprietário logado lê e grava os próprios
-- dados. O papel anônimo não pode executá-las.
-- Alteração apenas aditiva: nenhuma tabela ou dado existente é modificado.
-- =============================================================================

create or replace function public.export_backup()
returns jsonb
language plpgsql
stable
security invoker
set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
begin
  if uid is null or not (select private.is_owner()) then
    raise exception 'Somente o proprietário pode gerar o backup.' using errcode = '42501';
  end if;

  return jsonb_build_object(
    'formato', 'meu-financeiro-backup',
    'versao', 1,
    'aplicativo', 'Meu Financeiro',
    'gerado_em', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'tabelas', jsonb_build_object(
      'settings', (
        select to_jsonb(x) - 'user_id' - 'created_at' - 'updated_at'
        from public.settings x where x.user_id = uid),
      'categories', (
        select coalesce(jsonb_agg((to_jsonb(x) - 'user_id' - 'created_at' - 'updated_at') order by x.id), '[]'::jsonb)
        from public.categories x where x.user_id = uid),
      'accounts', (
        select coalesce(jsonb_agg((to_jsonb(x) - 'user_id' - 'created_at' - 'updated_at') order by x.id), '[]'::jsonb)
        from public.accounts x where x.user_id = uid),
      'credit_cards', (
        select coalesce(jsonb_agg((to_jsonb(x) - 'user_id' - 'created_at' - 'updated_at') order by x.id), '[]'::jsonb)
        from public.credit_cards x where x.user_id = uid),
      'investments', (
        select coalesce(jsonb_agg((to_jsonb(x) - 'user_id' - 'created_at' - 'updated_at') order by x.id), '[]'::jsonb)
        from public.investments x where x.user_id = uid),
      'investment_valuations', (
        select coalesce(jsonb_agg((to_jsonb(x) - 'user_id' - 'created_at' - 'updated_at') order by x.id), '[]'::jsonb)
        from public.investment_valuations x where x.user_id = uid),
      'patrimony_items', (
        select coalesce(jsonb_agg((to_jsonb(x) - 'user_id' - 'created_at' - 'updated_at') order by x.id), '[]'::jsonb)
        from public.patrimony_items x where x.user_id = uid),
      'patrimony_valuations', (
        select coalesce(jsonb_agg((to_jsonb(x) - 'user_id' - 'created_at' - 'updated_at') order by x.id), '[]'::jsonb)
        from public.patrimony_valuations x where x.user_id = uid),
      'recurrences', (
        select coalesce(jsonb_agg((to_jsonb(x) - 'user_id' - 'created_at' - 'updated_at') order by x.id), '[]'::jsonb)
        from public.recurrences x where x.user_id = uid),
      -- Quantidade como texto: preserva todas as casas decimais no JSON.
      -- A competência não vai: é calculada pelo banco.
      'transactions', (
        select coalesce(jsonb_agg(
                 ((to_jsonb(x) - 'user_id' - 'created_at' - 'updated_at' - 'competence_on')
                  || jsonb_build_object('quantity', x.quantity::text))
                 order by x.id), '[]'::jsonb)
        from public.transactions x where x.user_id = uid),
      'budgets', (
        select coalesce(jsonb_agg((to_jsonb(x) - 'user_id' - 'created_at' - 'updated_at') order by x.id), '[]'::jsonb)
        from public.budgets x where x.user_id = uid),
      'goals', (
        select coalesce(jsonb_agg((to_jsonb(x) - 'user_id' - 'created_at' - 'updated_at') order by x.id), '[]'::jsonb)
        from public.goals x where x.user_id = uid),
      'goal_contributions', (
        select coalesce(jsonb_agg((to_jsonb(x) - 'user_id' - 'created_at' - 'updated_at') order by x.id), '[]'::jsonb)
        from public.goal_contributions x where x.user_id = uid)
    )
  );
end;
$$;

revoke all on function public.export_backup() from public, anon;
grant execute on function public.export_backup() to authenticated;

comment on function public.export_backup() is
  'Backup completo do proprietário em JSON (formato meu-financeiro-backup, versão 1).';


create or replace function public.restore_backup(payload jsonb)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  t   jsonb := payload -> 'tabelas';
  s   jsonb := payload -> 'tabelas' -> 'settings';
  k   text;
begin
  if uid is null or not (select private.is_owner()) then
    raise exception 'Somente o proprietário pode restaurar um backup.' using errcode = '42501';
  end if;
  if payload ->> 'formato' is distinct from 'meu-financeiro-backup'
     or payload ->> 'versao' is distinct from '1'
     or jsonb_typeof(t) is distinct from 'object' then
    raise exception 'Arquivo de backup inválido ou de versão desconhecida.' using errcode = '22023';
  end if;
  foreach k in array array[
    'categories', 'accounts', 'credit_cards', 'investments', 'investment_valuations',
    'patrimony_items', 'patrimony_valuations', 'recurrences', 'transactions',
    'budgets', 'goals', 'goal_contributions'
  ] loop
    if jsonb_typeof(coalesce(t -> k, '[]'::jsonb)) is distinct from 'array' then
      raise exception 'Tabela % com formato inválido no backup.', k using errcode = '22023';
    end if;
  end loop;

  -- 1) Apaga os dados atuais (dependentes primeiro).
  delete from public.goal_contributions    where user_id = uid;
  delete from public.goals                 where user_id = uid;
  delete from public.budgets               where user_id = uid;
  delete from public.transactions          where user_id = uid;
  delete from public.recurrences           where user_id = uid;
  delete from public.investment_valuations where user_id = uid;
  delete from public.investments           where user_id = uid;
  delete from public.patrimony_valuations  where user_id = uid;
  delete from public.patrimony_items       where user_id = uid;
  delete from public.credit_cards          where user_id = uid;
  delete from public.accounts              where user_id = uid;
  delete from public.categories            where user_id = uid;

  -- 2) Grava os dados do arquivo (referenciados primeiro). O dono é sempre
  --    quem está restaurando; colunas de controle voltam ao padrão do banco.
  insert into public.categories (id, user_id, kind, name, icon, color, is_archived, sort_order)
  select r.id, uid, r.kind, r.name, r.icon, r.color, coalesce(r.is_archived, false), coalesce(r.sort_order, 0)
  from jsonb_populate_recordset(null::public.categories, coalesce(t -> 'categories', '[]'::jsonb)) r;

  insert into public.accounts (id, user_id, name, type, institution, initial_balance_cents, initial_balance_on,
                               color, include_in_totals, is_archived, sort_order, notes)
  select r.id, uid, r.name, r.type, r.institution, coalesce(r.initial_balance_cents, 0), r.initial_balance_on,
         r.color, coalesce(r.include_in_totals, true), coalesce(r.is_archived, false), coalesce(r.sort_order, 0), r.notes
  from jsonb_populate_recordset(null::public.accounts, coalesce(t -> 'accounts', '[]'::jsonb)) r;

  insert into public.credit_cards (id, user_id, name, institution, limit_cents, closing_day, due_day,
                                   payment_account_id, color, is_archived, notes)
  select r.id, uid, r.name, r.institution, r.limit_cents, r.closing_day, r.due_day,
         r.payment_account_id, r.color, coalesce(r.is_archived, false), r.notes
  from jsonb_populate_recordset(null::public.credit_cards, coalesce(t -> 'credit_cards', '[]'::jsonb)) r;

  insert into public.investments (id, user_id, name, type, institution, ticker, is_archived, notes)
  select r.id, uid, r.name, r.type, r.institution, r.ticker, coalesce(r.is_archived, false), r.notes
  from jsonb_populate_recordset(null::public.investments, coalesce(t -> 'investments', '[]'::jsonb)) r;

  insert into public.investment_valuations (id, user_id, investment_id, valued_on, market_value_cents, notes)
  select r.id, uid, r.investment_id, r.valued_on, r.market_value_cents, r.notes
  from jsonb_populate_recordset(null::public.investment_valuations, coalesce(t -> 'investment_valuations', '[]'::jsonb)) r;

  insert into public.patrimony_items (id, user_id, nature, type, name, institution, notes, is_archived)
  select r.id, uid, r.nature, r.type, r.name, r.institution, r.notes, coalesce(r.is_archived, false)
  from jsonb_populate_recordset(null::public.patrimony_items, coalesce(t -> 'patrimony_items', '[]'::jsonb)) r;

  insert into public.patrimony_valuations (id, user_id, item_id, valued_on, value_cents, notes)
  select r.id, uid, r.item_id, r.valued_on, r.value_cents, r.notes
  from jsonb_populate_recordset(null::public.patrimony_valuations, coalesce(t -> 'patrimony_valuations', '[]'::jsonb)) r;

  insert into public.recurrences (id, user_id, kind, description, amount_cents, category_id, account_id, card_id,
                                  payment_method, income_type, frequency, start_on, end_on, max_occurrences,
                                  auto_settle, is_active, notes, generated_through)
  select r.id, uid, r.kind, r.description, r.amount_cents, r.category_id, r.account_id, r.card_id,
         r.payment_method, r.income_type, r.frequency, r.start_on, r.end_on, r.max_occurrences,
         coalesce(r.auto_settle, false), coalesce(r.is_active, true), r.notes, coalesce(r.generated_through, 0)
  from jsonb_populate_recordset(null::public.recurrences, coalesce(t -> 'recurrences', '[]'::jsonb)) r;

  insert into public.transactions (id, user_id, kind, status, description, amount_cents, occurred_on, due_on, paid_on,
                                   account_id, to_account_id, card_id, invoice_due_on, category_id, investment_id,
                                   quantity, payment_method, income_type, installment_group_id, installment_number,
                                   installment_count, recurrence_id, recurrence_seq, notes)
  select r.id, uid, r.kind, coalesce(r.status, 'paid'), r.description, r.amount_cents, r.occurred_on, r.due_on, r.paid_on,
         r.account_id, r.to_account_id, r.card_id, r.invoice_due_on, r.category_id, r.investment_id,
         r.quantity, r.payment_method, r.income_type, r.installment_group_id, r.installment_number,
         r.installment_count, r.recurrence_id, r.recurrence_seq, r.notes
  from jsonb_populate_recordset(null::public.transactions, coalesce(t -> 'transactions', '[]'::jsonb)) r;

  insert into public.budgets (id, user_id, month, category_id, limit_cents)
  select r.id, uid, r.month, r.category_id, r.limit_cents
  from jsonb_populate_recordset(null::public.budgets, coalesce(t -> 'budgets', '[]'::jsonb)) r;

  insert into public.goals (id, user_id, kind, name, target_cents, target_on, account_id, is_archived, notes)
  select r.id, uid, r.kind, r.name, r.target_cents, r.target_on, r.account_id, coalesce(r.is_archived, false), r.notes
  from jsonb_populate_recordset(null::public.goals, coalesce(t -> 'goals', '[]'::jsonb)) r;

  insert into public.goal_contributions (id, user_id, goal_id, contributed_on, amount_cents, notes)
  select r.id, uid, r.goal_id, r.contributed_on, r.amount_cents, r.notes
  from jsonb_populate_recordset(null::public.goal_contributions, coalesce(t -> 'goal_contributions', '[]'::jsonb)) r;

  -- 3) Preferências: a linha do proprietário já existe; só os valores mudam.
  if jsonb_typeof(s) = 'object' then
    update public.settings set
      display_name         = s ->> 'display_name',
      budget_alert_percent = coalesce((s ->> 'budget_alert_percent')::smallint, 80),
      bill_reminder_days   = coalesce((s ->> 'bill_reminder_days')::smallint, 3),
      theme_mode           = coalesce(s ->> 'theme_mode', 'system')
    where user_id = uid;
  end if;

  return jsonb_build_object(
    'categories',            (select count(*) from public.categories where user_id = uid),
    'accounts',              (select count(*) from public.accounts where user_id = uid),
    'credit_cards',          (select count(*) from public.credit_cards where user_id = uid),
    'investments',           (select count(*) from public.investments where user_id = uid),
    'investment_valuations', (select count(*) from public.investment_valuations where user_id = uid),
    'patrimony_items',       (select count(*) from public.patrimony_items where user_id = uid),
    'patrimony_valuations',  (select count(*) from public.patrimony_valuations where user_id = uid),
    'recurrences',           (select count(*) from public.recurrences where user_id = uid),
    'transactions',          (select count(*) from public.transactions where user_id = uid),
    'budgets',               (select count(*) from public.budgets where user_id = uid),
    'goals',                 (select count(*) from public.goals where user_id = uid),
    'goal_contributions',    (select count(*) from public.goal_contributions where user_id = uid)
  );
end;
$$;

revoke all on function public.restore_backup(jsonb) from public, anon;
grant execute on function public.restore_backup(jsonb) to authenticated;

comment on function public.restore_backup(jsonb) is
  'Substitui todos os dados do proprietário pelos do backup, numa única transação (tudo ou nada).';
