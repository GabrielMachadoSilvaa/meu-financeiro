-- =============================================================================
-- Meu Financeiro — esquema inicial (Fase 2)
--
-- Como aplicar: Supabase → SQL Editor → colar este arquivo inteiro → Run.
-- (ou "supabase db push" com a CLI vinculada ao projeto).
--
-- Convenções
--   • Valores monetários em CENTAVOS (bigint): sem erros de arredondamento.
--   • Datas de negócio em "date" (sem fuso); carimbos de tempo em timestamptz.
--   • Toda tabela tem user_id + RLS: só o proprietário autenticado acessa.
--   • FKs compostas (id, user_id) impedem referências a dados de outro usuário.
-- =============================================================================

create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

-- -----------------------------------------------------------------------------
-- Proprietário único
-- -----------------------------------------------------------------------------
create table private.app_owner (
  singleton  boolean primary key default true check (singleton),  -- no máximo 1 linha
  user_id    uuid not null unique references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);
revoke all on private.app_owner from public, anon, authenticated;
-- Camada extra: o schema private não é exposto pela API e ninguém tem permissão
-- nesta tabela; as funções que a leem são SECURITY DEFINER (donas da tabela).
alter table private.app_owner enable row level security;

-- Verdadeiro somente para o usuário logado que é o proprietário.
create or replace function private.is_owner()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from private.app_owner o where o.user_id = (select auth.uid())
  );
$$;
revoke all on function private.is_owner() from public, anon;
grant execute on function private.is_owner() to authenticated;

-- Atualiza updated_at automaticamente.
create or replace function private.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- -----------------------------------------------------------------------------
-- Preferências
-- -----------------------------------------------------------------------------
create table public.settings (
  user_id              uuid primary key default auth.uid() references auth.users (id),
  display_name         text check (char_length(display_name) <= 80),
  budget_alert_percent smallint not null default 80 check (budget_alert_percent between 1 and 100),
  bill_reminder_days   smallint not null default 3 check (bill_reminder_days between 0 and 30),
  theme_mode           text not null default 'system' check (theme_mode in ('system', 'light', 'dark')),
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now()
);

-- -----------------------------------------------------------------------------
-- Contas financeiras
-- -----------------------------------------------------------------------------
create table public.accounts (
  id                    uuid primary key default gen_random_uuid(),
  user_id               uuid not null default auth.uid() references auth.users (id),
  name                  text not null check (char_length(btrim(name)) between 1 and 60),
  type                  text not null check (type in ('checking', 'savings', 'cash', 'digital_wallet', 'investment', 'other')),
  institution           text check (char_length(institution) <= 80),
  initial_balance_cents bigint not null default 0,
  initial_balance_on    date not null,
  color                 text check (color ~ '^#[0-9A-Fa-f]{6}$'),
  include_in_totals     boolean not null default true,
  is_archived           boolean not null default false,
  sort_order            integer not null default 0,
  notes                 text check (char_length(notes) <= 500),
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  unique (id, user_id),
  unique (user_id, name)
);

-- -----------------------------------------------------------------------------
-- Cartões de crédito
--   Melhor dia de compra = dia do fechamento (calculado no app).
-- -----------------------------------------------------------------------------
create table public.credit_cards (
  id                 uuid primary key default gen_random_uuid(),
  user_id            uuid not null default auth.uid() references auth.users (id),
  name               text not null check (char_length(btrim(name)) between 1 and 60),
  institution        text check (char_length(institution) <= 80),
  limit_cents        bigint not null check (limit_cents >= 0),
  closing_day        smallint not null check (closing_day between 1 and 31),
  due_day            smallint not null check (due_day between 1 and 31),
  payment_account_id uuid,
  color              text check (color ~ '^#[0-9A-Fa-f]{6}$'),
  is_archived        boolean not null default false,
  notes              text check (char_length(notes) <= 500),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  unique (id, user_id),
  unique (user_id, name),
  foreign key (payment_account_id, user_id)
    references public.accounts (id, user_id) on delete set null (payment_account_id)
);

