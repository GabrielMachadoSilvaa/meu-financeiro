-- =============================================================================
-- Meu Financeiro — migração 2 (Fase 4): controle de geração das recorrências
--
-- Guarda até qual ocorrência cada recorrência já foi gerada. Assim, se o
-- proprietário excluir uma ocorrência, ela não é recriada na próxima
-- sincronização. Alteração apenas aditiva (nenhum dado é modificado).
-- =============================================================================

alter table public.recurrences
  add column if not exists generated_through integer not null default 0
  check (generated_through >= 0);

comment on column public.recurrences.generated_through is
  'Última ocorrência (recurrence_seq) já gerada; ocorrências excluídas não são recriadas.';