-- -----------------------------------------------------------------------------
-- Categorias
-- -----------------------------------------------------------------------------
create table public.categories (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users (id),
  kind        text not null check (kind in ('income', 'expense')),
  name        text not null check (char_length(btrim(name)) between 1 and 40),
  icon        text check (char_length(icon) <= 40),
  color       text check (color ~ '^#[0-9A-Fa-f]{6}$'),
  is_archived boolean not null default false,
  sort_order  integer not null default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (id, user_id),
  unique (user_id, kind, name)
);

-- -----------------------------------------------------------------------------
-- Investimentos (cadastro) e avaliações manuais de valor de mercado
-- -----------------------------------------------------------------------------
create table public.investments (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users (id),
  name        text not null check (char_length(btrim(name)) between 1 and 80),
  type        text not null check (type in ('cdb', 'treasury', 'lci_lca', 'stock', 'reit', 'etf', 'fund', 'crypto', 'other')),
  institution text check (char_length(institution) <= 80),
  ticker      text check (char_length(ticker) <= 20),
  is_archived boolean not null default false,
  notes       text check (char_length(notes) <= 500),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (id, user_id),
  unique (user_id, name)
);

create table public.investment_valuations (
  id                 uuid primary key default gen_random_uuid(),
  user_id            uuid not null default auth.uid() references auth.users (id),
  investment_id      uuid not null,
  valued_on          date not null,
  market_value_cents bigint not null check (market_value_cents >= 0),  -- valor total da posição
  notes              text check (char_length(notes) <= 500),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  unique (investment_id, valued_on),
  foreign key (investment_id, user_id)
    references public.investments (id, user_id) on delete cascade
);

-- -----------------------------------------------------------------------------
-- Regras de recorrência (geram lançamentos futuros)
-- -----------------------------------------------------------------------------
create table public.recurrences (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null default auth.uid() references auth.users (id),
  kind            text not null check (kind in ('income', 'expense')),
  description     text not null check (char_length(btrim(description)) between 1 and 120),
  amount_cents    bigint not null check (amount_cents > 0),
  category_id     uuid not null,
  account_id      uuid,
  card_id         uuid,
  payment_method  text check (payment_method in ('pix', 'debit', 'credit', 'cash', 'boleto', 'transfer', 'auto_debit', 'other')),
  income_type     text check (income_type in ('fixed', 'variable')),
  frequency       text not null check (frequency in ('weekly', 'monthly', 'bimonthly', 'quarterly', 'semiannual', 'yearly')),
  start_on        date not null,
  end_on          date,
  max_occurrences integer check (max_occurrences between 1 and 600),
  auto_settle     boolean not null default false,  -- já lançar como pago (ex.: débito automático)
  is_active       boolean not null default true,
  notes           text check (char_length(notes) <= 500),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (id, user_id),
  check (end_on is null or end_on >= start_on),
  check (card_id is null or (kind = 'expense' and account_id is null)),
  check (income_type is null or kind = 'income'),
  foreign key (category_id, user_id) references public.categories (id, user_id),
  foreign key (account_id, user_id) references public.accounts (id, user_id),
  foreign key (card_id, user_id) references public.credit_cards (id, user_id)
);

-- -----------------------------------------------------------------------------
-- Razão único de lançamentos
-- -----------------------------------------------------------------------------
create table public.transactions (
  id                   uuid primary key default gen_random_uuid(),
  user_id              uuid not null default auth.uid() references auth.users (id),
  kind                 text not null check (kind in (
                         'income', 'expense', 'transfer', 'card_payment',
                         'invest_contribution', 'invest_redemption', 'invest_yield')),
  status               text not null default 'paid' check (status in ('pending', 'paid')),
  description          text not null check (char_length(btrim(description)) between 1 and 120),
  amount_cents         bigint not null check (amount_cents > 0 and amount_cents <= 100000000000000),
  occurred_on          date not null,   -- data do fato (compra, recebimento, transferência)
  due_on               date,            -- vencimento (contas a pagar/receber)
  paid_on              date,            -- efetivação; obrigatória quando status = 'paid'
  account_id           uuid,            -- conta de origem/destino
  to_account_id        uuid,            -- destino da transferência
  card_id              uuid,
  invoice_due_on       date,            -- identifica a fatura (vencimento) no cartão
  category_id          uuid,
  investment_id        uuid,
  quantity             numeric(28, 10) check (quantity is null or quantity > 0),
  payment_method       text check (payment_method in ('pix', 'debit', 'credit', 'cash', 'boleto', 'transfer', 'auto_debit', 'other')),
  income_type          text check (income_type in ('fixed', 'variable')),
  installment_group_id uuid,
  installment_number   smallint,
  installment_count    smallint,
  recurrence_id        uuid,
  recurrence_seq       integer,
  notes                text check (char_length(notes) <= 1000),
  -- mês de competência usado em relatórios e orçamento
  competence_on        date generated always as (coalesce(invoice_due_on, due_on, occurred_on)) stored,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now(),

  foreign key (account_id, user_id)    references public.accounts (id, user_id),
  foreign key (to_account_id, user_id) references public.accounts (id, user_id),
  foreign key (card_id, user_id)       references public.credit_cards (id, user_id),
  foreign key (category_id, user_id)   references public.categories (id, user_id),
  foreign key (investment_id, user_id) references public.investments (id, user_id),
  foreign key (recurrence_id, user_id) references public.recurrences (id, user_id) on delete set null (recurrence_id),
  unique (recurrence_id, recurrence_seq),

  constraint tx_status_paid_on check ((status = 'paid') = (paid_on is not null)),
  constraint tx_income_type check (income_type is null or kind = 'income'),
  constraint tx_quantity check (quantity is null or kind in ('invest_contribution', 'invest_redemption')),
  constraint tx_installments check (
    (installment_group_id is null and installment_number is null and installment_count is null)
    or (installment_group_id is not null
        and installment_count between 2 and 120
        and installment_number between 1 and installment_count)
  ),
  constraint tx_kind_rules check (
    case kind
      when 'income' then
        card_id is null and to_account_id is null and investment_id is null
        and invoice_due_on is null and category_id is not null
        and (status = 'pending' or account_id is not null)
      when 'expense' then
        to_account_id is null and investment_id is null and category_id is not null
        and (
          -- compra no cartão: é despesa, sem efeito em conta bancária
          (card_id is not null and account_id is null and invoice_due_on is not null and status = 'paid')
          -- despesa em conta (paga ou a pagar)
          or (card_id is null and invoice_due_on is null and (status = 'pending' or account_id is not null))
        )
      when 'transfer' then
        account_id is not null and to_account_id is not null and account_id <> to_account_id
        and card_id is null and investment_id is null and category_id is null and invoice_due_on is null
      when 'card_payment' then
        account_id is not null and card_id is not null and invoice_due_on is not null
        and to_account_id is null and investment_id is null and category_id is null
        and status = 'paid'
      else  -- invest_contribution | invest_redemption | invest_yield
        investment_id is not null and card_id is null and to_account_id is null
        and invoice_due_on is null and category_id is null and status = 'paid'
    end
  )
);

-- A categoria precisa ser do mesmo tipo do lançamento (receita ↔ receita, despesa ↔ despesa).
create or replace function private.check_category_kind()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_kind text;
begin
  if new.category_id is null then
    return new;
  end if;
  select c.kind into v_kind from public.categories c where c.id = new.category_id;
  if v_kind is distinct from new.kind then
    raise exception 'Categoria incompatível com o tipo do lançamento.'
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

-- -----------------------------------------------------------------------------
-- Patrimônio: bens e dívidas cadastrados manualmente, com histórico de valores
-- -----------------------------------------------------------------------------
create table public.patrimony_items (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users (id),
  nature      text not null check (nature in ('asset', 'liability')),
  type        text not null check (type in ('vehicle', 'real_estate', 'other_asset', 'financing', 'loan', 'other_liability')),
  name        text not null check (char_length(btrim(name)) between 1 and 80),
  institution text check (char_length(institution) <= 80),
  notes       text check (char_length(notes) <= 500),
  is_archived boolean not null default false,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (id, user_id),
  unique (user_id, name),
  check ((nature = 'asset') = (type in ('vehicle', 'real_estate', 'other_asset')))
);

create table public.patrimony_valuations (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users (id),
  item_id     uuid not null,
  valued_on   date not null,
  value_cents bigint not null check (value_cents >= 0),  -- valor do bem ou saldo devedor
  notes       text check (char_length(notes) <= 500),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (item_id, valued_on),
  foreign key (item_id, user_id) references public.patrimony_items (id, user_id) on delete cascade
);

-- -----------------------------------------------------------------------------
-- Planejamento: orçamento mensal e metas
-- -----------------------------------------------------------------------------
create table public.budgets (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users (id),
  month       date not null check (extract(day from month) = 1),
  category_id uuid,  -- nulo = orçamento total do mês
  limit_cents bigint not null check (limit_cents > 0),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique nulls not distinct (user_id, month, category_id),
  foreign key (category_id, user_id) references public.categories (id, user_id) on delete cascade
);

create table public.goals (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references auth.users (id),
  kind         text not null check (kind in ('saving', 'emergency_fund', 'objective')),
  name         text not null check (char_length(btrim(name)) between 1 and 80),
  target_cents bigint not null check (target_cents > 0),
  target_on    date,
  account_id   uuid,  -- se vinculada, o progresso é o saldo da conta
  is_archived  boolean not null default false,
  notes        text check (char_length(notes) <= 500),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  unique (id, user_id),
  foreign key (account_id, user_id) references public.accounts (id, user_id) on delete set null (account_id)
);

create table public.goal_contributions (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null default auth.uid() references auth.users (id),
  goal_id        uuid not null,
  contributed_on date not null,
  amount_cents   bigint not null check (amount_cents <> 0),  -- negativo = retirada
  notes          text check (char_length(notes) <= 500),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  foreign key (goal_id, user_id) references public.goals (id, user_id) on delete cascade
);

-- -----------------------------------------------------------------------------
-- Índices
-- -----------------------------------------------------------------------------
create index transactions_user_competence_idx on public.transactions (user_id, competence_on);
create index transactions_user_occurred_idx   on public.transactions (user_id, occurred_on);
create index transactions_account_idx         on public.transactions (account_id);
create index transactions_to_account_idx      on public.transactions (to_account_id);
create index transactions_card_invoice_idx    on public.transactions (card_id, invoice_due_on);
create index transactions_category_idx        on public.transactions (category_id);
create index transactions_investment_idx      on public.transactions (investment_id);
create index transactions_installment_idx     on public.transactions (installment_group_id);
create index transactions_pending_due_idx     on public.transactions (user_id, due_on) where status = 'pending';
create index credit_cards_payment_account_idx on public.credit_cards (payment_account_id);
create index recurrences_category_idx         on public.recurrences (category_id);
create index recurrences_account_idx          on public.recurrences (account_id);
create index recurrences_card_idx             on public.recurrences (card_id);
create index investment_valuations_inv_idx    on public.investment_valuations (investment_id, valued_on);
create index patrimony_valuations_item_idx    on public.patrimony_valuations (item_id, valued_on);
create index budgets_category_idx             on public.budgets (category_id);
create index goals_account_idx                on public.goals (account_id);
create index goal_contributions_goal_idx      on public.goal_contributions (goal_id);

-- -----------------------------------------------------------------------------
-- Gatilhos
-- -----------------------------------------------------------------------------
create trigger transactions_category_kind
  before insert or update of category_id, kind on public.transactions
  for each row execute function private.check_category_kind();

create trigger recurrences_category_kind
  before insert or update of category_id, kind on public.recurrences
  for each row execute function private.check_category_kind();

do $$
declare
  t text;
begin
  foreach t in array array[
    'settings', 'accounts', 'credit_cards', 'categories', 'investments',
    'investment_valuations', 'recurrences', 'transactions', 'patrimony_items',
    'patrimony_valuations', 'budgets', 'goals', 'goal_contributions'
  ] loop
    execute format(
      'create trigger %I before update on public.%I for each row execute function private.touch_updated_at()',
      t || '_touch_updated_at', t);
  end loop;
end;
$$;

-- -----------------------------------------------------------------------------
-- RLS: acesso total somente ao proprietário autenticado; nada para anônimos.
-- O projeto é criado com "Grant API access to new tables automatically"
-- DESLIGADO, então as permissões de tabela são concedidas aqui, de forma
-- explícita, apenas ao papel "authenticated" (e a RLS filtra as linhas).
-- -----------------------------------------------------------------------------
grant usage on schema public to authenticated;

do $$
declare
  t text;
begin
  foreach t in array array[
    'settings', 'accounts', 'credit_cards', 'categories', 'investments',
    'investment_valuations', 'recurrences', 'transactions', 'patrimony_items',
    'patrimony_valuations', 'budgets', 'goals', 'goal_contributions'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from anon', t);
    execute format('grant select, insert, update, delete on table public.%I to authenticated', t);
    execute format(
      'create policy %I on public.%I for all to authenticated
         using (user_id = (select auth.uid()) and (select private.is_owner()))
         with check (user_id = (select auth.uid()) and (select private.is_owner()))',
      'proprietario_acesso_total', t);
  end loop;
end;
$$;

-- -----------------------------------------------------------------------------
-- Configuração do proprietário: registra o dono, cria preferências e categorias padrão.
-- Idempotente: pode ser executada mais de uma vez.
-- -----------------------------------------------------------------------------
create or replace function private.setup_owner(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into private.app_owner (user_id) values (p_user) on conflict do nothing;

  -- Só configura dados se este usuário for de fato o proprietário.
  if not exists (select 1 from private.app_owner where user_id = p_user) then
    return;
  end if;

  insert into public.settings (user_id) values (p_user) on conflict do nothing;

  insert into public.categories (user_id, kind, name, icon, sort_order)
  values
    (p_user, 'expense', 'Alimentação',       'restaurant',     1),
    (p_user, 'expense', 'Moradia',           'home',           2),
    (p_user, 'expense', 'Transporte',        'directions_car', 3),
    (p_user, 'expense', 'Saúde',             'favorite',       4),
    (p_user, 'expense', 'Educação',          'school',         5),
    (p_user, 'expense', 'Lazer',             'celebration',    6),
    (p_user, 'expense', 'Compras',           'shopping_bag',   7),
    (p_user, 'expense', 'Assinaturas',       'subscriptions',  8),
    (p_user, 'expense', 'Contas domésticas', 'receipt_long',   9),
    (p_user, 'expense', 'Outros',            'more_horiz',    10),
    (p_user, 'income',  'Salário',               'work',        1),
    (p_user, 'income',  'Serviços extras',       'handyman',    2),
    (p_user, 'income',  'Trabalhos particulares','person',      3),
    (p_user, 'income',  'Comissões',             'percent',     4),
    (p_user, 'income',  'Rendimentos',           'trending_up', 5),
    (p_user, 'income',  'Outras receitas',       'add_circle',  6)
  on conflict (user_id, kind, name) do nothing;
end;
$$;
revoke all on function private.setup_owner(uuid) from public, anon, authenticated;

-- Impede a criação de um segundo usuário (defesa extra além de desligar o cadastro no painel).
create or replace function private.block_extra_users()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from auth.users) then
    raise exception 'Cadastro desabilitado: o Meu Financeiro tem um único proprietário.'
      using errcode = 'insufficient_privilege';
  end if;
  return new;
end;
$$;
revoke all on function private.block_extra_users() from public, anon, authenticated;

create or replace function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.setup_owner(new.id);
  return new;
end;
$$;
revoke all on function private.handle_new_user() from public, anon, authenticated;

create trigger meu_financeiro_bloqueia_novos_usuarios
  before insert on auth.users
  for each row execute function private.block_extra_users();

create trigger meu_financeiro_configura_proprietario
  after insert on auth.users
  for each row execute function private.handle_new_user();

-- Se o usuário já existia antes desta migração, ele vira o proprietário agora.
select private.setup_owner(u.id)
from (select id from auth.users order by created_at limit 1) u;
